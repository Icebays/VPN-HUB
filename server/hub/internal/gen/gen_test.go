package gen

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func newTestStore(t *testing.T) (*core.Settings, *core.State, *core.User) {
	t.Helper()
	s := core.DefaultSettings()
	s.PublicHost = "203.0.113.10"
	store, _, err := core.Init(t.TempDir(), s, "admin", "pw")
	if err != nil {
		t.Fatal(err)
	}
	var user *core.User
	err = store.Update(func(s *core.Settings, st *core.State) error {
		var err error
		user, err = core.AddUser(s, st, "alice", "", nil)
		if err != nil {
			return err
		}
		_, err = core.AddUser(s, st, "bob", "", nil)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	var set *core.Settings
	var state *core.State
	store.Read(func(a *core.Settings, b *core.State) { set, state = a, b })
	return set, state, user
}

// singBoxCheck runs `sing-box check` when SING_BOX points to a binary.
func singBoxCheck(t *testing.T, name string, cfg []byte) {
	t.Helper()
	bin := os.Getenv("SING_BOX")
	if bin == "" {
		t.Logf("SING_BOX not set, skipping sing-box check of %s", name)
		return
	}
	dir := t.TempDir()
	p := filepath.Join(dir, name+".json")
	if err := os.WriteFile(p, cfg, 0o600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(bin, "check", "-c", p, "-D", dir)
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("sing-box check %s failed: %v\n%s\n%s", name, err, out, cfg)
	}
	if strings.Contains(strings.ToLower(string(out)), "deprecated") {
		t.Errorf("sing-box check %s reports deprecated options:\n%s", name, out)
	}
}

func TestServerConfig(t *testing.T) {
	s, st, _ := newTestStore(t)
	cfg, err := ServerConfig(s, st, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	var m map[string]any
	if err := json.Unmarshal(cfg, &m); err != nil {
		t.Fatal(err)
	}
	if n := len(m["inbounds"].([]any)); n != 4 {
		t.Errorf("want 4 inbounds, got %d", n)
	}
	if n := len(m["endpoints"].([]any)); n != 2 {
		t.Errorf("want 2 endpoints, got %d", n)
	}
	singBoxCheck(t, "server", cfg)
}

func TestClientConfigs(t *testing.T) {
	s, st, u := newTestStore(t)
	no := false
	for _, o := range []ClientOptions{
		{Mode: "tun", Platform: "ios", ClashAPI: true, ClashAPISecret: "x"},
		{Mode: "tun", Platform: "openwrt"},
		{Mode: "proxy", Platform: "windows"},
		{Mode: "socks", Platform: "android", BypassCN: &no},
	} {
		cfg, err := ClientConfig(s, st, u, o)
		if err != nil {
			t.Fatal(err)
		}
		singBoxCheck(t, "client-"+o.Mode+"-"+o.Platform, cfg)
	}
}
