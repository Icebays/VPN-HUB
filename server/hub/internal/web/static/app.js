"use strict";
// VPN-HUB admin panel. Plain JS, no external resources (works behind the GFW).

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)");

const PROTO_LABEL = {
  "vless-reality": "VLESS-Reality", "hysteria2": "Hysteria2", "shadowsocks": "Shadowsocks",
  "vmess-ws": "VMess-WS", "wireguard": "WireGuard", "openvpn": "OpenVPN",
};
const label = (p) => PROTO_LABEL[p] || p;

// ---------- api / helpers ----------
// The session also travels as a bearer token, so logging in still works
// when a CDN or reverse proxy drops or rewrites the cookie (path prefix,
// Secure flag on an http hop).
const TOKEN_KEY = "vh_token";
const authHeaders = () => {
  const t = sessionStorage.getItem(TOKEN_KEY);
  return t ? { Authorization: "Bearer " + t } : {};
};
async function api(method, path, body) {
  const opt = { method, headers: authHeaders(), credentials: "same-origin" };
  // The server requires a JSON content type on every state-changing request.
  if (method !== "GET" && body === undefined) body = {};
  if (body !== undefined) {
    opt.headers["Content-Type"] = "application/json";
    opt.body = JSON.stringify(body);
  }
  const r = await fetch("api/" + path, opt);
  if (r.status === 401) { sessionStorage.removeItem(TOKEN_KEY); showLogin(); throw new Error("請重新登入"); }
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
  t.hidden = true;
  void t.offsetWidth; // restart the entrance animation
  t.textContent = msg;
  t.className = "toast" + (err ? " err" : "");
  t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { t.hidden = true; }, err ? 6000 : 2600);
}

