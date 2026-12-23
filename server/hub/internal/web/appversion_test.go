package web

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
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
		if code == 403 && (!strings.Contains(body, "請更新到 3.6.1") || (c.platform != "ios") != strings.Contains(body, releasesURL)) {
			t.Errorf("%+v: %s", c, body)
		}
	}

	set("3.6.0", "3.5.0")
	_, body := get("/info", "vpnhub-app/3.6.1")
	var info struct{ App appInfo }
	if err := json.Unmarshal([]byte(body), &info); err != nil {
		t.Fatal(err)
	}
	if want := (appInfo{Latest: "3.6.1", Min: "3.6.0", MinIOS: "3.5.0", Android: releasesURL, Desktop: releasesURL}); info.App != want {
		t.Errorf("got %+v", info.App)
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
