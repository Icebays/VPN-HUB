package web

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/hop"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
	"github.com/icebays/vpn-hub/server/hub/internal/update"
)

func TestOldApps(t *testing.T) {
	s, token := appVersionServer(t)
	get := func(path, agent string) (int, string) {
		r := httptest.NewRequest(http.MethodGet, "/s/"+token+path, nil)
		r.Header.Set("User-Agent", agent)
		w := httptest.NewRecorder()
		s.Handler().ServeHTTP(w, r)
		return w.Code, w.Body.String()
	}
	profile := func(platform, agent string) (int, string) {
		return get("?format=singbox&mode=socks&platform="+platform, agent)
	}
	set := func(app, ios string) {
		if err := s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error {
			set.Client.MinAppVersion, set.Client.MinIOSVersion = app, ios
			return nil
		}); err != nil {
			t.Fatal(err)
		}
	}

	for _, c := range []struct {
		app, ios, platform, agent string
		want                      int
	}{
		{"", "", "android", oldAppAgent, 200},
		{"3.6.1", "", "android", oldAppAgent, 403},
		{"3.6.1", "", "windows", oldAppAgent, 403},
		{"3.6.1", "", "ios", oldAppAgent, 200},
		{"", "3.6.1", "ios", oldAppAgent, 403},
		{"3.6.0", "", "android", oldAppAgent, 200},
		// Newer apps are told by /info and leave time for the update.
		{"3.6.2", "", "android", "vpnhub-app/3.6.1", 200},
		{"3.6.1", "3.6.1", "ios", "sing-box 1.14.9", 200},
	} {
		set(c.app, c.ios)
		code, body := profile(c.platform, c.agent)
		if code != c.want {
			t.Errorf("%+v: got %d", c, code)
		}
		if code == 403 && (!strings.Contains(body, "請更新到 3.6.1") || !strings.Contains(body, map[string]string{"android": "/s/" + token + "/open", "windows": releasesURL}[c.platform])) {
			t.Errorf("%+v: %s", c, body)
		}
	}

	set("3.6.0", "3.5.0")
	_, body := get("/info", "vpnhub-app/3.6.1")
	var info struct{ App appInfo }
	if err := json.Unmarshal([]byte(body), &info); err != nil {
		t.Fatal(err)
	}
	// Signed with another key: the page tells to remove the old app first.
	set1 := s.settings()
	old := ShareURL(set1, token) + "?old=1"
	if want := (appInfo{Latest: "3.6.1", Min: "3.6.0", MinIOS: "3.5.0", Android: old, Desktop: releasesURL}); info.App != want {
		t.Errorf("got %+v", info.App)
	}
	for _, agent := range []string{"vpnhub-app/3.6.2", "vpnhub-app/dev"} {
		_, body = get("/info", agent)
		info.App = appInfo{}
		_ = json.Unmarshal([]byte(body), &info)
		if want := (appInfo{Latest: "3.6.1", Min: "3.6.0", MinIOS: "3.5.0", Android: releasesURL, Desktop: releasesURL, Direct: true}); info.App != want {
			t.Errorf("%s: got %+v", agent, info.App)
		}
	}
	for q, want := range map[string]string{"": "/s/open#", "?old=1": "/s/open?old=1#"} {
		r := httptest.NewRequest(http.MethodGet, "/s/"+token+"/open"+q, nil)
		w := httptest.NewRecorder()
		s.Handler().ServeHTTP(w, r)
		if l := w.Header().Get("Location"); !strings.HasPrefix(l, want+"vpnhub") {
			t.Errorf("%q goes to %s", q, l)
		}
	}
}