const zero = (s) => !s || s.startsWith("0001");
function fmtTime(s) {
  if (zero(s)) return "—";
  return new Date(s).toLocaleString("zh-Hant", { hour12: false, month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit" });
}
function fmtAgo(s) {
  if (zero(s)) return "從未";
  const m = Math.round((Date.now() - new Date(s)) / 60000);
  if (m < 1) return "剛剛";
  if (m < 60) return m + " 分鐘前";
  const h = Math.floor(m / 60);
  if (h < 48) return h + " 小時前";
  return Math.floor(h / 24) + " 天前";
}
function fmtLeft(ms) {
  if (ms <= 0) return "即將";
  const m = Math.round(ms / 60000);
  if (m < 60) return m + " 分鐘";
  const h = Math.floor(m / 60);
  if (h < 48) return h + " 小時 " + (m % 60) + " 分";
  return Math.round(h / 24) + " 天";
}
// Go duration string ("6h0m0s", "30m", "1h30m") -> ms
function goDuration(s) {
  let ms = 0;
  String(s || "").replace(/([\d.]+)(h|ms|m|s)/g, (_, n, u) => { ms += parseFloat(n) * { h: 3600e3, m: 60e3, s: 1e3, ms: 1 }[u]; });
  return ms;
}
// "6h0m0s" -> "6h", "1h30m0s" -> "1h30m"
const prettyDur = (d) => String(d || "").replace(/([hm])0s$/, "$1").replace(/h0m$/, "h");
const range = (r) => (r.start === r.end ? String(r.start) : r.start + "–" + r.end);

async function copy(text) {
  try { await navigator.clipboard.writeText(text); }
  catch {
    const ta = document.createElement("textarea");
    ta.value = text; document.body.appendChild(ta); ta.select();
    document.execCommand("copy"); ta.remove();
  }
  toast("已複製");
}

// ---------- auth ----------
function showLogin() {
  $("#app").hidden = true;
  closeDrawer(true);
  $("#login").hidden = false;
  // replay the beam sweep
  const arm = $(".beam .beam-arm");
  arm.style.animation = "none"; void arm.getBBox(); arm.style.animation = "";
  setTimeout(() => $("#login-form [name=username]").focus(), 50);
}
function showApp() {
  $("#login").hidden = true;
  $("#app").hidden = false;
}
$("#login-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  const btn = $("button[type=submit]", e.target);
  $("#login-error").textContent = "";
  btn.disabled = true;
  try {
    const r = await fetch("api/login", {
      method: "POST", headers: { "Content-Type": "application/json" }, credentials: "same-origin",
      body: JSON.stringify({ username: f.get("username"), password: f.get("password") }),
    });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(d.error || (r.status >= 500 ? "伺服器錯誤 " + r.status : "帳號或密碼不正確"));
    // Passkey required: the last step happens on the passkey page (on the
    // panel's domain, where the browser offers the passkey).
    if (d.passkey_required) { location.href = d.passkey_url; return; }
    if (d.token) sessionStorage.setItem(TOKEN_KEY, d.token);
    e.target.reset();
    showApp();
    go(viewFromHash(), false);
  } catch (err) { $("#login-error").textContent = err.message; }
  finally { btn.disabled = false; }
});
const logout = async () => {
  await api("POST", "logout", {}).catch(() => {});
  sessionStorage.removeItem(TOKEN_KEY);
  showLogin();
};
$("#logout").addEventListener("click", logout);
$("#logout-m").addEventListener("click", logout);

// ---------- navigation with view transitions ----------
const VIEWS = ["dashboard", "users", "reports", "settings"];
const LOADERS = { dashboard: loadDashboard, users: loadUsers, reports: loadReports, settings: loadSettings };
let current = null;
let refreshTimer;
const viewFromHash = () => (VIEWS.includes(location.hash.slice(1)) ? location.hash.slice(1) : "dashboard");

function go(view, animate = true) {
  if (!VIEWS.includes(view)) view = "dashboard";
  const swap = () => {
    current = view;
    $$("#nav a").forEach((a) => {
      const on = a.dataset.view === view;
      a.classList.toggle("active", on);
      if (on) a.setAttribute("aria-current", "page"); else a.removeAttribute("aria-current");
    });
    $$(".view").forEach((v) => { v.hidden = v.id !== "view-" + view; });
    window.scrollTo(0, 0);
  };
  clearInterval(refreshTimer);
  closeDrawer(true);
  if ($("#modal").open) $("#modal").close();
  const load = LOADERS[view]().catch((e) => toast(e.message, true));
  if (view === "dashboard") refreshTimer = setInterval(() => loadDashboard().catch(() => {}), 15000);
  if (view === "users") refreshTimer = setInterval(() => { if (!document.hidden) refreshLive().catch(() => {}); }, 3000);
  if (!animate || reducedMotion.matches) { swap(); return load; }
  if (document.startViewTransition) {
    document.startViewTransition(swap);
  } else {
    swap();
    const el = $("#view-" + view);
    el.classList.remove("enter"); void el.offsetWidth; el.classList.add("enter");
  }
  return load;
}
window.addEventListener("hashchange", () => { if (!$("#app").hidden && viewFromHash() !== current) go(viewFromHash()); });

// ---------- dashboard ----------
const SVG = "http://www.w3.org/2000/svg";
const R = 121; // ring radius
function svgEl(tag, attrs, parent) {
  const e = document.createElementNS(SVG, tag);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  if (parent) parent.appendChild(e);
  return e;
}
function polar(r, deg) { const a = (deg - 90) * Math.PI / 180; return [r * Math.cos(a), r * Math.sin(a)]; }

let dialBuilt = false;
let dialRange = "";
function buildDial(min, max) {
  const svg = $("#dial");
  const key = min + "-" + max;
  if (dialBuilt && dialRange === key) return;
  dialRange = key;
  $$("#dial > :not(title)").forEach((n) => n.remove());
  const defs = svgEl("defs", {}, svg);
  const g = svgEl("radialGradient", { id: "dial-beam", cx: 0, cy: 0, r: 150, gradientUnits: "userSpaceOnUse" }, defs);
  svgEl("stop", { offset: 0, style: "stop-color: var(--accent)", "stop-opacity": ".32" }, g);
  svgEl("stop", { offset: 1, style: "stop-color: var(--accent)", "stop-opacity": "0" }, g);
  // slow beam sweep: the one ambient motion on the page
  const [x1, y1] = polar(150, -14), [x2, y2] = polar(150, 14);
  svgEl("path", { class: "sweep", d: `M0 0 L${x1} ${y1} A150 150 0 0 1 ${x2} ${y2} Z` }, svg);
  svgEl("circle", { class: "ring-track", r: R }, svg);
  svgEl("circle", { class: "ring", r: R + 11 }, svg);
  svgEl("circle", { class: "ring", r: R - 11 }, svg);
  const span = max - min;
  const step = span > 30000 ? 10000 : span > 12000 ? 5000 : 1000;
  for (let p = Math.ceil(min / step) * step; p <= max; p += step) {
    const deg = ((p - min) / span) * 360;
    if (deg >= 359.9) continue;
    const [a, b] = polar(R + 11, deg), [c, d] = polar(R + 17, deg);
    svgEl("line", { class: "tick", x1: a, y1: b, x2: c, y2: d }, svg);
    const [lx, ly] = polar(R + 29, deg);
    svgEl("text", { class: "tick-label", x: lx, y: ly }, svg).textContent = p >= 1000 ? (p / 1000) + "k" : p;
  }
  svgEl("circle", { class: "ring", r: 96, opacity: ".5" }, svg);
  svgEl("circle", { class: "progress", r: 96, transform: "rotate(-90)", id: "dial-progress" }, svg);
  svgEl("g", { id: "dial-marks" }, svg);
  svgEl("text", { class: "center-big", id: "dial-big", y: 6 }, svg);
  svgEl("text", { class: "center-small", id: "dial-small", y: 32 }, svg);
  dialBuilt = true;
}

function drawDial(s) {
  const r = s.rotation;
  const min = s.direct_mode ? 10000 : r.port_min, max = s.direct_mode ? 11000 : r.port_max;
  buildDial(min, max);
  const marks = $("#dial-marks");
  marks.replaceChildren();
  const deg = (p) => ((Math.min(Math.max(p, min), max) - min) / (max - min)) * 360;
  const radial = (p, r1, r2, cls, title) => {
    const [a, b] = polar(r1, deg(p)), [c, d] = polar(r2, deg(p));
    const l = svgEl("line", { class: cls, x1: a, y1: b, x2: c, y2: d }, marks);
    if (title) svgEl("title", {}, l).textContent = title;
  };
  for (const p of s.protocols) {
    if (!p.enabled) continue;
    for (const c of p.current || []) {
      if (c.end > c.start) {
        const [x1, y1] = polar(R, deg(c.start)), [x2, y2] = polar(R, deg(c.end));
        const large = deg(c.end) - deg(c.start) > 180 ? 1 : 0;
        const arc = svgEl("path", { class: "hop", d: `M${x1} ${y1} A${R} ${R} 0 ${large} 1 ${x2} ${y2}` }, marks);
        svgEl("title", {}, arc).textContent = `${p.name} 跳躍範圍 ${range(c)}`;
      } else {
        radial(c.start, R - 11, R + 11, "mark-cur", `${p.name} ${c.start}（使用中）`);
      }
    }
    for (const c of p.retired || []) radial(c.start, R - 7, R + 7, "mark-ret", `${p.name} ${range(c)}（寬限至 ${fmtTime(c.expires_at)}）`);
  }
  for (const b of (s.health && s.health.burned) || []) {
    radial(b.port, R + 13, R + 21, "mark-burn", `${b.l4}/${b.port} 被封，黑名單至 ${fmtTime(b.until)}`);
  }
  // countdown ring + centre text
  const prog = $("#dial-progress");
  const circ = 2 * Math.PI * 96;
  prog.setAttribute("stroke-dasharray", circ);
  const big = $("#dial-big"), small = $("#dial-small");
  if (s.direct_mode || !r.enabled) {
    prog.setAttribute("stroke-dashoffset", circ);
    big.textContent = s.direct_mode ? "直連" : "停用";
    small.textContent = s.direct_mode ? "沒有防火牆，不輪換端口" : "定時輪換已停用";
    return;
  }
  const left = new Date(s.next_rotation) - new Date(s.server_time);
  const total = goDuration(r.interval) || 1;
  prog.setAttribute("stroke-dashoffset", circ * (1 - Math.min(1, Math.max(0, left / total))));
  const m = Math.max(0, Math.round(left / 60000));
  if (m >= 60) {
    big.textContent = Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0");
    small.textContent = "小時後輪換端口";
  } else {
    big.textContent = String(m);
    small.textContent = "分鐘後輪換端口";
  }
}

function alertItems(s) {
  const out = [];
  const sb = s.sing_box || {};
  if (!sb.running) out.push(["danger", "sing-box 沒有運行", sb.last_error || "代理服務已停止，用戶暫時無法連接。查看伺服器日誌：journalctl -u vpnhub"]);
  if (s.firewall_error) out.push(["danger", "防火牆規則套用失敗", s.firewall_error]);
  for (const a of (s.health && s.health.alerts) || []) {
    const who = `${a.users} 位用戶`;
    const when = fmtAgo(a.last);
    if (a.kind === "server") out.push(["danger", "伺服器 IP 可能被封鎖", `${who}回報完全無法連接（最近一次 ${when}）。如持續發生，請更換伺服器 IP，然後在設定中修改公開地址。`]);
    else if (a.kind === "protocol") out.push(["warn", `${label(a.proto)} 可能被識別`, `${who}回報這個協議的所有端口都無法連接（${when}），已自動輪換。反覆出現時可暫時停用此協議。`]);
    else out.push(["info", `${label(a.proto)} 有端口被封`, `${who}回報（${when}），已換上新端口，舊端口列入黑名單。`]);
  }
  const days = s.cert_expires ? Math.floor((new Date(s.cert_expires) - new Date(s.server_time)) / 864e5) : 99;
  if (s.cert_error) out.push(["warn", "TLS 證書用不到", `${s.cert_error}。面板暫時用自簽證書。`]);
  else if (days < 0) out.push(["danger", "TLS 證書已過期", "面板暫時用自簽證書，用網域匯入的 App 會更新不到訂閱。請到「設定 → TLS / SSL 證書」換上新證書。"]);
  else if (days < 21) out.push(["warn", `TLS 證書 ${days} 天後過期`, "請到「設定 → TLS / SSL 證書」換上續期後的證書。"]);
  if (!out.length) out.push(["ok", "一切正常", "過去 24 小時沒有封鎖回報。"]);
  const u = s.update;
  if (u && u.kind && u.kind !== "none") {
    const when = u.scheduled_at ? `，將於 ${fmtTime(u.scheduled_at)} 自動安裝` : "";
    out.push(["info", `有新版本 ${u.latest}`, (u.kind === "hotfix" ? "修正版" : "功能更新") + when + "。到「設定 → 軟件更新」查看。"]);
  }
  return out;
}

async function loadDashboard() {
  const [s, u] = await Promise.all([api("GET", "status"), api("GET", "update").catch(() => null)]);
  s.update = u;
  // The logo already says VPN-HUB; a name of your own stands next to it.
  for (const el of [$("#site-name"), $("#site-name-m")]) {
    el.textContent = s.name;
    el.hidden = s.name === "VPN-HUB";
  }
  document.title = s.name + " · 管理面板";
  const sb = s.sing_box || {};
  const enabled = s.protocols.filter((p) => p.enabled).length;
  const lede = sb.running
    ? `${enabled} 個協議正在 ${s.public_host} 上服務 ${s.active_users} 位用戶。`
    : `代理服務沒有運行。`;
  $("#dash-lede").textContent = lede + (s.direct_mode ? "目前為直連模式（沒有防火牆後端），端口不會輪換。" : "");
  $("#rotate-all").hidden = s.direct_mode;
  if (s.direct_mode) {
    s.protocols.forEach((p) => { p.current = [{ start: p.internal_port, end: p.internal_port }]; p.retired = []; p.hop = false; });
  }
  drawDial(s);

  const alerts = alertItems(s);
  $("#alerts").innerHTML = alerts.map(([lv, t, d]) => `<li class="alert ${lv}"><div><b>${esc(t)}</b><span>${esc(d)}</span></div></li>`).join("");
  $("#report-dot").hidden = !alerts.some(([lv]) => lv === "danger" || lv === "warn");
  const fact = (k, v, cls = "") => `<div><dt>${esc(k)}</dt><dd class="${cls}">${esc(v)}</dd></div>`;
  $("#facts").innerHTML = [
    fact("公開地址", s.public_host),
    fact("有效用戶", `${s.active_users} / ${s.users}`),
    fact("sing-box", sb.running ? `運行中${sb.restarts ? `（重啟 ${sb.restarts} 次）` : ""}` : "已停止", sb.running ? "ok" : "bad"),
    fact("防火牆", s.firewall + (s.firewall_error ? "（錯誤）" : ""), s.firewall_error ? "bad" : ""),
    fact("黑名單端口", String((s.health && s.health.burned_ports) || 0)),
    fact("版本", s.version),
  ].join("");

  const health = (s.health && s.health.protocols) || {};
  $("#protocols").innerHTML = s.protocols.map((p) => {
    const h = health[p.proto];
    const cur = (p.current || []).map((r) => `<span class="chip cur">${range(r)}</span>`).join("");
    const ret = (p.retired || []).map((r) => `<span class="chip ret" title="寬限至 ${esc(fmtTime(r.expires_at))}">${range(r)}</span>`).join("");
    const rep = h ? `<span class="chip bad">${h.protocol_reports ? "協議疑被識別" : `${h.port_reports} 人回報被封`}</span>` : "";
    return `<div class="proto-row${p.enabled ? "" : " disabled"}">
      <div class="proto-name"><b>${esc(p.name)}</b><span>${esc(p.l4.join("+"))} · 內部 ${p.internal_port}</span></div>
      <div class="proto-ports">${p.enabled ? cur + ret + (p.hop ? '<span class="note">端口跳躍</span>' : "") + rep : '<span class="chip off">已停用</span>'}</div>
      <div class="proto-actions">${p.enabled && !s.direct_mode ? `<span title="${esc(fmtTime(p.last_rotated))}">${esc(fmtAgo(p.last_rotated))}輪換</span>
        <button class="btn sm" data-rotate="${esc(p.proto)}" type="button"><svg><use href="#i-rotate"/></svg>輪換</button>` : ""}</div>
    </div>`;
  }).join("");
  $$("[data-rotate]").forEach((b) => b.addEventListener("click", () => rotate(b.dataset.rotate, b)));
}
async function rotate(proto, btn) {
  const what = proto ? label(proto) : "全部協議";
  if (!(await ask(proto ? `輪換 ${what} 的端口？` : "輪換全部端口？", "立即換上新端口。舊端口會保留寬限期，已連接的用戶不受影響。", "立即輪換"))) return;
  if (btn) btn.disabled = true;
  try { await api("POST", "rotate", { proto }); toast(`${what} 已換上新端口`); await loadDashboard(); }
  catch (e) { toast(e.message, true); }
  finally { if (btn) btn.disabled = false; }
}
$("#rotate-all").addEventListener("click", (e) => rotate("", e.currentTarget));

// ---------- users ----------
let usersById = {};
function userState(u) {
  if (u.active) return '<span class="chip ok">有效</span>';
  if (u.enabled) return '<span class="chip bad">已過期</span>';
  return '<span class="chip off">已停用</span>';
}
function fmtBytes(n) {
  n = n || 0;
  const units = ["B", "KB", "MB", "GB", "TB"];
  let i = 0;
  while (n >= 1000 && i < units.length - 1) { n /= 1000; i++; }
  return (i === 0 ? n : n.toFixed(n < 10 ? 2 : n < 100 ? 1 : 0)) + " " + units[i];
}
/** Connection status, usage and current speed of a user row. */
function liveCells(u) {
  const l = u.live || {};
  const status = l.online
    ? `<span class="dot-on"></span><b>在線</b><span>${esc((l.protocols || []).join("、") || "已連接")} · ${l.devices || 1} 部裝置</span>`
    : `<span class="dot-off"></span><b>離線</b><span>${u.last_seen ? "最後在線 " + esc(fmtAgo(u.last_seen)) : "從未連接"}</span>`;
  return {
    live: status,
    usage: `用量<b><span class="up">↑ ${fmtBytes(l.upload)}</span><span class="down">↓ ${fmtBytes(l.download)}</span></b>`,
    speed: `現時速度<b class="${l.online ? "" : "idle"}"><span class="up">↑ ${fmtBytes(l.up_bps)}/s</span><span class="down">↓ ${fmtBytes(l.down_bps)}/s</span></b>`,
  };
}
function usersLede(users) {
  const on = users.filter((u) => u.live && u.live.online);
  const down = on.reduce((a, u) => a + u.live.down_bps, 0), up = on.reduce((a, u) => a + u.live.up_bps, 0);
  $("#users-lede").textContent = on.length
    ? `${on.length} 位在線，合共 ↑ ${fmtBytes(up)}/s ↓ ${fmtBytes(down)}/s。每位用戶有獨立的訂閱鏈接和密鑰。`
    : "現在沒有用戶在線。每位用戶有獨立的訂閱鏈接和密鑰，可隨時停用或重置。";
}
/** Updates the live columns in place (every few seconds). */
async function refreshLive() {
  const users = await api("GET", "users");
  const rows = $$("#user-list .user-row");
  if (rows.length !== users.length || users.some((u, i) => rows[i].dataset.id !== u.id)) return loadUsers();
  users.forEach((u, i) => {
    usersById[u.id] = u;
    const c = liveCells(u);
    for (const k of ["live", "usage", "speed"]) rows[i].querySelector("." + k).innerHTML = c[k];
    rows[i].classList.toggle("online", !!(u.live && u.live.online));
  });
  usersLede(users);
}
async function loadUsers() {
  const users = await api("GET", "users");
  usersById = Object.fromEntries(users.map((u) => [u.id, u]));
  usersLede(users);
  if (!users.length) {
    $("#user-list").innerHTML = `<div class="empty"><b>還沒有用戶</b>新增一位用戶，就會得到可分享的訂閱鏈接和二維碼。</div>`;
    return;
  }
  $("#user-list").innerHTML = users.map((u) => { const c = liveCells(u); return `
    <div class="user-row${u.live && u.live.online ? " online" : ""}" data-id="${esc(u.id)}">
      <div class="name"><b>${esc(u.name)}</b>${u.note ? `<span>${esc(u.note)}</span>` : ""}</div>
      <div class="state">${userState(u)}</div>
      <div class="live">${c.live}</div>
      <div class="meta usage">${c.usage}</div>
      <div class="meta speed">${c.speed}</div>
      <div class="acts">
        <button class="btn sm primary" data-show="${esc(u.id)}" type="button">鏈接與二維碼</button>
        <button class="btn sm" data-edit="${esc(u.id)}" type="button">編輯</button>
      </div>
    </div>`; }).join("");
  $$("[data-show]").forEach((b) => b.addEventListener("click", () => showUser(b.dataset.show)));
  $$("[data-edit]").forEach((b) => b.addEventListener("click", () => editUser(usersById[b.dataset.edit])));
}

/** In-page confirmation (instead of window.confirm). Resolves true for OK. */
function ask(title, text, ok = "確定", danger = false) {
  const d = $("#confirm");
  $("#confirm-title").textContent = title;
  $("#confirm-text").textContent = text;
  const b = $("#confirm-ok");
  b.textContent = ok;
  b.className = "btn " + (danger ? "danger-fill" : "primary");
  d.returnValue = "";
  d.showModal();
  b.focus();
  return new Promise((resolve) => d.addEventListener("close", () => resolve(d.returnValue === "yes"), { once: true }));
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
    <h2>${u ? "編輯 " + esc(u.name) : "新增用戶"}</h2>
    <form id="user-form">
      <label class="field">名稱<input name="name" required maxlength="32" value="${esc(u ? u.name : "")}" placeholder="例如 alice" autofocus></label>
      <label class="field">到期日<input name="exp" type="date" value="${esc(exp)}"><small>留空表示永久有效。</small></label>
      <label class="field">備註<input name="note" value="${esc(u ? u.note : "")}" placeholder="例如：媽媽的手機"></label>
      <div class="modal-foot">
        <button class="btn" type="button" id="cancel">取消</button>
        <button class="btn primary" type="submit">${u ? "儲存" : "建立用戶"}</button>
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
  bindUserForm(async (b) => { const u = await api("POST", "users", b); toast(`已建立 ${u.name}`); setTimeout(() => showUser(u.id), 120); });
});
function editUser(u) {
  modal(userForm(u));
  bindUserForm(async (b) => { await api("PATCH", "users/" + u.id, b); toast("已儲存"); });
}

