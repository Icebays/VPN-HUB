"use strict";
// The passkey step in the browser, for the panel and for the apps.
//   #do=login&ticket=…[&cb=vpnhub://admin-auth]  after the password
//   #do=register&t=<short token>&cb=…           add a passkey from the app
// With cb the result goes back to the app; the #fragment never reaches
// the server.
(() => {
  // A new #… on the open page (the app opened another step) starts over.
  addEventListener("hashchange", () => location.reload());
  const $ = (s) => document.querySelector(s);
  const h = new URLSearchParams(location.hash.slice(1));
  history.replaceState(null, "", location.pathname); // keep the ticket out of history
  const mode = h.get("do"), cb = h.get("cb") || "";
  const back = (q) => {
    if (!/^vpnhub:\/\/admin-auth$/.test(cb)) return false;
    const url = cb + "?" + new URLSearchParams(q);
    $("#pk-back").href = url;
    $("#pk-back").hidden = false;
    location.href = url;
    return true;
  };
  async function post(path, body, token) {
    const headers = { "Content-Type": "application/json" };
    if (token) headers.Authorization = "Bearer " + token;
    const r = await fetch("api/" + path, { method: "POST", headers, credentials: "same-origin", body: JSON.stringify(body) });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(d.error || "伺服器錯誤 " + r.status);
    return d;
  }
  const err = (e) => { $("#pk-error").textContent = Passkey.message(e); };
  const go = $("#pk-go");
  if (!Passkey.supported()) { err({ name: "NotSupportedError" }); go.disabled = true; return; }

  if (mode === "login") {
    const ticket = h.get("ticket");
    go.addEventListener("click", async () => {
      go.disabled = true; $("#pk-error").textContent = "";
      try {
        const opts = await post("login/passkey/begin", { ticket });
        const credential = await Passkey.get(opts);
        const d = await post("login/passkey/finish", { ticket, credential });
        if (d.code) {
          $("#pk-title").textContent = "已確認";
          $("#pk-what").textContent = "正在返回 App…";
          go.hidden = true;
          back({ code: d.code });
          return;
        }
        if (d.token) sessionStorage.setItem("vh_token", d.token);
        location.replace("./");
      } catch (e) { err(e); }
      finally { go.disabled = false; }
    });
  } else if (mode === "register") {
    const token = h.get("t");
    $("#pk-title").textContent = "新增通行密鑰";
    $("#pk-what").textContent = "之後登入這個面板，輸入密碼後要用通行密鑰確認。通行密鑰存在這部裝置（或 iCloud 鑰匙圈／Google 密碼管理工具）。";
    $("#pk-name-row").hidden = false;
    $("#pk-name").value = Passkey.deviceName();
    go.textContent = "建立通行密鑰";
    go.addEventListener("click", async () => {
      go.disabled = true; $("#pk-error").textContent = "";
      try {
        const b = await post("passkeys/begin", {}, token);
        const credential = await Passkey.create(b.options);
        await post("passkeys/finish", { session: b.session, name: $("#pk-name").value, credential }, token);
        $("#pk-title").textContent = "已新增通行密鑰";
        $("#pk-what").textContent = "可以返回 App。";
        go.hidden = true; $("#pk-name-row").hidden = true;
        back({ done: "passkey" });
      } catch (e) { err(e); }
      finally { go.disabled = false; }
    });
  } else {
    $("#pk-title").textContent = "連結不完整";
    $("#pk-what").textContent = "請回到面板或 App 再試一次。";
    go.hidden = true;
  }
})();