func TestAndroidAppThroughTheHub(t *testing.T) {
	apk := strings.Repeat("0123456789", 20000)
	var asked []string
	github := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = append(asked, r.URL.Path)
		if strings.Contains(r.URL.Path, "v9.9.9") {
			http.NotFound(w, r)
			return
		}
		http.ServeContent(w, r, "x.apk", time.Unix(1, 0), strings.NewReader(apk))
	}))
	defer github.Close()
	s, token := appVersionServer(t)
	s.Updater.Releases = github.URL
	get := func(path, rng string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodGet, path, nil)
		if rng != "" {
			r.Header.Set("Range", rng)
		}
		w := httptest.NewRecorder()
		s.Handler().ServeHTTP(w, r)
		return w
	}
	at := "/s/" + token + "/android.apk"
	if w := get(at, ""); w.Code != 200 || w.Body.String() != apk || w.Header().Get("Content-Length") != "200000" {
		t.Errorf("whole: %d, %d bytes, %v", w.Code, w.Body.Len(), w.Header())
	}
	if w := get(at+"?v=3.6.1", "bytes=199990-"); w.Code != 206 || w.Body.String() != "0123456789" || w.Header().Get("Content-Range") != "bytes 199990-199999/200000" {
		t.Errorf("rest: %d %q %v", w.Code, w.Body, w.Header())
	}
	if want := []string{"/latest/download/" + androidFile, "/download/v3.6.1/" + androidFile}; !slices.Equal(asked, want) {
		t.Errorf("asked for %v", asked)
	}
	asked = nil
	for path, want := range map[string]int{
		at + "?v=9.9.9": http.StatusGone, at + "?v=../../x": http.StatusBadGateway,
		"/s/0123456789abcdef0123/android.apk": http.StatusNotFound,
	} {
		if w := get(path, ""); w.Code != want {
			t.Errorf("%s: %d, want %d", path, w.Code, want)
		}
	}
	if len(asked) != 1 {
		t.Errorf("asked for %v", asked)
	}
	// Full: no more at the same time.
	var p passing
	for i := range perUserPass {
		if !p.start("a") {
			t.Fatal(i)
		}
	}
	if p.start("a") || !p.start("b") {
		t.Error("limit per user")
	}
	p.end("a")
	if !p.start("a") {
		t.Error("place not given back")
	}
}

func appVersionServer(t *testing.T) (*Server, string) {
	t.Helper()
	set := core.DefaultSettings()
	set.PublicHost, set.Firewall.Backend = "203.0.113.9", "none"
	dir := t.TempDir()
	// A request notes "last seen" after its answer.
	t.Cleanup(func() { time.Sleep(200 * time.Millisecond) })
	st, _, err := core.Init(dir, set, "admin", "password1")
	if err != nil {
		t.Fatal(err)
	}
	h, err := hub.New(st)
	if err != nil {
		t.Fatal(err)
	}
	var u *core.User
	if err := st.Update(func(set *core.Settings, st *core.State) (err error) {
		u, err = core.AddUser(set, st, "alice", "", nil)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	up := update.New("v3.6.1", func() core.UpdateSettings { return core.UpdateSettings{} }, func() {})
	return &Server{Hub: h, Updater: up, Geo: geo.New(), Hop: &hop.Manager{Store: st, C: hop.New(), Apply: h.Apply}}, u.Token
}

func TestMinVersion(t *testing.T) {
	for in, want := range map[string]string{"": "", " v3.6.1 ": "3.6.1", "3.6.0": "3.6.0", "3.6.2": "!", "3.6": "!", "new": "!"} {
		got, err := update.MinVersion(in, "3.6.1")
		if err != nil {
			got = "!"
		}
		if got != want {
			t.Errorf("%q: got %q", in, got)
		}
	}
}

// The panel can install any newer release, and what was passed over stays so.
func TestUpdateToAPickedVersion(t *testing.T) {
	github := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`[{"tag_name":"v3.8.0"},{"tag_name":"v3.7.0"},{"tag_name":"v3.6.1"},{"tag_name":"v3.6.0"}]`))
	}))
	defer github.Close()
	s, _ := appVersionServer(t)
	s.Updater = update.New("v3.6.1", func() (u core.UpdateSettings) {
		s.Hub.Store.Read(func(set *core.Settings, _ *core.State) { u = set.Update })
		return u
	}, func() {})
	s.Updater.API = github.URL
	apply := func(body string) (int, update.Status) {
		w := httptest.NewRecorder()
		s.handleUpdateApply(w, httptest.NewRequest(http.MethodPost, "/api/update/apply", strings.NewReader(body)))
		var st update.Status
		_ = json.Unmarshal(w.Body.Bytes(), &st)
		return w.Code, st
	}
	for _, v := range []string{"v3.6.0", "v3.6.1", "v3.7.1"} {
		for _, when := range []string{"now", "tonight"} {
			if code, _ := apply(`{"when":"` + when + `","version":"` + v + `"}`); code != http.StatusConflict {
				t.Errorf("%s %s: %d", when, v, code)
			}
		}
	}
	for _, c := range []struct{ body, target, skip string }{
		{`{"when":"tonight","version":"v3.7.0"}`, "v3.7.0", "v3.8.0"},
		{`{"when":"tonight","version":"v3.8.0"}`, "", ""},
		{`{"when":"cancel"}`, "", "v3.8.0"},
		{`{"when":"tonight"}`, "", ""},
	} {
		code, st := apply(c.body)
		if code != 200 || st.Target != c.target || st.Skip != c.skip || len(st.Versions) != 2 || (st.ScheduledAt == nil) != strings.Contains(c.body, "cancel") {
			t.Errorf("%s: %d %+v", c.body, code, st)
		}
	}
}

