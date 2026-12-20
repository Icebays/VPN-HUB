"use strict";
// Passkey (WebAuthn) helpers shared by the panel and passkey.html.
// The server speaks the JSON form of the options and responses
// (binary as base64url); older browsers need the conversion by hand.
const Passkey = (() => {
  const dec = (s) => {
    const b = atob(s.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (s.length % 4)) % 4));
    return Uint8Array.from(b, (c) => c.charCodeAt(0));
  };
  const enc = (buf) => {
    let s = "";
    for (const x of new Uint8Array(buf)) s += String.fromCharCode(x);
    return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  };
  const ids = (list) => (list || []).map((c) => ({ ...c, id: dec(c.id) }));
  function requestOptions(o) {
    const p = o.publicKey || o;
    return { ...p, challenge: dec(p.challenge), allowCredentials: ids(p.allowCredentials) };
  }
  function creationOptions(o) {
    const p = o.publicKey || o;
    return { ...p, challenge: dec(p.challenge), user: { ...p.user, id: dec(p.user.id) }, excludeCredentials: ids(p.excludeCredentials) };
  }
  function toJSON(c) {
    const r = c.response;
    const out = { id: c.id, rawId: enc(c.rawId), type: c.type, clientExtensionResults: c.getClientExtensionResults ? c.getClientExtensionResults() : {}, response: { clientDataJSON: enc(r.clientDataJSON) } };
    if (c.authenticatorAttachment) out.authenticatorAttachment = c.authenticatorAttachment;
    if (r.attestationObject) {
      out.response.attestationObject = enc(r.attestationObject);
      if (r.getTransports) out.response.transports = r.getTransports();
    } else {
      out.response.authenticatorData = enc(r.authenticatorData);
      out.response.signature = enc(r.signature);
      if (r.userHandle) out.response.userHandle = enc(r.userHandle);
    }
    return out;
  }
  // Browser errors in words the admin can act on.
  function message(e) {
    switch (e && e.name) {
      case "NotAllowedError": return "已取消，或等候太久。請再按一次。";
      case "InvalidStateError": return "這部裝置已經有這個面板的通行密鑰。";
      case "SecurityError": return "這個網址不能使用通行密鑰：請用面板的網域（https）打開。";
      case "NotSupportedError": return "這個瀏覽器不支援通行密鑰。";
    }
    return (e && e.message) || String(e);
  }
  const supported = () => !!(window.PublicKeyCredential && navigator.credentials);
  async function get(options) {
    return toJSON(await navigator.credentials.get({ publicKey: requestOptions(options) }));
  }
  async function create(options) {
    return toJSON(await navigator.credentials.create({ publicKey: creationOptions(options) }));
  }
  // A name for a new passkey, from the device it is made on.
  function deviceName() {
    const ua = navigator.userAgent;
    if (/iPhone/.test(ua)) return "iPhone";
    if (/iPad/.test(ua) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)) return "iPad";
    if (/Android/.test(ua)) return "Android";
    if (/Mac/.test(ua)) return "Mac";
    if (/Windows/.test(ua)) return "Windows";
    return "通行密鑰";
  }
  return { get, create, message, supported, deviceName };
})();