// drawer
function openDrawer(html) {
  $("#drawer-body").innerHTML = html;
  const d = $("#drawer");
  d.classList.remove("closing");
  d.hidden = false;
  $(".drawer-x").focus();
}
function closeDrawer(instant = false) {
  const d = $("#drawer");
  if (d.hidden) return;
  if (instant || reducedMotion.matches) { d.hidden = true; return; }
  d.classList.add("closing");
  setTimeout(() => { d.hidden = true; d.classList.remove("closing"); }, 220);
}
$$("#drawer [data-close]").forEach((b) => b.addEventListener("click", () => closeDrawer()));
document.addEventListener("keydown", (e) => { if (e.key === "Escape" && !$("#drawer").hidden) closeDrawer(); });

const QR_KINDS = [
  ["app", "VPN-HUB App", "用 VPN-HUB App 掃描即可匯入，已包含伺服器證書指紋。"],
  ["share", "分享連結", "用手機相機掃描：已安裝 App 就直接匯入，未安裝會先去下載（iPhone 去 App Store，其他裝置由這部主機下載）。"],
  ["sub", "通用訂閱", "適用 Clash、sing-box、v2rayN、Shadowrocket 等客戶端，端口輪換後會自動更新。"],
  ["wireguard", "WireGuard", "用 WireGuard 官方 App 掃描。WireGuard 在內地容易被識別，建議只作備用。"],
];
async function showUser(id) {
  const u = usersById[id] || (await api("GET", "users")).find((x) => x.id === id);
  const l = await api("GET", "users/" + id + "/links");
  const line = (t, v) => `<label class="field">${esc(t)}<div class="copy-line"><input readonly value="${esc(v)}"><button type="button" class="btn sm" data-copy="${esc(v)}"><svg><use href="#i-copy"/></svg>複製</button></div></label>`;
  openDrawer(`
    <h2 id="drawer-title">${esc(u ? u.name : "用戶")}</h2>
    <p class="sub">${u ? (u.active ? "有效" : u.enabled ? "已過期" : "已停用") + "，" + (u.expires_at ? "到期 " + fmtTime(u.expires_at) : "永久有效") : ""}</p>
    <div class="qr-pick" role="group" aria-label="二維碼類型">
      ${QR_KINDS.map(([k, t], i) => `<button type="button" data-qr="${k}" aria-pressed="${i === 0}">${t}</button>`).join("")}
    </div>
    <div class="qr-box">
      <img id="qr-img" alt="二維碼" width="200" height="200">
      <p id="qr-text"></p>
    </div>
    <div class="app-actions">
      <a class="btn primary" href="${esc(l.open_url)}" target="_blank" rel="noopener">在這部手機的 App 開啟</a>
      ${navigator.share ? `<button class="btn" type="button" id="u-share">傳送連結給用戶</button>` : ""}
    </div>
    <div class="links">
      ${line("分享連結（用戶一按就打開 App）", l.open_url)}
      ${line("VPN-HUB App 匯入鏈接", l.app_link)}
      ${line("通用訂閱鏈接（自動判斷格式）", l.sub_url)}
      ${l.router ? line("路由器安裝指令（OpenWrt，經這部主機下載）", l.router) : ""}
    </div>
    <details class="more"><summary>其他格式與單節點鏈接</summary>
      <div class="links">
        ${line("sing-box / Hiddify / SFA / SFI", l.sub_url + "?format=singbox")}
        ${line("Clash Meta / mihomo / Clash Verge / Stash", l.sub_url + "?format=clash")}
        ${line("v2rayN / v2rayNG / Shadowrocket（Base64）", l.sub_url + "?format=v2ray")}
        ${line("WireGuard 設定檔", l.sub_url + "/wireguard.conf")}
        ${line("OpenVPN 設定檔 (.ovpn)", l.sub_url + "/openvpn.ovpn")}
        ${(l.links || []).map((x) => line(x.tag + "（端口輪換後失效）", x.link)).join("")}
      </div>
    </details>
    ${u ? `<details class="more"><summary>管理</summary>
      <div class="links" style="grid-auto-flow:column;justify-content:start">
        <button class="btn sm" type="button" id="u-toggle">${u.enabled ? "停用" : "啟用"}</button>
        <button class="btn sm" type="button" id="u-reset">重置密鑰與鏈接</button>
        <button class="btn sm danger" type="button" id="u-del">刪除用戶</button>
      </div></details>` : ""}
    ${u ? await userHopPart(u) : ""}`);
  if (u) bindUserHop(u);
  const setQR = (k) => {
    $$("[data-qr]").forEach((b) => b.setAttribute("aria-pressed", String(b.dataset.qr === k)));
    const [, t, d] = QR_KINDS.find((x) => x[0] === k);
    const img = $("#qr-img");
    img.style.opacity = ".2";
    img.onload = () => { img.style.transition = "opacity .25s"; img.style.opacity = "1"; };
    // fetch (not <img src>) so the bearer token is sent too
    fetch(`api/users/${encodeURIComponent(id)}/qr?kind=${k}`, { headers: authHeaders(), credentials: "same-origin" })
      .then((r) => (r.ok ? r.blob() : Promise.reject(new Error(r.statusText))))
      .then((b) => { if (img.src.startsWith("blob:")) URL.revokeObjectURL(img.src); img.src = URL.createObjectURL(b); })
      .catch((e) => toast("無法載入二維碼：" + e.message, true));
    $("#qr-text").innerHTML = `<b>${esc(t)}</b>${esc(d)}`;
  };
  $$("[data-qr]").forEach((b) => b.addEventListener("click", () => setQR(b.dataset.qr)));
  setQR("app");
  $$("#drawer [data-copy]").forEach((b) => b.addEventListener("click", () => copy(b.dataset.copy)));
  const sh = $("#u-share");
  if (sh) sh.addEventListener("click", () => navigator.share({ title: "VPN-HUB", text: `${u ? u.name + "，" : ""}按這個連結把 VPN 加到 VPN-HUB App：`, url: l.open_url }).catch(() => {}));
  if (!u) return;
  $("#u-toggle").addEventListener("click", async () => {
    try { await api("PATCH", "users/" + id, { enabled: !u.enabled }); toast(u.enabled ? "已停用" : "已啟用"); closeDrawer(); loadUsers(); }
    catch (e) { toast(e.message, true); }
  });
  $("#u-reset").addEventListener("click", async () => {
    if (!(await ask(`重置 ${u.name}？`, "舊的訂閱鏈接和所有密鑰會立即失效，用戶需要重新匯入新鏈接。", "重置", true))) return;
    try { await api("POST", "users/" + id + "/reset", {}); toast("已重置，請把新鏈接發給用戶"); await loadUsers(); showUser(id); }
    catch (e) { toast(e.message, true); }
  });
  $("#u-del").addEventListener("click", async () => {
    if (!(await ask(`刪除 ${u.name}？`, "這位用戶的鏈接會立即失效，此操作無法復原。", "刪除用戶", true))) return;
    try { await api("DELETE", "users/" + id); toast(`已刪除 ${u.name}`); closeDrawer(); loadUsers(); }
    catch (e) { toast(e.message, true); }
  });
}

