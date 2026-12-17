"use strict";
// VPN-HUB admin panel. Plain JS, no external resources (works behind the GFW).

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

const PROTO_LABEL = {
  "vless-reality": "VLESS-Reality", "hysteria2": "Hysteria2", "shadowsocks": "Shadowsocks",
  "vmess-ws": "VMess-WS", "wireguard": "WireGuard", "openvpn": "OpenVPN",
};

async function api(method, path, body) {
  const opt = { method, headers: {}, credentials: "same-origin" };
  if (body !== undefined) {
    opt.headers["Content-Type"] = "application/json";
    opt.body = JSON.stringify(body);
  }
  const r = await fetch("api/" + path, opt);
  if (r.status === 401) { showLogin(); throw new Error("請重新登入"); }
  const text = await r.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  if (!r.ok) throw new Error((data && data.error) || r.statusText);
  const applyErr = r.headers.get("X-Apply-Error");
  if (applyErr) toast("已儲存，但套用失敗：" + applyErr, true);
  return data;
}

let toastTimer;
function toast(msg, err = false) {
  const t = $("#toast");
  t.textContent = msg;
  t.className = "toast" + (err ? " err" : "");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.add("hidden"), err ? 6000 : 2500);
}

function fmtTime(s) {
  if (!s || s.startsWith("0001")) return "—";
  const d = new Date(s);
  return d.toLocaleString("zh-Hant", { hour12: false, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" });
}
function fmtLeft(s) {
  const ms = new Date(s) - Date.now();
  if (ms <= 0) return "即將";
  const m = Math.round(ms / 60000);
  if (m < 60) return m + " 分鐘後";
  const h = Math.floor(m / 60);
  if (h < 48) return h + " 小時 " + (m % 60) + " 分後";
  return Math.round(h / 24) + " 天後";
}
const range = (r) => (r.start === r.end ? String(r.start) : r.start + "-" + r.end);

async function copy(text) {
  try { await navigator.clipboard.writeText(text); toast("已複製"); }
  catch {
    const ta = document.createElement("textarea");
    ta.value = text; document.body.appendChild(ta); ta.select();
    document.execCommand("copy"); ta.remove(); toast("已複製");
  }
}

// ---------- auth ----------
function showLogin() {
  $("#app").classList.add("hidden");
  $("#login").classList.remove("hidden");
}
function showApp() {
  $("#login").classList.add("hidden");
  $("#app").classList.remove("hidden");
}
$("#login-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  $("#login-error").textContent = "";
  try {
    const r = await fetch("api/login", {
      method: "POST", headers: { "Content-Type": "application/json" }, credentials: "same-origin",
      body: JSON.stringify({ username: f.get("username"), password: f.get("password") }),
    });
    const d = await r.json();
    if (!r.ok) throw new Error(d.error || "登入失敗");
    e.target.reset();
    showApp();
    go("dashboard");
  } catch (err) { $("#login-error").textContent = err.message; }
});
$("#logout").addEventListener("click", async () => { await api("POST", "logout", {}).catch(() => {}); showLogin(); });

// ---------- navigation ----------
let current = "dashboard";
let refreshTimer;
function go(view) {
  current = view;
  $$("#nav a").forEach((a) => a.classList.toggle("active", a.dataset.view === view));
  $$(".view").forEach((v) => v.classList.toggle("hidden", v.id !== "view-" + view));
  clearInterval(refreshTimer);
  ({ dashboard: loadDashboard, users: loadUsers, settings: loadSettings, reports: loadReports })[view]();
  if (view === "dashboard") refreshTimer = setInterval(loadDashboard, 15000);
}
$$("#nav a").forEach((a) => a.addEventListener("click", () => go(a.dataset.view)));

// ---------- dashboard ----------
async function loadDashboard() {
  const s = await api("GET", "status");
  $("#site-name").textContent = s.name;
  document.title = s.name + " 管理面板";
  const sb = s.sing_box || {};
  const stat = (label, value, cls = "") => `<div class="stat"><div class="label">${esc(label)}</div><div class="value ${cls}">${esc(value)}</div></div>`;
  $("#stats").innerHTML = [
    stat("sing-box", sb.running ? "運行中" : "未運行", sb.running ? "ok" : "bad"),
    stat("防火牆", s.firewall + (s.firewall_error ? "（錯誤）" : ""), s.firewall_error ? "bad" : "ok"),
    stat("用戶", `${s.active_users} / ${s.users}`),
    stat("服務器地址", s.public_host),
    stat("下次自動輪換", s.direct_mode ? "直連模式（不輪換）" : s.rotation.enabled ? fmtLeft(s.next_rotation) : "已停用"),
  ].join("");
  if (s.firewall_error) toast("防火牆錯誤：" + s.firewall_error, true);
  $("#next-rotation").textContent = s.rotation.enabled ? "下次輪換：" + fmtTime(s.next_rotation) : "";
  if (s.direct_mode) {
    s.protocols.forEach((p) => { p.current = [{ start: p.internal_port, end: p.internal_port }]; p.retired = []; p.hop = false; });
  }
  $("#rotate-all").classList.toggle("hidden", s.direct_mode);
  const rows = s.protocols.map((p) => `
    <tr>
      <td><b>${esc(p.name)}</b></td>
      <td>${p.enabled ? '<span class="pill on">啟用</span>' : '<span class="pill off">停用</span>'}</td>
      <td class="mono">${esc(p.l4.join("+"))}/${p.internal_port}</td>
      <td><div class="ports">${(p.current || []).map((r) => `<span class="pill on mono">${range(r)}</span>`).join("") || "—"}${p.hop ? ' <span class="muted small">端口跳躍</span>' : ""}</div></td>
      <td><div class="ports">${(p.retired || []).map((r) => `<span class="pill old mono" title="寬限至 ${esc(fmtTime(r.expires_at))}">${range(r)}</span>`).join("") || '<span class="muted">—</span>'}</div></td>
      <td class="muted">${p.enabled ? esc(fmtTime(p.last_rotated)) : ""}</td>
      <td>${p.enabled && !s.direct_mode ? `<button class="sm" data-rotate="${esc(p.proto)}">輪換</button>` : ""}</td>
    </tr>`).join("");
  $("#proto-table").innerHTML = `<thead><tr><th>協議</th><th>狀態</th><th>內部端口</th><th>當前公開端口</th><th>寬限中舊端口</th><th>上次輪換</th><th></th></tr></thead><tbody>${rows}</tbody>`;
  $$("[data-rotate]").forEach((b) => b.addEventListener("click", () => rotate(b.dataset.rotate)));
}
async function rotate(proto) {
  const label = proto ? PROTO_LABEL[proto] : "全部協議";
  if (!confirm(`確定立即輪換 ${label} 的公開端口？舊端口會在寬限期內繼續可用。`)) return;
  try { await api("POST", "rotate", { proto }); toast("已輪換"); loadDashboard(); }
  catch (e) { toast(e.message, true); }
}
$("#rotate-all").addEventListener("click", () => rotate(""));

// ---------- users ----------
async function loadUsers() {
  const users = await api("GET", "users");
  const rows = users.map((u) => `
    <tr>
      <td><b>${esc(u.name)}</b>${u.note ? `<div class="muted small">${esc(u.note)}</div>` : ""}</td>
      <td>${u.active ? '<span class="pill on">有效</span>' : u.enabled ? '<span class="pill old">已過期</span>' : '<span class="pill off">停用</span>'}</td>
      <td>${esc(u.expires_at ? fmtTime(u.expires_at) : "永久")}</td>
      <td class="muted">${esc(fmtTime(u.last_seen))}</td>
      <td class="mono muted">${esc(u.wg_address)}</td>
      <td>
        <button class="sm primary" data-show="${esc(u.id)}">訂閱 / QR</button>
        <button class="sm" data-edit="${esc(u.id)}">編輯</button>
        <button class="sm" data-toggle="${esc(u.id)}" data-enabled="${u.enabled}">${u.enabled ? "停用" : "啟用"}</button>
        <button class="sm" data-reset="${esc(u.id)}">重置憑證</button>
        <button class="sm danger" data-del="${esc(u.id)}" data-name="${esc(u.name)}">刪除</button>
      </td>
    </tr>`).join("");
  $("#user-table").innerHTML = users.length
    ? `<thead><tr><th>名稱</th><th>狀態</th><th>到期</th><th>最後訂閱</th><th>WG 地址</th><th></th></tr></thead><tbody>${rows}</tbody>`
    : `<tbody><tr><td class="muted">還沒有用戶，按「新增用戶」開始。</td></tr></tbody>`;
  const byId = Object.fromEntries(users.map((u) => [u.id, u]));
  $$("[data-show]").forEach((b) => b.addEventListener("click", () => showUser(b.dataset.show)));
  $$("[data-edit]").forEach((b) => b.addEventListener("click", () => editUser(byId[b.dataset.edit])));
  $$("[data-toggle]").forEach((b) => b.addEventListener("click", async () => {
    try { await api("PATCH", "users/" + b.dataset.toggle, { enabled: b.dataset.enabled !== "true" }); loadUsers(); }
    catch (e) { toast(e.message, true); }
  }));
  $$("[data-reset]").forEach((b) => b.addEventListener("click", async () => {
    if (!confirm("重置後舊訂閱鏈接和所有密鑰立即失效，用戶需重新導入。繼續？")) return;
    try { await api("POST", "users/" + b.dataset.reset + "/reset", {}); toast("已重置"); loadUsers(); }
    catch (e) { toast(e.message, true); }
  }));
  $$("[data-del]").forEach((b) => b.addEventListener("click", async () => {
    if (!confirm(`刪除用戶 ${b.dataset.name}？`)) return;
    try { await api("DELETE", "users/" + b.dataset.del); toast("已刪除"); loadUsers(); }
    catch (e) { toast(e.message, true); }
  }));
}

function modal(html) {
  $("#modal-body").innerHTML = html;
  const d = $("#modal");
  if (!d.open) d.showModal();
  return d;
}
const closeModal = () => $("#modal").close();

function userForm(u) {
  const exp = u && u.expires_at ? u.expires_at.slice(0, 10) : "";
  return `
    <h3>${u ? "編輯用戶" : "新增用戶"}</h3>
    <form id="user-form">
      <div class="row">
        <label>名稱<input name="name" required maxlength="32" value="${esc(u ? u.name : "")}" placeholder="例如 alice"></label>
        <label>到期日（留空為永久）<input name="exp" type="date" value="${esc(exp)}"></label>
      </div>
      <label>備註<input name="note" value="${esc(u ? u.note : "")}"></label>
      <div class="modal-foot">
        <button type="button" id="cancel">取消</button>
        <button class="primary" type="submit">儲存</button>
      </div>
    </form>`;
}
function bindUserForm(onSubmit) {
  $("#cancel").addEventListener("click", closeModal);
  $("#user-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    const f = new FormData(e.target);
    const exp = f.get("exp");
    const body = { name: f.get("name").trim(), note: f.get("note"), expires_at: exp ? new Date(exp + "T23:59:59").toISOString() : "" };
    try { await onSubmit(body); closeModal(); loadUsers(); }
    catch (err) { toast(err.message, true); }
  });
}
$("#add-user").addEventListener("click", () => {
  modal(userForm(null));
  bindUserForm(async (b) => { const u = await api("POST", "users", b); toast("已建立"); setTimeout(() => showUser(u.id), 50); });
});
function editUser(u) {
  modal(userForm(u));
  bindUserForm(async (b) => { await api("PATCH", "users/" + u.id, b); toast("已更新"); });
}

