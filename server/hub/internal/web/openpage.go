package web

import (
	"html/template"
	"net/http"
	"net/url"
	"strings"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// The "open in app" page. vpnhub:// links only work where the app is
// installed and where the link is clickable (chat apps show them as
// plain text), so links meant for people are https links to this page.
// It opens the app, or sends the person to download it: Android to the
// GitHub release, iPhone to the App Store listing once panel.ios_app_url
// is set, else the GitHub release.
//
// The vpnhub:// link rides in the #fragment, which browsers never send
// to the server or to a CDN in front of it.

const (
	releasesURL   = "https://github.com/icebays/vpn-hub/releases/latest"
	androidPkg    = "com.vpnhub.vpnhub"
	defaultAppURL = releasesURL
)

// fragEscape is encodeURIComponent.
func fragEscape(s string) string { return strings.ReplaceAll(url.QueryEscape(s), "+", "%20") }

// OpenURL is the https page that opens link in the app.
func OpenURL(set core.Settings, link string) string {
	return BaseURL(set) + "/s/open#" + fragEscape(link)
}

// ShareURL is a user's subscription as a link to send them.
func ShareURL(set core.Settings, token string) string {
	return BaseURL(set) + "/s/" + token + "/open"
}

type openCfg struct {
	IOS     string `json:"ios"`
	Android string `json:"android"`
	Desktop string `json:"desktop"`
	Package string `json:"package"`
	Name    string `json:"name"`
	// Direct: the hub hands on the Android app (appdownload.go).
	Direct bool `json:"direct"`
}

func (s *Server) handleOpenPage(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	c := openCfg{IOS: set.Panel.IOSAppURL, Android: set.Panel.AndroidAppURL, Desktop: releasesURL, Package: androidPkg, Name: set.Name, Direct: s.passesApp(set)}
	if c.IOS == "" {
		c.IOS = defaultAppURL
	}
	if c.Android == "" {
		c.Android = defaultAppURL
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'")
	_ = openTmpl.Execute(w, c)
}

// handleSubOpen sends a user's share link to the page with their import link.
func (s *Server) handleSubOpen(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var link string
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		link = AppImportLink(*set, st, BaseURL(*set)+"/s/"+u.Token)
	})
	page := "/s/open"
	if r.URL.Query().Get("old") == "1" {
		page += "?old=1"
	}
	w.Header().Set("Location", page+"#"+fragEscape(link))
	w.WriteHeader(http.StatusFound)
}