// ---------- updates ----------
let pickedVersion = ""; // empty: the newest
function renderUpdate(u) {
  const box = $("#update-box");
  if (!box) return;
  if (!u) { box.innerHTML = `<p class="muted">無法讀取更新狀態。</p>`; return; }
  const btn = (when, text, cls = "") => `<button class="btn sm ${cls}" type="button" data-update="${when}">${esc(text)}</button>`;
  const checked = u.checked_at && !String(u.checked_at).startsWith("0001") ? `上次檢查：${fmtAgo(u.checked_at)}` : "尚未檢查";
  let head, body = "", actions = btn("check", "檢查更新");
  if (u.state === "installing") head = `正在下載並安裝 ${esc(u.target || u.latest)}…`;
  else if (u.state === "restarting") head = `已安裝 ${esc(u.target || u.latest)}，正在重新啟動…`;
  else if (!u.kind || u.kind === "none") head = u.latest ? "已是最新版本" : "按「檢查更新」查看 GitHub 上的新版本";
  else {
    const name = (k) => (k === "hotfix" ? "修正版" : "功能更新");
    const all = u.versions || [];
    const v = all.find((x) => x.tag === (pickedVersion || (u.scheduled_at && u.target))) || all[0] || u;
    pickedVersion = v === all[0] ? "" : v.tag || "";
    head = `${esc(u.latest)} ${name(u.kind)}可用`;
    if (all.length > 1) body = `<label class="field">要安裝的版本<select id="update-version">${all.map((x, i) =>
      `<option value="${esc(x.tag)}" ${x === v ? "selected" : ""}>${esc(x.tag)}，${name(x.kind)}，${esc(new Date(x.published_at).toLocaleDateString("zh-Hant"))}${i ? "" : "（最新）"}</option>`).join("")}</select><small>只可以更新到較新的版本，不可以裝回舊版。</small></label>`;
    if (v.notes) body += `<pre class="notes">${esc(v.notes.slice(0, 1200))}</pre>`;
    if (v.url) body += `<a class="update-link" href="${esc(v.url)}" target="_blank" rel="noopener">在 GitHub 查看發佈說明</a>`;
    if (u.skip) body += `<p class="note">${esc(u.latest)} 不會自動安裝，之後的新版本才會。想裝的話，按下面的按鈕。</p>`;
    if (u.can_apply) {
      if (u.scheduled_at) {
        head += `，將於 ${esc(fmtTime(u.scheduled_at))} 安裝 ${esc(u.target || "")}`;
        actions = btn("now", "立即更新", "primary") + btn("cancel", "取消排程") + actions;
      } else if (v.kind === "major") {
        actions = btn("tonight", `在維護時段更新（${esc((u.window || "").split("-")[0])}）`, "primary") + btn("now", "立即更新") + actions;
      } else {
        actions = btn("now", "立即更新", "primary") + actions;
      }
    }
  }
  const reason = u.can_apply ? "" : `<p class="note">${esc(u.reason)}</p>`;
  const err = u.error ? `<p class="note bad">${esc(u.error)}</p>` : "";
  box.innerHTML = `<div class="update-head"><b>${head}</b><span>目前版本 ${esc(u.current)}，${checked}</span></div>${body}${reason}${err}<div class="update-actions">${actions}</div>`;
  $$("[data-update]", box).forEach((b) => b.addEventListener("click", () => updateAction(b.dataset.update, b)));
  $("#update-version", box)?.addEventListener("change", (e) => { pickedVersion = e.target.value; renderUpdate(u); $("#update-version").focus(); });
  if (u.state === "restarting") waitForRestart(u.current);
}
async function updateAction(when, b) {
  if (when === "now" && !(await ask(pickedVersion ? `現在更新到 ${pickedVersion}？` : "現在更新？", "服務會中斷幾秒，已連接的用戶會自動重連。", "立即更新"))) return;
  b.disabled = true;
  try {
    const u = when === "check" ? await api("POST", "update/check") : await api("POST", "update/apply", { when, version: pickedVersion });
    renderUpdate(u);
    if (when === "tonight") toast("已排程，將在維護時段安裝");
    if (when === "cancel") toast("已取消排程");
  } catch (e) { toast(e.message, true); b.disabled = false; }
}
let waitingRestart = false;
async function waitForRestart(oldVersion) {
  if (waitingRestart) return;
  waitingRestart = true;
  for (let i = 0; i < 60; i++) {
    await new Promise((r) => setTimeout(r, 2000));
    try {
      const u = await api("GET", "update");
      if (u.current !== oldVersion) { toast(`已更新到 ${u.current}`); setTimeout(() => location.reload(), 800); return; }
    } catch { /* still restarting */ }
  }
  waitingRestart = false;
  toast("更新後沒有回應，請檢查伺服器日誌", true);
}

// ---------- reports ----------
async function loadReports() {
  const rs = await api("GET", "reports");
  if (!rs.length) {
    $("#timeline").innerHTML = `<li class="empty" style="list-style:none"><b>暫時沒有封鎖紀錄</b>客戶端偵測到端口被封時，紀錄會顯示在這裏。</li>`;
    return;
  }
  const NET = { wifi: "Wi-Fi", cellular: "流動數據", ethernet: "有線網絡", router: "OpenWrt 路由器" };
  $("#timeline").innerHTML = rs.map((r) => {
    const kind = r.kind || "port";
    const title = kind === "server" ? "完全無法連接伺服器"
      : kind === "protocol" ? `${label(r.proto)} 所有端口無法連接`
      : `${label(r.proto)} 端口 ${r.port} 被封`;
    const bits = [r.user, NET[r.network] || r.network, r.ip].filter(Boolean).join("，");
    return `<li class="${esc(kind)}"><time datetime="${esc(r.time)}">${esc(fmtTime(r.time))}</time><b>${esc(title)}</b><span>${esc(bits)}${r.detail ? "：" + esc(r.detail) : ""}</span></li>`;
  }).join("");
}