async function showUser(id) {
  const l = await api("GET", "users/" + id + "/links");
  const qr = (kind, label, extra = "") => `<div class="qr"><img alt="${esc(label)}" src="api/users/${encodeURIComponent(id)}/qr?kind=${kind}${extra}&t=${Date.now()}">${esc(label)}</div>`;
  const line = (label, v) => `<label>${esc(label)}<div class="copy-line"><input readonly value="${esc(v)}"><button type="button" class="sm" data-copy="${esc(v)}">複製</button></div></label>`;
  modal(`
    <h3>訂閱與導入</h3>
    <div class="qr-row">
      ${qr("app", "VPN-HUB App 掃碼導入")}
      ${qr("sub", "通用訂閱鏈接")}
      ${qr("wireguard", "WireGuard 官方 App")}
    </div>
    ${line("VPN-HUB App 導入鏈接（含證書指紋，適用自簽證書）", l.app_link)}
    ${line("通用訂閱（依 User-Agent 自動判斷格式）", l.sub_url)}
    ${line("sing-box / Hiddify / SFA / SFI", l.sub_url + "?format=singbox")}
    ${line("Clash Meta / mihomo / Clash Verge / Stash", l.sub_url + "?format=clash")}
    ${line("v2rayN / v2rayNG / Shadowrocket（Base64）", l.sub_url + "?format=v2ray")}
    ${line("WireGuard 設定檔", l.sub_url + "/wireguard.conf")}
    ${line("OpenVPN 設定檔 (.ovpn)", l.sub_url + "/openvpn.ovpn")}
    <h3 style="margin-top:18px">單節點分享鏈接</h3>
    <div class="links">${(l.links || []).map((x) => line(x.tag, x.link)).join("")}</div>
    <p class="muted small">端口會定時輪換：請使用訂閱鏈接（會自動更新），單節點鏈接只適合臨時測試。</p>
    <div class="modal-foot"><button type="button" id="close">關閉</button></div>`);
  $("#close").addEventListener("click", closeModal);
  $$("[data-copy]").forEach((b) => b.addEventListener("click", () => copy(b.dataset.copy)));
}