var openTmpl = template.Must(template.New("open").Parse(`<!doctype html>
<html lang="zh-Hant"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="robots" content="noindex">
<meta name="color-scheme" content="dark light">
<title>在 VPN-HUB 開啟</title>
<style>
:root{--bg:#0d1830;--card:#14233f;--line:#243a63;--ink:#eef3ff;--dim:#9fb0d0;--acc:#3d8bff;--ok:#2fd39a}
@media (prefers-color-scheme:light){:root{--bg:#eef2f9;--card:#fff;--line:#d5deee;--ink:#0d1830;--dim:#5a6a88}}
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;background:var(--bg);color:var(--ink);
font:16px/1.55 -apple-system,BlinkMacSystemFont,"PingFang HK","Noto Sans TC","Microsoft JhengHei",sans-serif;padding:24px}
main{width:100%;max-width:380px;background:var(--card);border:1px solid var(--line);border-radius:22px;padding:28px 24px 22px}
.mark{width:56px;height:56px;border-radius:15px;background:linear-gradient(150deg,#3d8bff,#1d4fb8);display:grid;place-items:center;margin-bottom:18px}
.mark svg{width:30px;height:30px}
h1{font-size:22px;line-height:1.3;margin:0 0 6px}
p{margin:0 0 18px;color:var(--dim)}
.btn{display:block;width:100%;text-align:center;text-decoration:none;font:inherit;font-weight:600;border-radius:14px;padding:14px;border:0;cursor:pointer}
.primary{background:var(--acc);color:#fff}
.ghost{background:transparent;color:var(--ink);border:1px solid var(--line);margin-top:10px}
.btn:focus-visible{outline:3px solid var(--ok);outline-offset:2px}
.note{font-size:13px;margin:16px 0 0;color:var(--dim)}
.warn{background:rgba(255,190,60,.14);border:1px solid rgba(255,190,60,.4);color:var(--ink);border-radius:12px;padding:10px 12px;font-size:14px;margin:0 0 16px}
[hidden]{display:none!important}
</style></head><body>
<main>
<div class="mark" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7 3v6c0 4.4-3 8-7 9-4-1-7-4.6-7-9V6z"/><path d="M9 12l2 2 4-4"/></svg></div>
<h1 id="title">在 VPN-HUB App 開啟</h1>
<p id="what"></p>
<div class="warn" id="inapp" hidden>這個 App 內的瀏覽器不能打開其他 App。請按右上角「⋯」，選擇「在瀏覽器開啟」。</div>
<div class="warn" id="old" hidden>由 3.6.1 或之前的版本更新：先按「下載 App」，再刪除手機上的舊 App（只需這一次），然後打開下載好的檔案安裝。裝好後回到這頁按「開啟 App」，訂閱就會加回去。</div>
<a class="btn primary" id="open" href="#">開啟 App</a>
<a class="btn ghost" id="get" href="#">下載 App</a>
<p class="note" id="hint">還沒安裝 App？按「下載 App」，安裝後回到這頁再按「開啟 App」。</p>
<p class="note" id="bad" hidden>這個連結不完整，請向管理員再要一次。</p>
</main>
<script>
(function(){
var C={{.}};
var raw=location.hash.slice(1),link="";
try{link=decodeURIComponent(raw)}catch(e){}
var ua=navigator.userAgent||"";
var android=/Android/i.test(ua);
var ios=/iPhone|iPad|iPod/i.test(ua)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1);
var inapp=/MicroMessenger|WeChat|QQ\/|Weibo|Line\/|FBAN|FBAV|Instagram/i.test(ua);
var $=function(id){return document.getElementById(id)};
var get=android?C.android:ios?C.ios:C.desktop;
$("get").href=get;
if(!/^vpnhub:\/\/[a-z]+\?/.test(link)){$("bad").hidden=false;$("open").hidden=true;$("what").textContent="";return}
var q={};link.split("?")[1].split("&").forEach(function(kv){var i=kv.indexOf("=");try{q[decodeURIComponent(kv.slice(0,i))]=decodeURIComponent(kv.slice(i+1).replace(/\+/g," "))}catch(e){}});
var host=link.slice(9,link.indexOf("?"));
var name=q.n||q.name||C.name||"VPN-HUB";
if(host==="admin"){$("title").textContent="把管理面板加到 App";$("what").textContent="在 App 管理「"+name+"」。連結只可使用一次，十分鐘內有效。"}
else{$("title").textContent="導入「"+name+"」";$("what").textContent="把這個訂閱加到 VPN-HUB App，之後在 App 內一鍵連接。"}
var target=link,noapp=C.android,asked=/[?&]get=1/.test(location.search),old=/[?&]old=1/.test(location.search);
// The person's own hub hands on the app, for those who cannot reach
// GitHub. Only from this very host: the link may have come from anyone.
var tok=/\/s\/([A-Za-z0-9_-]{16,})$/.exec(q.url||"");
if(android&&C.direct&&host==="import"&&tok){$("get").href="/s/"+tok[1]+"/android.apk";noapp=location.origin+"/s/open?get=1#"+raw}
if(android&&host==="import"){$("old").hidden=false;if(old){$("title").textContent="更新 VPN-HUB App";$("what").textContent="";$("hint").hidden=true;$("get").className="btn primary";$("open").className="btn ghost";$("open").before($("get"))}else $("old").className="note"}
if(android){target="intent://"+link.slice(9)+"#Intent;scheme=vpnhub;package="+C.package+";S.browser_fallback_url="+encodeURIComponent(noapp)+";end"}
$("open").href=target;
if(inapp){$("inapp").hidden=false;return}
if(!android&&!ios){$("hint").textContent="在電腦上：安裝桌面版 App 後按「開啟 App」，或用手機掃描管理員的二維碼。";return}
var left=false;
document.addEventListener("visibilitychange",function(){if(document.hidden)left=true});
window.addEventListener("pagehide",function(){left=true});
if(android){if(!asked&&!old)location.href=target;return}
// iPhone: open on the tap (Safari asks first otherwise); if no app takes
// the link the page is still here, so go to the download.
$("open").addEventListener("click",function(){left=false;setTimeout(function(){if(!left&&!document.hidden)location.href=C.ios},2000)});
})();
</script>
</body></html>`))