// ---------- settings ----------
let settings;
const num = (v) => (v === "" || v == null ? 0 : Number(v));
function group(title, desc, body, cls = "") {
  return `<section class="group"><div class="group-head"><h2>${esc(title)}</h2>${desc ? `<p>${esc(desc)}</p>` : ""}</div><div class="group-body ${cls}">${body}</div></section>`;
}
async function loadSettings() {
  settings = await api("GET", "settings");
  loadTLS();
  loadSecurity();
  loadHop();
  api("GET", "update").then(renderUpdate).catch(() => renderUpdate(null));
  api("GET", "ddns").then(renderDDNS).catch(() => renderDDNS(null));
  const s = settings, p = s.protocols, r = s.rotation, c = s.client;
  const sw = (name, v, text) => `<label class="switch"><input type="checkbox" name="${name}" ${v ? "checked" : ""}>${esc(text)}</label>`;
  const inp = (name, v, text, type = "text", hint = "") => `<label class="field">${esc(text)}<input name="${name}" type="${type}" value="${esc(v)}">${hint ? `<small>${esc(hint)}</small>` : ""}</label>`;
  const sel = (name, v, text, opts) => `<label class="field">${esc(text)}<select name="${name}">${opts.map((m) => `<option ${m === v ? "selected" : ""}>${m}</option>`).join("")}</select></label>`;
  const proto = (on, name, fields) => `<div class="proto-set">${sw(on, eval0(on), name)}${fields}</div>`;
  const eval0 = (k) => ({ vl_on: p.vless_reality.enabled, hy_on: p.hysteria2.enabled, ss_on: p.shadowsocks.enabled, vm_on: p.vmess_ws.enabled, wg_on: p.wireguard.enabled, ov_on: p.openvpn.enabled }[k]);
  const up = s.update || {};
  const dd = s.ddns || {};
  api("GET", "location").then((l) => {
    const d = l.detected || {};
    const h = $("#loc-hint");
    if (!h) return;
    const where = [d.country, d.colo].filter(Boolean).join(" · ");
    h.textContent = where
      ? `自動偵測到：${where}。如不準確，可填國家代碼（例如 HK）或機場代碼（例如 HKG）。`
      : `還未偵測到位置${d.error ? "（" + d.error + "）" : ""}。可填國家代碼（例如 HK）或機場代碼（例如 HKG）。`;
  }).catch(() => {});
  $("#settings-form").innerHTML =
    group("軟件更新", "修正版（例如 1.2.3 → 1.2.4）一發佈就安裝；功能更新在晚上的維護時段安裝。更新時服務會中斷幾秒。",
      `<div id="update-box" class="update-box" aria-live="polite"><p class="muted">正在讀取更新狀態…</p></div>
      <div class="grid-3" style="display:grid;gap:16px">
        ${sw("up_hotfix", up.auto_hotfix, "自動安裝修正版")}
        ${sw("up_major", up.auto_major, "在維護時段自動安裝功能更新")}
        ${inp("up_window", up.window || "03:00-05:00", "維護時段（伺服器時間）", "text", "例如 03:00-05:00")}</div>`) +
    group("伺服器", "客戶端連接時使用的名稱和地址。更換 IP 後在這裏修改，訂閱會自動更新。",
      inp("name", s.name, "名稱（顯示在客戶端）") + inp("public_host", s.public_host, "公開 IP 或域名（留空自動用公網 IP）") +
      `<label class="field">伺服器位置（App 地圖）<input name="location" value="${esc(s.location || "")}" maxlength="3" placeholder="留空自動偵測" autocapitalize="characters"><small id="loc-hint">國家代碼（例如 HK、JP）或機場代碼（例如 HKG、NRT）；留空自動偵測。</small></label>`, "grid-2") +
    group("DDNS 動態域名", "家用寬頻或雲伺服器換 IP 後自動更新域名，客戶端用域名連接就不怕 IP 變。",
      `<div id="ddns-box" class="update-box" aria-live="polite"><p class="muted">正在讀取 DDNS 狀態…</p></div>
      <div class="grid-2" style="display:grid;gap:16px">
        ${sw("dd_on", dd.enabled, "啟用 DDNS")}
        ${sw("dd_public", dd.use_as_public_host, "用這個域名作為公開地址")}
        <label class="field">服務商<select name="dd_provider">${DDNS_PROVIDERS.map(([v, t]) => `<option value="${v}" ${v === (dd.provider || "cloudflare") ? "selected" : ""}>${esc(t)}</option>`).join("")}</select></label>
        ${inp("dd_domain", dd.domain || "", "域名", "text", "例如 vpn.example.com 或 myname.duckdns.org")}
        <div data-dd="cloudflare dnspod aliyun">${inp("dd_zone", dd.zone || "", "主域名（可留空）", "text", "例如 example.com，留空自動判斷")}</div>
        <div data-dd="cloudflare duckdns dynv6 dnspod">${inp("dd_token", dd.token || "", "API Token", "password", "Cloudflare：有 DNS 編輯權限的 API Token；DNSPod：ID,Token")}</div>
        <div data-dd="dyndns2">${inp("dd_server", dd.server || "", "更新伺服器", "text", "例如 members.dyndns.org")}</div>
        <div data-dd="noip dynu dyndns2 aliyun">${inp("dd_user", dd.username || "", "用戶名")}</div>
        <div data-dd="noip dynu dyndns2 aliyun">${inp("dd_pass", dd.password || "", "密碼", "password")}</div>
        <p class="muted" data-dd="cloudflare" style="grid-column:1/-1">${CF_TOKEN}</p>
        <p class="muted" data-dd="aliyun" style="grid-column:1/-1">${ALIYUN_HINT}</p>
        <div data-dd="custom">${inp("dd_url", dd.url || "", "更新網址", "text", "{ip}、{type}、{domain} 會被替換，例如 https://example.com/update?ip={ip}")}</div>
        ${inp("dd_interval", dd.interval ? prettyDur(dd.interval) : "5m", "檢查間隔", "text", "最短 1m")}
        ${sw("dd_v6", dd.ipv6, "同時更新 IPv6（AAAA）")}</div>`) +
    group("端口輪換", "定時為每個協議換上新的隨機端口；舊端口在寬限期內繼續可用，客戶端有時間更新。",
      `<div class="grid-3" style="display:grid;gap:16px">${sw("rot_enabled", r.enabled, "啟用定時輪換")}
        ${inp("rot_interval", prettyDur(r.interval), "輪換間隔", "text", "例如 6h、90m")}
        ${inp("rot_grace", prettyDur(r.grace), "舊端口寬限期", "text", "例如 48h")}</div>
      <div class="grid-3" style="display:grid;gap:16px">
        ${inp("rot_min", r.port_min, "端口範圍起點", "number")}
        ${inp("rot_max", r.port_max, "端口範圍終點", "number")}
        ${inp("rot_ppp", r.ports_per_protocol, "每個協議同時開放", "number", "個端口")}</div>
      <div class="grid-2" style="display:grid;gap:16px">
        ${inp("rot_hop", r.hop_range_size, "Hysteria2 跳躍範圍大小", "number")}
        ${inp("rot_exclude", (r.exclude_ports || []).join(","), "不使用的端口", "text", "逗號分隔")}</div>`) +
    group("封鎖回報", "客戶端偵測到端口或協議被封時會回報。達到人數門檻後立即換端口，被封端口列入黑名單。",
      `${sw("rot_auto", r.auto_rotate_on_report, "收到回報時自動輪換")}
      <div class="grid-3" style="display:grid;gap:16px">
        ${inp("rot_threshold", r.report_threshold, "觸發所需回報人數", "number")}
        ${inp("rot_gap", prettyDur(r.min_rotate_gap), "兩次自動輪換最短間隔")}
        ${inp("rot_burn", prettyDur(r.burn_for), "被封端口黑名單時長")}</div>`) +
    group("協議", "WireGuard 和 OpenVPN 特徵明顯，在內地容易被識別，建議優先使用 VLESS-Reality 和 Hysteria2。",
      proto("vl_on", "VLESS-Reality", inp("vl_port", p.vless_reality.port, "內部端口", "number") + inp("vl_sni", p.vless_reality.server_name, "偽裝網站 (SNI)") + inp("vl_dest", p.vless_reality.handshake_server, "握手目標")) +
      proto("hy_on", "Hysteria2", inp("hy_port", p.hysteria2.port, "內部端口", "number") + inp("hy_up", p.hysteria2.up_mbps, "客戶端上行 Mbps", "number") + inp("hy_down", p.hysteria2.down_mbps, "客戶端下行 Mbps", "number")) +
      proto("ss_on", "Shadowsocks", inp("ss_port", p.shadowsocks.port, "內部端口", "number") + sel("ss_method", p.shadowsocks.method, "加密方式", ["2022-blake3-aes-128-gcm", "2022-blake3-aes-256-gcm", "2022-blake3-chacha20-poly1305"]) + "<span></span>") +
      proto("vm_on", "VMess-WS", inp("vm_port", p.vmess_ws.port, "內部端口", "number") + inp("vm_path", p.vmess_ws.path, "WebSocket 路徑") + inp("vm_host", p.vmess_ws.host || "", "Host（套 CDN 時填）")) +
      proto("wg_on", "WireGuard", inp("wg_port", p.wireguard.port, "內部端口", "number") + inp("wg_subnet", p.wireguard.subnet, "內網網段") + inp("wg_dns", p.wireguard.dns, "DNS")) +
      proto("ov_on", "OpenVPN", inp("ov_port", p.openvpn.port, "內部端口", "number") + sel("ov_net", p.openvpn.network, "傳輸", ["udp", "tcp"]) + inp("ov_subnet", p.openvpn.subnet, "內網網段"))) +
    group("客戶端", "寫入每位用戶的訂閱設定。",
      `${sw("cl_bypass", c.bypass_cn, "國內網站直連（分流）")}
      <div class="grid-3" style="display:grid;gap:16px">
        ${inp("cl_remote", c.remote_dns, "海外 DNS")}
        ${inp("cl_local", c.local_dns, "國內 DNS")}
        ${inp("cl_update", c.update_interval_hours, "訂閱更新間隔（小時）", "number")}</div>
      <div class="grid-2" style="display:grid;gap:16px">
        ${inp("cl_min", c.min_app_version || "", "App 最低版本", "text", "例如 3.6.1；留空就不限。更舊的 App 要更新才能連接（有 30 分鐘下載）；3.6.0 或之前的 App 會即時不能連接")}
        ${inp("cl_min_ios", c.min_ios_version || "", "iPhone App 最低版本", "text", "App Store 較遲上架，等新版本可以下載後才填")}</div>`) +
    group("面板與防火牆", "修改監聽地址、面板路徑或防火牆後端後，需要重新啟動 vpnhub 才生效。",
      `<div class="grid-2" style="display:grid;gap:16px">
        ${inp("pn_listen", s.panel.listen, "監聽地址")}
        ${inp("pn_path", s.panel.path, "面板路徑")}
        <label class="field">TLS 證書<select name="pn_tls">${TLS_MODES.filter(([v]) => v !== "acme" || s.panel.tls === "acme").map(([v, t]) => `<option value="${v}" ${v === s.panel.tls ? "selected" : ""}>${t}</option>`).join("")}</select></label>
        ${inp("pn_domain", s.panel.domain || "", "面板網域", "text", "例如 vpn.example.com；使用證書時要填")}
        ${inp("pn_public", s.panel.public_url || "", "對外訂閱網址", "text", "使用 CDN 或反向代理時填寫，例如 https://vpn.example.com")}
        ${inp("pn_proxies", s.panel.trusted_proxies || "", "信任的反向代理", "text", "IP 或網段，逗號分隔。本機、內網和 Cloudflare 已自動信任")}
        ${inp("pn_ios", s.panel.ios_app_url || "", "iPhone App 下載網址", "text", "App Store 上架後填寫；留空就用 GitHub 下載頁")}
        ${inp("pn_android", s.panel.android_app_url || "", "Android App 下載網址", "text", "留空就用 GitHub 下載頁")}
        ${sel("fw_backend", s.firewall.backend, "防火牆後端", ["auto", "nft", "iptables", "none"])}</div>
      ${sw("fw_hide", s.firewall.hide_internal_ports, "隱藏內部端口（防掃描）")}`) +
    `<div class="save-bar"><span>端口與協議的修改會即時套用。</span><button class="btn primary" type="submit">儲存並套用</button></div>`;
  const prov = $("#settings-form [name=dd_provider]");
  const showProv = () => {
    $$("#settings-form [data-dd]").forEach((el) => { el.hidden = !el.dataset.dd.split(" ").includes(prov.value); });
    const ali = prov.value === "aliyun";
    $("#settings-form [name=dd_user]").previousSibling.data = ali ? "AccessKey ID" : "用戶名";
    $("#settings-form [name=dd_pass]").previousSibling.data = ali ? "AccessKey Secret" : "密碼";
  };
  prov.addEventListener("change", showProv);
  showProv();
}
const DDNS_PROVIDERS = [
  ["cloudflare", "Cloudflare"], ["duckdns", "DuckDNS（免費）"], ["dynv6", "dynv6（免費）"], ["noip", "No-IP"],
  ["dynu", "Dynu（免費）"], ["dnspod", "DNSPod（騰訊雲）"], ["aliyun", "阿里雲（AccessKey）"],
  ["dyndns2", "其他 DynDNS2 服務"], ["custom", "自訂網址"],
];
const providerName = (v) => (DDNS_PROVIDERS.find(([k]) => k === v) || [v, v])[1];
// Opens Cloudflare with the two permissions filled in (DNS edit, zone read).
const CF_TOKEN = `<a class="btn sm" href="https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&amp;accountId=*&amp;zoneId=all&amp;name=VPN-HUB" target="_blank" rel="noopener">到 Cloudflare 建立 Token</a> <span>權限已填好，登入後確認建立，再把 Token 複製貼上。</span>`;
const ALIYUN_HINT = "在阿里雲 RAM 控制台新增一個子用戶，權限只加 AliyunDNSFullAccess，再為它建立 AccessKey。不要用主帳戶的 AccessKey。";
function renderDDNS(d) {
  const box = $("#ddns-box");
  if (!box) return;
  if (!d) { box.innerHTML = `<p class="muted">無法讀取 DDNS 狀態。</p>`; return; }
  if (!d.enabled) d = { enabled: false };
  const set = (t) => t && !String(t).startsWith("0001");
  let head;
  if (!d.enabled) head = "DDNS 未啟用";
  else if (d.state === "updating") head = `正在更新 ${esc(d.domain)}…`;
  else if (d.error) head = `${esc(d.domain)} 更新失敗`;
  else if (set(d.checked_at)) head = `${esc(d.domain)} → ${esc([d.ipv4, d.ipv6].filter(Boolean).join("、") || "—")}`;
  else head = `${esc(d.domain)} 等待第一次更新`;
  const bits = [];
  if (set(d.checked_at)) bits.push(`上次檢查：${fmtAgo(d.checked_at)}`);
  if (set(d.updated_at)) bits.push(`上次更改記錄：${fmtAgo(d.updated_at)}`);
  if (d.message && !d.error) bits.push(esc(d.message));
  const err = d.error ? `<p class="note bad">${esc(d.error)}</p>` : "";
  const actions = d.enabled ? `<div class="update-actions"><button class="btn sm" type="button" id="ddns-now">立即更新</button></div>` : "";
  box.innerHTML = `<div class="update-head"><b>${head}</b><span>${bits.join("，") || (d.enabled ? "" : "填好下面的資料並儲存即可開始。")}</span></div>${err}${actions}`;
  // Off, but the address is still its name: nothing keeps that right now.
  const name = settings && settings.ddns && settings.ddns.domain;
  if (!d.enabled && name && settings.public_host === name) {
    box.insertAdjacentHTML("beforeend", `<p class="note bad">公開地址仍然是 ${esc(name)}，IP 改變後用戶會連不上。</p><div class="update-actions"><button class="btn sm" type="button" id="ddns-ip">改用公網 IP</button></div>`);
    $("#ddns-ip", box).addEventListener("click", async (e) => {
      e.target.disabled = true;
      try { const r = await api("PUT", "settings", { ...structuredClone(settings), public_host: "" }); toast(`公開地址已改為 ${r.public_host}`); await loadSettings(); }
      catch (err) { toast(err.message, true); e.target.disabled = false; }
    });
  }
  // The certificate (and passkeys) are for that name: left to the admin.
  if (!d.enabled && name && settings.panel.domain === name && !settings.panel.public_url)
    box.insertAdjacentHTML("beforeend", `<p class="note">面板和訂閱網址仍然用面板網域 ${esc(name)}，因為證書是它的。想連網址也改用 IP，請在「面板與防火牆」清空「面板網域」（通行密鑰會用不到）。</p>`);
  const b = $("#ddns-now", box);
  if (b) b.addEventListener("click", async () => {
    b.disabled = true;
    try { renderDDNS(await api("POST", "ddns/update")); toast("DDNS 已更新"); }
    catch (e) { toast(e.message, true); api("GET", "ddns").then(renderDDNS).catch(() => {}); }
  });
}
$("#settings-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  const g = (k) => f.get(k);
  const on = (k) => f.get(k) === "on";
  const s = structuredClone(settings);
  s.name = g("name"); s.public_host = g("public_host").trim(); s.location = g("location").trim().toUpperCase();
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
  Object.assign(s.client, { bypass_cn: on("cl_bypass"), remote_dns: g("cl_remote"), local_dns: g("cl_local"), update_interval_hours: num(g("cl_update")), min_app_version: g("cl_min").trim(), min_ios_version: g("cl_min_ios").trim() });
  Object.assign(s.panel, { listen: g("pn_listen"), path: g("pn_path"), tls: g("pn_tls"), domain: g("pn_domain"), public_url: g("pn_public").trim(), trusted_proxies: g("pn_proxies").trim(), ios_app_url: g("pn_ios").trim(), android_app_url: g("pn_android").trim() });
  Object.assign(s.firewall, { backend: g("fw_backend"), hide_internal_ports: on("fw_hide") });
  s.ddns = Object.assign(s.ddns || {}, {
    enabled: on("dd_on"), provider: g("dd_provider"), domain: g("dd_domain").trim(), zone: g("dd_zone").trim(),
    token: g("dd_token").trim(), username: g("dd_user").trim(), password: g("dd_pass"), server: g("dd_server").trim(),
    url: g("dd_url").trim(), ipv6: on("dd_v6"), interval: g("dd_interval").trim() || "5m", use_as_public_host: on("dd_public"),
  });
  s.update = Object.assign(s.update || {}, { auto_hotfix: on("up_hotfix"), auto_major: on("up_major"), window: g("up_window").trim() });
  const btn = $(".save-bar button", e.target);
  btn.disabled = true;
  try {
    const r = await api("PUT", "settings", s);
    const moved = r.public_host && r.public_host !== s.public_host ? `公開地址已改為 ${r.public_host}。` : "";
    toast((r.restart_needed ? "已儲存。面板設定需重新啟動 vpnhub 才生效" : "已儲存並套用") + (moved && "。" + moved));
    await loadSettings();
  } catch (err) { toast(err.message, true); }
  finally { btn.disabled = false; }
});
$("#password-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const f = new FormData(e.target);
  try { await api("POST", "password", { old: f.get("old"), new: f.get("new") }); toast("密碼已更新，請重新登入"); e.target.reset(); showLogin(); }
  catch (err) { toast(err.message, true); }
});