// ---------- settings ----------
let settings;
const num = (v) => (v === "" || v == null ? 0 : Number(v));
async function loadSettings() {
  settings = await api("GET", "settings");
  const s = settings, p = s.protocols, r = s.rotation, c = s.client;
  const chk = (name, v, label) => `<label class="check"><input type="checkbox" name="${name}" ${v ? "checked" : ""}> ${esc(label)}</label>`;
  const inp = (name, v, label, type = "text") => `<label>${esc(label)}<input name="${name}" type="${type}" value="${esc(v)}"></label>`;
  $("#settings-form").innerHTML = `
    <div class="card-head"><h2>設定</h2><button class="primary" type="submit">儲存並套用</button></div>
    <fieldset><legend>基本</legend>
      <div class="row">
        ${inp("name", s.name, "名稱（顯示在客戶端）")}
        ${inp("public_host", s.public_host, "服務器公網 IP / 域名")}
      </div>
    </fieldset>
    <fieldset><legend>端口輪換（防封）</legend>
      <div class="row">
        ${chk("rot_enabled", r.enabled, "啟用定時輪換")}
        ${inp("rot_interval", r.interval, "輪換間隔（如 6h、30m）")}
        ${inp("rot_grace", r.grace, "舊端口寬限期（如 48h）")}
        ${inp("rot_ppp", r.ports_per_protocol, "每個協議同時開放端口數", "number")}
      </div>
      <div class="row">
        ${inp("rot_min", r.port_min, "端口範圍起點", "number")}
        ${inp("rot_max", r.port_max, "端口範圍終點", "number")}
        ${inp("rot_hop", r.hop_range_size, "Hysteria2 跳躍範圍大小", "number")}
        ${inp("rot_exclude", (r.exclude_ports || []).join(","), "排除端口（逗號分隔）")}
      </div>
      <div class="row">
        ${chk("rot_auto", r.auto_rotate_on_report, "收到封鎖回報時自動輪換")}
        ${inp("rot_threshold", r.report_threshold, "觸發所需回報人數", "number")}
        ${inp("rot_gap", r.min_rotate_gap, "兩次自動輪換最短間隔")}
        ${inp("rot_burn", r.burn_for, "被封端口黑名單時長")}
      </div>
    </fieldset>
    <fieldset><legend>協議</legend>
      <div class="proto">${chk("vl_on", p.vless_reality.enabled, "VLESS-Reality")}
        ${inp("vl_port", p.vless_reality.port, "內部端口", "number")}
        ${inp("vl_sni", p.vless_reality.server_name, "偽裝 SNI")}
        ${inp("vl_dest", p.vless_reality.handshake_server, "握手目標網站")}</div>
      <div class="proto">${chk("hy_on", p.hysteria2.enabled, "Hysteria2")}
        ${inp("hy_port", p.hysteria2.port, "內部端口", "number")}
        ${inp("hy_up", p.hysteria2.up_mbps, "客戶端上行 Mbps", "number")}
        ${inp("hy_down", p.hysteria2.down_mbps, "客戶端下行 Mbps", "number")}</div>
      <div class="proto">${chk("ss_on", p.shadowsocks.enabled, "Shadowsocks")}
        ${inp("ss_port", p.shadowsocks.port, "內部端口", "number")}
        <label>加密方式<select name="ss_method">${["2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305"].map((m) => `<option ${m === p.shadowsocks.method ? "selected" : ""}>${m}</option>`).join("")}</select></label></div>
      <div class="proto">${chk("vm_on", p.vmess_ws.enabled, "VMess-WS")}
        ${inp("vm_port", p.vmess_ws.port, "內部端口", "number")}
        ${inp("vm_path", p.vmess_ws.path, "WS 路徑")}
        ${inp("vm_host", p.vmess_ws.host || "", "Host（CDN 用，可留空）")}</div>
      <div class="proto">${chk("wg_on", p.wireguard.enabled, "WireGuard")}
        ${inp("wg_port", p.wireguard.port, "內部端口", "number")}
        ${inp("wg_subnet", p.wireguard.subnet, "內網網段")}
        ${inp("wg_dns", p.wireguard.dns, "DNS")}</div>
      <div class="proto">${chk("ov_on", p.openvpn.enabled, "OpenVPN")}
        ${inp("ov_port", p.openvpn.port, "內部端口", "number")}
        <label>傳輸<select name="ov_net">${["udp", "tcp"].map((m) => `<option ${m === p.openvpn.network ? "selected" : ""}>${m}</option>`).join("")}</select></label>
        ${inp("ov_subnet", p.openvpn.subnet, "內網網段")}</div>
      <p class="muted small">提示：WireGuard 與 OpenVPN 特徵明顯，在內地容易被識別；建議優先使用 VLESS-Reality 和 Hysteria2。</p>
    </fieldset>
    <fieldset><legend>客戶端</legend>
      <div class="row">
        ${chk("cl_bypass", c.bypass_cn, "國內網站直連（分流）")}
        ${inp("cl_remote", c.remote_dns, "遠端 DNS")}
        ${inp("cl_local", c.local_dns, "國內 DNS")}
        ${inp("cl_update", c.update_interval_hours, "訂閱更新間隔（小時）", "number")}
      </div>
    </fieldset>
    <fieldset><legend>面板與防火牆（修改需重啟服務）</legend>
      <div class="row">
        ${inp("pn_listen", s.panel.listen, "監聽地址")}
        ${inp("pn_path", s.panel.path, "面板路徑")}
        <label>TLS<select name="pn_tls">${["self-signed", "acme", "file", "off"].map((m) => `<option ${m === s.panel.tls ? "selected" : ""}>${m}</option>`).join("")}</select></label>
        ${inp("pn_domain", s.panel.domain || "", "域名（acme 用）")}
      </div>
      <div class="row">
        ${inp("pn_public", s.panel.public_url || "", "對外訂閱 URL（CDN / 反代時填）")}
        <label>防火牆後端<select name="fw_backend">${["auto", "nft", "iptables", "none"].map((m) => `<option ${m === s.firewall.backend ? "selected" : ""}>${m}</option>`).join("")}</select></label>
        ${chk("fw_hide", s.firewall.hide_internal_ports, "隱藏內部端口")}
      </div>
    </fieldset>`;
}
$("#settings-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  const g = (k) => f.get(k);
  const on = (k) => f.get(k) === "on";
  const s = structuredClone(settings);
  s.name = g("name"); s.public_host = g("public_host").trim();
  Object.assign(s.rotation, {
    enabled: on("rot_enabled"), interval: g("rot_interval"), grace: g("rot_grace"),
    ports_per_protocol: num(g("rot_ppp")), port_min: num(g("rot_min")), port_max: num(g("rot_max")),
    hop_range_size: num(g("rot_hop")), auto_rotate_on_report: on("rot_auto"),
    report_threshold: num(g("rot_threshold")), min_rotate_gap: g("rot_gap"), burn_for: g("rot_burn"),
    exclude_ports: g("rot_exclude").split(",").map((x) => parseInt(x, 10)).filter((x) => x > 0),
  });
  const p = s.protocols;
  Object.assign(p.vless_reality, { enabled: on("vl_on"), port: num(g("vl_port")), server_name: g("vl_sni"), handshake_server: g("vl_dest") });
  Object.assign(p.hysteria2, { enabled: on("hy_on"), port: num(g("hy_port")), up_mbps: num(g("hy_up")), down_mbps: num(g("hy_down")) });
  Object.assign(p.shadowsocks, { enabled: on("ss_on"), port: num(g("ss_port")), method: g("ss_method") });
  Object.assign(p.vmess_ws, { enabled: on("vm_on"), port: num(g("vm_port")), path: g("vm_path"), host: g("vm_host") });
  Object.assign(p.wireguard, { enabled: on("wg_on"), port: num(g("wg_port")), subnet: g("wg_subnet"), dns: g("wg_dns") });
  Object.assign(p.openvpn, { enabled: on("ov_on"), port: num(g("ov_port")), network: g("ov_net"), subnet: g("ov_subnet") });
  Object.assign(s.client, { bypass_cn: on("cl_bypass"), remote_dns: g("cl_remote"), local_dns: g("cl_local"), update_interval_hours: num(g("cl_update")) });
  Object.assign(s.panel, { listen: g("pn_listen"), path: g("pn_path"), tls: g("pn_tls"), domain: g("pn_domain"), public_url: g("pn_public") });
  Object.assign(s.firewall, { backend: g("fw_backend"), hide_internal_ports: on("fw_hide") });
  try {
    const r = await api("PUT", "settings", s);
    toast(r.restart_needed ? "已儲存。面板設定需重啟 vpnhub 才生效" : "已儲存並套用");
    loadSettings();
  } catch (err) { toast(err.message, true); }
});
$("#password-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  try { await api("POST", "password", { old: f.get("old"), new: f.get("new") }); toast("密碼已更新，請重新登入"); e.target.reset(); showLogin(); }
  catch (err) { toast(err.message, true); }
});

// ---------- reports ----------
async function loadReports() {
  const rs = await api("GET", "reports");
  $("#report-table").innerHTML = rs.length
    ? `<thead><tr><th>時間</th><th>用戶</th><th>協議</th><th>端口</th><th>來源 IP</th></tr></thead><tbody>${rs.map((r) => `
      <tr><td>${esc(fmtTime(r.time))}</td><td>${esc(r.user)}</td><td>${esc(PROTO_LABEL[r.proto] || r.proto)}</td><td class="mono">${r.port}</td><td class="mono muted">${esc(r.ip)}</td></tr>`).join("")}</tbody>`
    : `<tbody><tr><td class="muted">暫無回報。</td></tr></tbody>`;
}

// ---------- boot ----------
api("GET", "status").then(() => { showApp(); go("dashboard"); }).catch(() => showLogin());
