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
	// Direct: the hub hands on the Android app (appdownload.go); Files:
	// the desktop ones.
	Direct bool `json:"direct"`
	Files  bool `json:"files"`
}

func (s *Server) handleOpenPage(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	c := openCfg{IOS: set.Panel.IOSAppURL, Android: set.Panel.AndroidAppURL, Desktop: releasesURL, Package: androidPkg, Name: set.Name, Direct: s.passesApp(set), Files: s.Updater != nil}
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
:root{--bg:#000;--card:#111215;--line:#2b2e36;--ink:#f3f4f7;--dim:#8e94a3;--acc:#26418a;--dash:#5e8dff;--ok:#35d49a}
@media (prefers-color-scheme:light){:root{--bg:#f1f3f8;--card:#fff;--line:#d9dfea;--ink:#0b1430;--dim:#5e6986;--acc:#1b2d5b;--dash:#2f62f0}}
*{box-sizing:border-box}
body{margin:0;min-height:100vh;display:grid;place-items:center;background:var(--bg);color:var(--ink);
font:16px/1.55 -apple-system,BlinkMacSystemFont,"PingFang HK","Noto Sans TC","Microsoft JhengHei",sans-serif;padding:24px}
main{width:100%;max-width:380px;background:var(--card);border:1px solid var(--line);border-radius:22px;padding:28px 24px 22px}
.word{display:block;height:24px;width:auto;margin-bottom:20px;fill:currentColor}.word .dash{fill:var(--dash)}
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
<svg class="word" role="img" aria-label="VPN-HUB" viewBox="0 0 519.6 100"><path d="M0 0 0.7 14.9 27.3 14.9 28 0ZM52 0 45.9 14.9 72.4 14.9 80 0ZM140.3 7.9 136.9 4.6 132.9 2.1 128.1 0.5 123 0 105 0 80 0 76.6 14.9 143.6 14.9 142.7 12ZM212 0 208.6 14.9 233.6 14.9 237 0ZM184 0 159 0 155.6 14.9 191.9 14.9 188 0ZM338 0 334.6 14.9 359.6 14.9 363 0ZM289 0 285.6 14.9 310.6 14.9 314 0ZM421 0 417.6 14.9 442.6 14.9 446 0ZM372 0 368.6 14.9 393.6 14.9 397 0ZM515.6 7.6 512.4 4.4 508.5 2 504 0.5 499 0 480 0 455 0 451.6 14.9 519 14.9 518 11.6ZM1 21.3 1.8 36.2 26.2 36.2 26.9 21.3ZM43.2 21.3 37.1 36.2 61.5 36.2 69.1 21.3ZM143.8 27 144.5 21.7 144.4 21.3 117.9 21.3 118.4 22.1 118.9 23.6 119 25.3 118.7 27.1 118 30.4 117.4 32.1 116.5 33.8 115.3 35.4 114.5 36.2 141.4 36.2 142.2 33.6ZM96.6 36.2 100.1 21.3 75.1 21.3 71.6 36.2ZM207.1 21.3 203.6 36.2 228.6 36.2 232.1 21.3ZM154.1 21.3 150.6 36.2 197.4 36.2 193.5 21.3ZM333.1 21.3 329.6 36.2 354.6 36.2 358.1 21.3ZM284.1 21.3 280.6 36.2 305.6 36.2 309.1 21.3ZM416.1 21.3 412.6 36.2 437.6 36.2 441.1 21.3ZM367.1 21.3 363.6 36.2 388.6 36.2 392.1 21.3ZM471.6 36.2 475.1 21.3 450.1 21.3 446.6 36.2ZM519.6 21.3 492.9 21.3 493.4 22.1 493.9 23.6 494 25.3 493.7 27.1 493 30.4 492.4 32.1 491.5 33.8 490.3 35.4 489.5 36.2 516.6 36.2 519 26ZM2.1 42.6 2.8 57.4 25.1 57.4 25.9 42.6ZM34.5 42.6 28.3 57.4 50.7 57.4 58.3 42.6ZM137.8 44 138.6 42.6 70.2 42.6 66.7 57.4 122.2 57.4 125.1 56.1 129.9 52.7 134.2 48.6ZM202.2 42.6 200.7 49 199 42.6 149.2 42.6 145.7 57.4 170.7 57.4 172.2 51 173.9 57.4 223.7 57.4 227.2 42.6ZM328.2 42.6 324.7 57.4 349.7 57.4 353.2 42.6ZM411.2 42.6 407.7 57.4 432.7 57.4 436.2 42.6ZM362.2 42.6 358.7 57.4 383.7 57.4 387.2 42.6ZM515.5 57.4 515.8 55.5 515.5 51.7 514.5 48.3 513.4 46.3 514.3 44.5 515 42.6 445.2 42.6 441.7 57.4ZM3.1 63.8 3.9 78.7 39.8 78.7 47.4 63.8 25.7 63.8 24.7 66.2 24.8 63.8ZM86.8 78.7 90.3 63.8 65.3 63.8 61.8 78.7ZM175.5 63.8 179.4 78.7 218.8 78.7 222.3 63.8ZM165.8 78.7 169.3 63.8 144.3 63.8 140.8 78.7ZM274.3 63.8 270.8 78.7 295.8 78.7 299.3 63.8ZM344.8 78.7 348.3 63.8 323.3 63.8 319.8 78.7ZM429.8 70 431.3 63.8 406.3 63.8 404.2 72.9 403.6 74.7 402.7 76.4 401.5 77.9 400.6 78.7 426.4 78.7 427.9 75.9ZM380.1 76.4 379.9 74.7 380.2 72.9 382.3 63.8 357.3 63.8 355.8 70 355.1 75.9 355.3 78.7 381 78.7 380.5 77.9ZM461.8 78.7 465.3 63.8 440.3 63.8 436.8 78.7ZM512.4 72 514.3 63.8 487.1 63.8 487.6 64.6 488 66.2 488.2 67.9 487.9 69.6 487.2 72.9 486.6 74.7 485.7 76.4 484.5 77.9 483.6 78.7 509.9 78.7 510.6 77.5ZM28.9 100 36.5 85.1 4.2 85.1 4.9 100ZM81.9 100 85.4 85.1 60.4 85.1 56.9 100ZM213.9 100 217.4 85.1 181.1 85.1 184.9 100 188.9 100ZM160.9 100 164.4 85.1 139.4 85.1 135.9 100ZM294.4 85.1 269.4 85.1 265.9 100 290.9 100ZM339.9 100 343.4 85.1 318.4 85.1 314.9 100ZM363.4 94.9 368 97.7 373.2 99.4 378.9 100 392.9 100 398.9 99.4 404.9 97.7 410.7 94.9 416.2 91.2 420.9 86.7 422.1 85.1 356.6 85.1 357 86.7 359.7 91.2ZM456.9 100 477.9 100 483.5 99.5 489.1 97.9 494.6 95.3 499.6 91.8 504.1 87.6 505.9 85.1 435.4 85.1 431.9 100Z"/><path class="dash" d="M328.2 42.6 324.7 57.4 233.7 57.4 237.2 42.6Z"/></svg>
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
var pc=/Windows/i.test(ua)?"Windows.zip":/Macintosh/i.test(ua)?"macOS.dmg":/Linux|X11/i.test(ua)?"Linux.tar.gz":"";
if(!android&&!ios&&pc&&C.files&&host==="import"&&tok)$("get").href="/s/"+tok[1]+"/get/VPN-HUB-Client-"+pc;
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