// ---------- add to the phone app ----------
async function addToApp() {
  let r;
  try { r = await api("POST", "app-link"); } catch (e) { toast(e.message, true); return; }
  if (!pkState) pkState = await api("GET", "passkeys").catch(() => null);
  const until = new Date(r.expires).toLocaleTimeString("zh-Hant", { hour12: false, hour: "2-digit", minute: "2-digit" });
  const pk = pkState && pkState.active ? "，再請你用通行密鑰確認一次" : "";
  modal(`<h2>加到手機 App</h2>
    <p class="muted">在手機上按「在 App 開啟」，或用手機相機掃描。App 會把這個面板加到「管理」${pk}。之後在 App 內不用再登入。</p>
    <div class="app-qr"><img src="${esc(r.qr)}" alt="加到 App 的二維碼"><small class="muted">只可使用一次，${esc(until)} 前有效。</small></div>
    <div class="app-actions">
      <a class="btn primary" href="${esc(r.open_url)}">在這部手機的 App 開啟</a>
      <button class="btn" type="button" data-copy-app>複製連結</button>
    </div>
    <div class="modal-foot"><button class="btn" type="button" data-close-modal>完成</button></div>`);
  $("[data-copy-app]").addEventListener("click", () => copy(r.open_url));
  $("[data-close-modal]").addEventListener("click", closeModal);
}
$("#add-to-app").addEventListener("click", addToApp);