func TestReleaseFilesThroughTheHub(t *testing.T) {
	var asked []string
	github := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		asked = append(asked, r.URL.Path)
		_, _ = w.Write([]byte("file"))
	}))
	defer github.Close()
	s, token := appVersionServer(t)
	s.Updater.Releases = github.URL
	get := func(path string) *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		s.Handler().ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/s/"+token+path, nil))
		return w
	}
	if w := get("/get/latest"); w.Code != 200 || w.Body.String() != "v3.6.1\n" {
		t.Errorf("latest: %d %q", w.Code, w.Body)
	}
	for path, want := range map[string]int{
		"/get/VPN-HUB-Client-Windows.zip":                     200,
		"/get/VPN-HUB-OpenWrt-arm64.tar.gz?v=v3.7.0":          200,
		"/get/SHA256SUMS?v=3.7.0":                             200,
		"/get/SHA256SUMS":                                     502, // of which version?
		"/get/VPN-HUB-Server-Linux-amd64.tar.gz?v=3.7.0":      404,
		"/get/..%2F..%2Fx?v=3.7.0":                            404,
		"/get/VPN-HUB-OpenWrt-arm64.tar.gz?v=3.7.0%2F..%2F..": 502,
	} {
		if w := get(path); w.Code != want {
			t.Errorf("%s: %d, want %d", path, w.Code, want)
		}
	}
	slices.Sort(asked)
	if want := []string{"/download/files-v3.7.0/SHA256SUMS", "/download/files-v3.7.0/VPN-HUB-OpenWrt-arm64.tar.gz", "/latest/download/VPN-HUB-Client-Windows.zip"}; !slices.Equal(asked, want) {
		t.Errorf("asked for %v", asked)
	}
}

func TestRouterCommand(t *testing.T) {
	s, token := appVersionServer(t)
	cmd := func() (script, command string) {
		s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
			script, command = routerInstall(*set, st, &core.User{Token: token})
		})
		return
	}
	set := func(change func(*core.Settings)) {
		if err := s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error { change(set); return nil }); err != nil {
			t.Fatal(err)
		}
	}
	script, c := cmd()
	w := httptest.NewRecorder()
	s.Handler().ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/s/"+token+"/router.sh", nil))
	sum := sha256.Sum256(w.Body.Bytes())
	if w.Code != 200 || w.Body.String() != script || !strings.Contains(c, hex.EncodeToString(sum[:])) || !strings.Contains(c, "--no-check-certificate") {
		t.Errorf("our own certificate: %d %s", w.Code, c)
	}
	if strings.Contains(strings.ReplaceAll(script, `"$@"`, ""), "@") {
		t.Error("something left to fill in")
	}
	set(func(set *core.Settings) { set.Panel.PublicURL, set.Panel.TLS = "https://vpn.example.com/it's", "off" })
	if script, c = cmd(); strings.Contains(c, "no-check") || !strings.Contains(c, `'https://vpn.example.com/it'\''s/s/`) || !strings.Contains(script, "PIN=''") {
		t.Errorf("behind a proxy: %s", c)
	}
	set(func(set *core.Settings) { set.Panel.PublicURL = "" })
	if _, c = cmd(); c != "" {
		t.Errorf("no HTTPS: %s", c)
	}
}