// ---------- TLS certificate ----------
const TLS_MODES = [["self-signed", "自簽證書"], ["file", "網域證書"], ["acme", "Let's Encrypt（舊方式）"], ["off", "關閉（只用 HTTP）"]];
const fmtDay = (t) => new Date(t).toLocaleDateString("zh-Hant", { year: "numeric", month: "2-digit", day: "2-digit" });
const daysLeft = (t) => Math.floor((new Date(t) - Date.now()) / 864e5);
// Reads a certificate file; a binary (DER) one becomes PEM text.
async function readPEM(f, type) {
  if (f.size > 256 * 1024) throw new Error("檔案太大，不像證書");
  const b = new Uint8Array(await f.arrayBuffer());
  if (b[0] !== 0x30) return new TextDecoder().decode(b);
  if (/\.(pfx|p12)$/i.test(f.name)) throw new Error("不支援 .pfx / .p12，請先轉成 PEM（openssl pkcs12 -in 檔案 -nodes -out cert.pem）");
  const s = btoa(String.fromCharCode(...b)).replace(/.{64}/g, "$&\n");
  return `-----BEGIN ${type}-----\n${s}\n-----END ${type}-----\n`;
}
function certFacts(c) {
  const left = daysLeft(c.not_after);
  return `<dl class="cert">
    <div><dt>網域</dt><dd>${esc(c.names.join("、"))}</dd></div>
    <div><dt>簽發者</dt><dd>${esc(c.issuer || "—")}</dd></div>
    <div><dt>有效期至</dt><dd class="${left < 21 ? "bad" : ""}">${esc(fmtDay(c.not_after))}（${left < 0 ? "已過期" : `尚餘 ${left} 天`}）</dd></div>
  </dl>${c.why ? `<p class="note bad">${esc(c.why)}</p>` : ""}`;
}
async function loadTLS(warning = "") {
  const box = $("#tls");
  let t;
  try { t = await api("GET", "tls"); } catch { box.innerHTML = ""; return; }
  const own = t.mode === "file", ac = t.acme;
  const status = own && t.cert ? `<div class="update-head"><b>${daysLeft(t.cert.not_after) < 0 ? "證書已過期，暫時用自簽證書" : ac.auto ? "正在使用 Let's Encrypt 證書" : "正在使用自己的證書"}</b>${ac.auto ? "<span>到期前自動續期。</span>" : ""}</div>${certFacts(t.cert)}`
    : own ? `<div class="update-head"><b>證書用不到，暫時用自簽證書</b></div><p class="note bad">${esc(t.error)}</p>`
    : t.mode === "acme" ? `<div class="update-head"><b>正在使用 Let's Encrypt 證書</b><span>${esc(t.domain || "")}，自動續期。</span></div>`
    : t.mode === "self-signed" ? `<div class="update-head"><b>正在使用自簽證書</b><span>瀏覽器會警告；App 用證書指紋核對，不受影響。</span></div>`
    : `<div class="update-head"><b>面板沒有使用 TLS</b><span>只用 HTTP。</span></div>`;
  const here = own && t.cert && t.domain && location.hostname !== t.domain;
  const ways = [ac.ddns_provider ? ["ddns", `DNS 驗證：用 DDNS 的 ${providerName(ac.ddns_provider)} 帳戶`] : null, ...ac.providers.map((p) => [p, `DNS 驗證：${providerName(p)}`]), ["http", "80 端口驗證"]].filter(Boolean);
  const way = ac.auto ? (ac.method === "http" ? "http" : ac.provider || "ddns") : ways[0][0];
  box.innerHTML = `<section class="group">
    <div class="group-head"><h2>TLS / SSL 證書</h2><p>面板用網域開啟時不再出現警告。可以免費申請，或用你已有的證書。已用 IP 匯入的 App 和路由器不受影響。</p></div>
    <div class="group-body">
      <div class="update-box">${status}
        ${here ? `<p class="muted">面板新網址：<a href="${esc(t.panel_url)}">${esc(t.panel_url)}</a></p>` : ""}
        ${warning ? `<p class="note bad">${esc(warning)}</p>` : ""}
        ${t.restart_needed ? `<p class="note bad">要重新啟動 vpnhub 才生效。</p>` : ""}
        ${own ? `<div class="update-actions"><button class="btn sm danger" type="button" id="tls-off">改回自簽證書</button></div>` : ""}
      </div>
      <details class="more" ${!own || ac.auto || ac.busy ? "open" : ""}><summary>申請免費證書（Let's Encrypt）</summary>
        <form id="acme-form" class="tls-way" autocomplete="off">
          <div class="grid-2" style="display:grid;gap:16px">
            <label class="field">網域<input name="domain" value="${esc(ac.domain || "")}" placeholder="vpn.example.com" autocapitalize="off" spellcheck="false" required></label>
            <label class="field">驗證方法<select name="way">${ways.map(([v, l]) => `<option value="${esc(v)}" ${v === way ? "selected" : ""}>${esc(l)}</option>`).join("")}</select></label>
            <label class="field" data-way="cloudflare duckdns dnspod">API Token<input name="token" type="password" placeholder="${ac.provider ? "留空就用上次的" : ""}"></label>
            <label class="field" data-way="aliyun">AccessKey ID<input name="username" autocapitalize="off" spellcheck="false"></label>
            <label class="field" data-way="aliyun">AccessKey Secret<input name="password" type="password" placeholder="${ac.provider ? "留空就用上次的" : ""}"></label>
            <label class="field" data-way="dnspod">主域名（可留空）<input name="zone" placeholder="example.com" autocapitalize="off" spellcheck="false"></label>
          </div>
          <p class="muted" data-way="cloudflare">${CF_TOKEN}</p>
          <p class="muted" data-way="ddns cloudflare duckdns">不用開端口，網域也可以開啟 Cloudflare 的橙色雲。</p>
          <p class="muted" data-way="dnspod">Token 格式是 ID,Token。不用開端口。</p>
          <p class="muted" data-way="aliyun">${ALIYUN_HINT}</p>
          <p class="muted" data-way="http">網域要直接指向這部伺服器，80 端口要能從外面連到，而且沒有被其他程式使用。續期時也一樣。</p>
          <p class="form-error" role="alert">${esc(ac.busy ? "" : ac.error || "")}</p>
          <div class="acme-go"><button class="btn primary" type="submit" ${ac.busy ? "disabled" : ""}>${ac.auto ? "重新申請" : "申請證書"}</button>
            <span class="muted" role="status">${ac.busy ? esc(ac.step) + "…" : `按下即表示同意 Let's Encrypt 的<a href="https://letsencrypt.org/repository/" target="_blank" rel="noopener">服務條款</a>`}</span></div>
        </form></details>
      <details class="more" ${own && !ac.auto ? "open" : ""}><summary>用已有的證書</summary>
      <form id="tls-form" class="tls-way" autocomplete="off">
      <div class="cert-in">
        <div class="field"><div class="cert-top"><label for="tls-cert">證書（連中間證書）</label><label class="btn sm">上載檔案<input type="file" data-pem="tls-cert" data-type="CERTIFICATE" accept=".pem,.crt,.cer,.cert,.der,.txt,.pfx,.p12"></label></div>
          <textarea id="tls-cert" rows="7" spellcheck="false" autocapitalize="off" placeholder="-----BEGIN CERTIFICATE-----" aria-describedby="tls-cert-h"></textarea><small id="tls-cert-h">通常是 fullchain.pem 或 .crt</small></div>
        <div class="field"><div class="cert-top"><label for="tls-key">私鑰</label><label class="btn sm">上載檔案<input type="file" data-pem="tls-key" data-type="PRIVATE KEY" accept=".pem,.key,.der,.txt"></label></div>
          <textarea id="tls-key" rows="7" spellcheck="false" autocapitalize="off" placeholder="-----BEGIN PRIVATE KEY-----" aria-describedby="tls-key-h"></textarea><small id="tls-key-h">通常是 privkey.pem 或 .key；只存在這部伺服器，不會再顯示</small></div>
      </div>
      <label class="field">使用的網域<input id="tls-domain" value="${esc(own ? t.domain || "" : "")}" placeholder="留空就用證書內的網域" autocapitalize="off" spellcheck="false"><small>通配證書（*.example.com）要填，例如 vpn.example.com。網域要指向這部伺服器。</small></label>
      <p class="form-error" id="tls-error" role="alert"></p>
      <div><button class="btn primary" type="submit">${own ? "更換證書" : "使用這張證書"}</button></div></form></details>
    </div></section>`;
  bindACME(ac, own);
  const fail = (m) => { $("#tls-error").textContent = m; };
  $$("[data-pem]", box).forEach((i) => i.addEventListener("change", async () => {
    const f = i.files[0];
    i.value = "";
    if (!f) return;
    fail("");
    try { $("#" + i.dataset.pem).value = await readPEM(f, i.dataset.type); } catch (e) { fail(e.message); }
  }));
  $("#tls-form").addEventListener("submit", async (e) => {
    e.preventDefault();
    fail("");
    const body = { cert: $("#tls-cert").value, key: $("#tls-key").value, domain: $("#tls-domain").value.trim() };
    if (!body.cert.trim()) return fail("請先貼上或上載證書");
    const b = $("[type=submit]", e.target);
    b.disabled = true;
    try {
      const c = await api("PUT", "tls", { ...body, dry_run: true });
      if (!c.cert.trusted && !(await ask("這張證書不受信任，仍然使用？", `${c.cert.why}。用網域匯入過的 App 和路由器可能更新不到訂閱，要重新匯入。`, "仍然使用", true))) return;
      const r = await api("PUT", "tls", body);
      toast(r.restart_needed ? "已儲存證書，重新啟動 vpnhub 後生效" : "已換上證書，即時生效");
      settings = await api("GET", "settings");
      syncTLSFields();
      loadSecurity();
      await loadTLS(r.warning);
    } catch (err) { fail(err.message); }
    finally { b.disabled = false; }
  });
  const off = $("#tls-off");
  if (off) off.addEventListener("click", async () => {
    if (!(await ask("改回自簽證書？", "證書和私鑰會從伺服器刪除，也不再自動續期。用這張證書匯入的 App 要重新匯入，通行密鑰也會暫停使用。", "改回自簽", true))) return;
    try { await api("DELETE", "tls"); toast("已改回自簽證書"); settings = await api("GET", "settings"); syncTLSFields(); loadSecurity(); } catch (err) { toast(err.message, true); }
    loadTLS();
  });
}
// Let's Encrypt: the form, and watching a request until it ends.
let acmeTimer = 0;
function bindACME(ac, own) {
  const f = $("#acme-form"), way = f.elements.way;
  const show = () => $$("[data-way]", f).forEach((el) => { el.hidden = !el.dataset.way.split(" ").includes(way.value); });
  way.addEventListener("change", show);
  show();
  clearTimeout(acmeTimer);
  const watch = () => {
    acmeTimer = setTimeout(async () => {
      let t;
      try { t = await api("GET", "tls"); } catch { return watch(); }
      if (t.acme.busy) {
        const s = $("#acme-form [role=status]");
        if (s) s.textContent = t.acme.step + "…";
        return watch();
      }
      if (t.acme.error) toast(t.acme.error, true);
      else {
        toast("已換上 Let's Encrypt 證書，即時生效");
        settings = await api("GET", "settings");
        syncTLSFields();
        loadSecurity();
      }
      loadTLS(t.warning);
    }, 1500);
  };
  if (ac.busy) watch();
  f.addEventListener("submit", async (e) => {
    e.preventDefault();
    const g = (k) => f.elements[k].value.trim(), v = way.value;
    const b = $("[type=submit]", f), err = $(".form-error", f);
    err.textContent = "";
    b.disabled = true;
    try {
      if (own && !ac.auto && !(await ask("換成 Let's Encrypt 證書？", "申請成功後會取代現在的證書。用現在這張證書匯入的 App 可能要重新匯入。", "申請"))) { b.disabled = false; return; }
      const t = await api("POST", "tls/acme", { domain: g("domain"), method: v === "http" ? "http" : "dns", provider: v === "http" || v === "ddns" ? "" : v, token: g("token"), username: g("username"), password: g("password"), zone: g("zone") });
      $("[role=status]", f).textContent = t.acme.step + "…";
      watch();
    } catch (x) { err.textContent = x.message; b.disabled = false; }
  });
}
// The settings form keeps what the certificate section just changed.
function syncTLSFields() {
  const f = $("#settings-form");
  if (f.elements.pn_tls) { f.elements.pn_tls.value = settings.panel.tls; f.elements.pn_domain.value = settings.panel.domain || ""; }
}

// ---------- passkeys ----------
let pkState = null;
async function loadSecurity() {
  const box = $("#security");
  try { pkState = await api("GET", "passkeys"); } catch { box.innerHTML = ""; return; }
  const k = pkState;
  const rows = k.passkeys.map((p) => `<li class="${p.usable ? "" : "off"}"><div><b>${esc(p.name)}</b><span>${p.usable ? (p.last_used ? "上次使用：" + esc(fmtTime(p.last_used)) : "新增於 " + esc(fmtTime(p.created))) : "為 " + esc(p.rp_id) + " 建立，現在的網域用不到"}</span></div>
    <button class="btn sm danger" type="button" data-pk-del="${esc(p.id)}">刪除</button></li>`).join("");
  const usable = k.passkeys.some((p) => p.usable);
  const status = !k.eligible ? `<p class="note bad">${esc(k.reason)}</p>`
    : k.required && !k.active ? `<p class="note bad">已開啟，但這個網域（${esc(k.rp_id)}）沒有可用的通行密鑰，所以暫時只需要密碼。請新增一個。</p>`
    : k.active ? `<p class="note">已開啟：登入時輸入密碼後，要用通行密鑰確認。</p>`
    : `<p class="muted">開啟後，登入面板和 App 都要在密碼之後用通行密鑰確認（Face ID、指紋或螢幕鎖）。手機 App 確認一次之後不用再登入。</p>`;
  box.innerHTML = `<section class="group">
    <div class="group-head"><h2>通行密鑰（二步驗證）</h2><p>只支援通行密鑰。需要面板用網域和有效證書（自己的證書或 Let's Encrypt）。</p></div>
    <div class="group-body">
      ${status}
      ${rows ? `<ul class="pk-list">${rows}</ul>` : ""}
      <div class="pk-actions">
        <label class="switch"><input type="checkbox" id="pk-required" ${k.required ? "checked" : ""} ${k.eligible && (usable || k.required) ? "" : "disabled"}>登入時需要通行密鑰</label>
        <button class="btn" type="button" id="pk-add" ${k.eligible ? "" : "disabled"}><svg><use href="#i-plus"/></svg>在這部裝置新增通行密鑰</button>
      </div>
    </div></section>`;
  $("#pk-add").addEventListener("click", addPasskey);
  $("#pk-required").addEventListener("change", async (e) => {
    const on = e.target.checked;
    if (on && !(await ask("登入時需要通行密鑰？", "其他已登入的瀏覽器和 App 會被登出，要用密碼加通行密鑰再登入。", "開啟"))) { e.target.checked = false; return; }
    if (!on && !(await ask("關閉通行密鑰？", "之後只用密碼就可以登入。", "關閉", true))) { e.target.checked = true; return; }
    try {
      const r = await api("PUT", "passkeys/required", { required: on });
      if (r.token) sessionStorage.setItem(TOKEN_KEY, r.token);
      toast(on ? "已開啟通行密鑰" : "已關閉通行密鑰");
    } catch (err) { toast(err.message, true); }
    loadSecurity();
  });
  $$("[data-pk-del]").forEach((b) => b.addEventListener("click", async () => {
    const p = k.passkeys.find((x) => x.id === b.dataset.pkDel);
    const last = k.passkeys.length === 1 && k.required;
    if (!(await ask(`刪除「${p.name}」？`, last ? "這是最後一個通行密鑰，刪除後登入只需要密碼。" : "之後不能再用它登入。", "刪除", true))) return;
    try { await api("DELETE", "passkeys/" + encodeURIComponent(p.id)); toast("已刪除"); } catch (err) { toast(err.message, true); }
    loadSecurity();
  }));
}
async function addPasskey() {
  const b = $("#pk-add");
  b.disabled = true;
  try {
    if (!Passkey.supported()) throw { name: "NotSupportedError" };
    const r = await api("POST", "passkeys/begin");
    const credential = await Passkey.create(r.options);
    await api("POST", "passkeys/finish", { session: r.session, name: Passkey.deviceName(), credential });
    toast("已新增通行密鑰");
    loadSecurity();
  } catch (e) { toast(Passkey.message(e), true); b.disabled = false; }
}

// ---------- Multi Hop ----------
let hopState = null;
const regionName = (() => {
  let dn = null;
  try { dn = new Intl.DisplayNames(["zh-Hant-HK", "zh-Hant"], { type: "region" }); } catch { /* old browser */ }
  return (cc, fallback = "") => { try { return (cc && dn && dn.of(cc)) || fallback || cc || ""; } catch { return fallback || cc || ""; } };
})();
const PROVIDER = { nordvpn: "NordVPN", surfshark: "Surfshark", wireguard: "WireGuard 檔案" };
function exitLabel(x) {
  if (x.provider === "wireguard") return (x.country_name || "WireGuard") + (x.country ? "（" + regionName(x.country) + "）" : "");
  return regionName(x.country, x.country_name) + (x.city ? " " + x.city : "");
}
function exitOptions(exits, current) {
  const by = {};
  for (const x of exits) (by[x.provider] ||= []).push(x);
  let html = `<option value="">未選擇（用戶在 App 自己揀）</option>`;
  for (const p of Object.keys(PROVIDER)) {
    if (!by[p]) continue;
    const list = by[p].slice().sort((a, b) => exitLabel(a).localeCompare(exitLabel(b), "zh-Hant"));
    html += `<optgroup label="${esc(PROVIDER[p])}">${list.map((x) => `<option value="${esc(x.id)}" ${x.id === current ? "selected" : ""}>${esc(exitLabel(x))}</option>`).join("")}</optgroup>`;
  }
  return html;
}
async function loadHop() {
  const box = $("#hop");
  if (!box) return;
  try { hopState = await api("GET", "hop"); } catch { box.innerHTML = ""; return; }
  const h = hopState;
  const count = (p) => h.exits.filter((x) => x.provider === p).length;
  const nord = h.nord
    ? `<div class="hop-acct on"><div><b>NordVPN</b><span>已連接（${esc(fmtTime(h.nord))}），${count("nordvpn")} 個城市</span></div><button class="btn sm danger" type="button" data-hop-off="nordvpn">中斷連接</button></div>`
    : `<div class="hop-acct"><div><b>NordVPN</b><span>按「取得權杖」登入 Nord Account，按「產生新權杖」，揀「不會過期」，複製後貼在下面。伺服器會自動取得 NordLynx 金鑰和伺服器清單。</span></div>
        <div class="hop-form"><a class="btn sm" href="${esc(h.nord_page)}" target="_blank" rel="noopener">取得權杖</a><input id="hop-nord" type="password" autocomplete="off" placeholder="貼上存取權杖（Access token）"><button class="btn sm primary" type="button" id="hop-nord-go">連接</button></div></div>`;
  const ss = h.surfshark
    ? `<div class="hop-acct on"><div><b>Surfshark</b><span>已連接（${esc(fmtTime(h.surfshark))}），${count("surfshark")} 個地點</span></div><button class="btn sm danger" type="button" data-hop-off="surfshark">中斷連接</button></div>`
    : `<div class="hop-acct"><div><b>Surfshark</b><span>按「取得金鑰」登入 Surfshark，在「手動設定 → WireGuard」按「我沒有金鑰對 → 產生新的金鑰對」，複製私鑰（Private key）貼在下面。所有地點會自動列出。</span></div>
        <div class="hop-form"><a class="btn sm" href="${esc(h.surfshark_page)}" target="_blank" rel="noopener">取得金鑰</a><input id="hop-ss" type="password" autocomplete="off" placeholder="貼上私鑰（Private key）"><button class="btn sm primary" type="button" id="hop-ss-go">連接</button></div></div>`;
  const custom = h.custom.map((c) => `<li><div><b>${esc(c.name)}</b><span>${esc([regionName(c.country), c.city, c.endpoint].filter(Boolean).join("，"))}</span></div><button class="btn sm danger" type="button" data-hop-wg="${esc(c.id)}">刪除</button></li>`).join("");
  const inUse = h.in_use.map((x) => `<li class="${x.ready && !x.error ? "" : "off"}"><div><b>${esc(exitLabel(x))}</b><span>${esc(PROVIDER[x.provider] || x.provider)}，${x.users} 位用戶${x.server ? "，經 " + esc(x.server) : ""}${x.error ? "：" + esc(x.error) : x.ready ? "" : "：未準備好"}</span></div></li>`).join("");
  box.innerHTML = `<section class="group">
    <div class="group-head"><h2>多跳 Multi Hop（高級）</h2><p>用戶先連到這部伺服器，再經你的 NordVPN、Surfshark 或其他 WireGuard 伺服器去其他國家。在「用戶」頁逐位開啟；用戶在 App 揀出口，也可以只讓部分裝置或網域多跳。</p></div>
    <div class="group-body hop">
      ${nord}${ss}
      <div class="hop-acct"><div><b>WireGuard 檔案</b><span>其他 VPN 服務商（例如 ProtonVPN、Mullvad）或自己的伺服器：上載 WireGuard 設定檔 (.conf)。</span></div>
        <div class="hop-form"><input id="hop-wg-name" placeholder="名稱，例如 Proton 日本"><input id="hop-wg-cc" maxlength="2" placeholder="國家代碼 JP" style="max-width:9em"><label class="btn sm"><input id="hop-wg-file" type="file" accept=".conf,text/plain" hidden>選擇檔案並上載</label></div>
        ${custom ? `<ul class="pk-list">${custom}</ul>` : ""}</div>
      ${h.exits.length ? `<p class="muted">共 ${h.exits.length} 個出口${h.catalog_at && !zero(h.catalog_at) ? "，清單更新於 " + esc(fmtTime(h.catalog_at)) : ""}。<button class="btn sm" type="button" id="hop-refresh">立即更新清單</button></p>` : ""}
      ${h.catalog_error ? `<p class="note bad">${esc(h.catalog_error)}</p>` : ""}
      ${inUse ? `<h3 class="hop-h">使用中的出口</h3><ul class="pk-list">${inUse}</ul>` : ""}
    </div></section>`;
  const run = async (b, f, ok) => {
    if (b) b.disabled = true;
    try { await f(); toast(ok); } catch (e) { toast(e.message, true); }
    loadHop();
  };
  const go = $("#hop-nord-go");
  if (go) go.addEventListener("click", () => run(go, () => api("PUT", "hop/nordvpn", { token: $("#hop-nord").value.trim() }), "已連接 NordVPN"));
  const sg = $("#hop-ss-go");
  if (sg) sg.addEventListener("click", () => run(sg, () => api("PUT", "hop/surfshark", { private_key: $("#hop-ss").value.trim() }), "已連接 Surfshark"));
  $$("[data-hop-off]").forEach((b) => b.addEventListener("click", async () => {
    const p = PROVIDER[b.dataset.hopOff];
    if (!(await ask(`中斷 ${p}？`, "經這個服務商多跳的用戶會即時斷線，直到選擇其他出口。", "中斷連接", true))) return;
    run(b, () => api("DELETE", "hop/" + b.dataset.hopOff), "已中斷 " + p);
  }));
  $$("[data-hop-wg]").forEach((b) => b.addEventListener("click", async () => {
    if (!(await ask("刪除這個 WireGuard 出口？", "正在用它的用戶要另揀出口。", "刪除", true))) return;
    run(b, () => api("DELETE", "hop/wireguard/" + encodeURIComponent(b.dataset.hopWg)), "已刪除");
  }));
  $("#hop-wg-file").addEventListener("change", async (e) => {
    const f = e.target.files[0];
    if (!f) return;
    if (f.size > 64 * 1024) { toast("檔案太大，不像 WireGuard 設定檔", true); return; }
    const conf = await f.text();
    const name = $("#hop-wg-name").value.trim() || f.name.replace(/\.conf$/i, "");
    run(null, () => api("POST", "hop/wireguard", { name, country: $("#hop-wg-cc").value.trim(), conf }), "已加入 " + name);
  });
  const rf = $("#hop-refresh");
  if (rf) rf.addEventListener("click", () => run(rf, () => api("POST", "hop/refresh"), "已更新清單"));
}

// The user drawer's Multi Hop part.
async function userHopPart(u) {
  let h = hopState;
  if (!h) { try { h = hopState = await api("GET", "hop"); } catch { return ""; } }
  const ready = h.nord || h.surfshark || h.custom.length;
  if (!ready) return `<details class="more"><summary>多跳（高級）</summary><p class="muted" style="padding:8px 2px">先在「設定 → 多跳 Multi Hop」連接 NordVPN、Surfshark 或上載 WireGuard 檔案。</p></details>`;
  return `<details class="more" ${u.multi_hop ? "open" : ""}><summary>多跳（高級）</summary>
    <div class="links">
      <label class="switch"><input type="checkbox" id="u-hop" ${u.multi_hop ? "checked" : ""}>允許 ${esc(u.name)} 使用多跳</label>
      <label class="field">出口<select id="u-hop-exit" ${u.multi_hop ? "" : "disabled"}>${exitOptions(h.exits, u.hop_exit || "")}</select><small>用戶可以在 App 自己改；只揀選了的出口會連線。</small></label>
    </div></details>`;
}
function bindUserHop(u) {
  const sw = $("#u-hop"), sel = $("#u-hop-exit");
  if (!sw) return;
  sw.addEventListener("change", async () => {
    sel.disabled = !sw.checked;
    try { await api("PATCH", "users/" + u.id, { multi_hop: sw.checked }); u.multi_hop = sw.checked; toast(sw.checked ? `已允許 ${u.name} 使用多跳` : "已關閉多跳"); }
    catch (e) { toast(e.message, true); sw.checked = !sw.checked; sel.disabled = !sw.checked; }
  });
  sel.addEventListener("change", async () => {
    sel.disabled = true;
    try { await api("PATCH", "users/" + u.id, { hop_exit: sel.value }); u.hop_exit = sel.value; toast("已更改出口"); }
    catch (e) { toast(e.message, true); }
    sel.disabled = false;
  });
}

// ---------- boot ----------
api("GET", "status").then(() => { showApp(); go(viewFromHash(), false); }).catch(() => showLogin());
