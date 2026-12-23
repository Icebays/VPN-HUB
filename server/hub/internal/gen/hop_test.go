package gen

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

const testKey = "YNXtAzepDqRv9H52osJVDQnznT5AL11eh9t6A1XGXHE="

// hopStore gives alice Multi Hop through a NordVPN city and bob through
// a WireGuard file; carol is allowed but her exit is not ready.
func hopStore(t *testing.T) (*core.Settings, *core.State, *core.User) {
	s, st, alice := newTestStore(t)
	bob := st.FindUser("bob")
	carol := *bob
	carol.ID, carol.Name, carol.Token = "carol-id", "carol", "carol-token-0123456789"
	st.Users = append(st.Users, &carol)
	conf, err := core.ParseWGConf("[Interface]\nPrivateKey = " + testKey + "\nAddress = 10.8.0.2\nDNS = 9.9.9.9\n\n[Peer]\nPublicKey = S27UOJOd0db8/ItIrFRn4PAHmJy0UrG0XD/L9bx5FkU=\nEndpoint = 198.51.100.7:51820\nAllowedIPs = 0.0.0.0/0\n")
	if err != nil {
		t.Fatal(err)
	}
	st.Hop = &core.HopState{
		Nord:    &core.NordAccount{Token: "t", PrivateKey: testKey},
		Custom:  []*core.CustomExit{{ID: "abc", Name: "My exit", Country: "JP", Conf: conf}},
		Catalog: []core.HopLocation{{ID: "nordvpn:2234906", Provider: core.HopNord, Country: "DE", City: "Hamburg"}, {ID: "wireguard:abc", Provider: core.HopWireGuard, Country: "JP"}},
		Peers:   map[string]*core.HopPeer{"nordvpn:2234906": {Host: "187.40.53.124", Port: 51820, PublicKey: "S27UOJOd0db8/ItIrFRn4PAHmJy0UrG0XD/L9bx5FkU="}},
	}
	alice.MultiHop, alice.HopExit = true, "nordvpn:2234906"
	if a := st.FindUser(alice.ID); a != nil {
		a.MultiHop, a.HopExit = true, "nordvpn:2234906"
	}
	bob.MultiHop, bob.HopExit = true, "wireguard:abc"
	carol.MultiHop, carol.HopExit = true, "nordvpn:999"
	return s, st, alice
}

func TestServerConfigHop(t *testing.T) {
	s, st, alice := hopStore(t)
	cfg, err := ServerConfig(s, st, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	out := string(cfg)
	for _, want := range []string{`"alice+hop"`, `"bob+hop"`, ExitTag("nordvpn:2234906"), ExitTag("wireguard:abc"), `"103.86.96.100"`, `"9.9.9.9"`, HopOutbound(alice)} {
		if !strings.Contains(out, want) {
			t.Errorf("server config lacks %s", want)
		}
	}
	var m struct {
		Route struct {
			Rules []map[string]any `json:"rules"`
		} `json:"route"`
	}
	_ = json.Unmarshal(cfg, &m)
	rejected := false
	for _, r := range m.Route.Rules {
		if u, ok := r["auth_user"].([]any); ok && len(u) == 1 && u[0] == "carol+hop" && r["action"] == "reject" {
			rejected = true
		}
	}
	if !rejected {
		t.Error("an exit that is not ready must refuse, not leave from the hub")
	}
	singBoxCheck(t, "server-hop", cfg)

	// Without Multi Hop the config has no trace of it.
	st.Hop = nil
	for _, u := range st.Users {
		u.MultiHop = false
	}
	cfg, _ = ServerConfig(s, st, time.Now())
	if strings.Contains(string(cfg), "+hop") || strings.Contains(string(cfg), "exit-") {
		t.Error("hop identities without Multi Hop")
	}
}

func TestClientConfigHop(t *testing.T) {
	s, st, alice := hopStore(t)
	u := st.FindUser(alice.ID)
	cfg, err := ClientConfig(s, st, u, ClientOptions{Mode: "tun", Platform: "android", ClashAPI: true, ClashAPISecret: "x"})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(cfg), `"tag": "hop"`) || !strings.Contains(string(cfg), HopTag("")) {
		t.Error("client config lacks the hop group")
	}
	hid := core.HopIdentity(u)
	if !strings.Contains(string(cfg), hid.UUID) || hid.UUID == u.UUID {
		t.Error("hop nodes must use the hop identity")
	}
	singBoxCheck(t, "client-hop", cfg)
	y, err := ClashConfig(s, st, u)
	if err != nil || !strings.Contains(string(y), "多跳") {
		t.Errorf("clash: %v", err)
	}
}

// Allowed to hop, no exit picked: the profile must not offer the hop lines
// (the app sends everything through them), and a profile from before, which
// still has them, leaves from the hub rather than being refused.
func TestHopWithoutExit(t *testing.T) {
	s, st, alice := hopStore(t)
	u := st.FindUser(alice.ID)
	u.HopExit = ""
	cfg, err := ClientConfig(s, st, u, ClientOptions{Mode: "tun", Platform: "ios"})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(cfg), `"tag": "hop"`) || strings.Contains(string(cfg), "多跳") {
		t.Error("hop lines without an exit")
	}
	singBoxCheck(t, "client-hop-none", cfg)
	cfg, err = ServerConfig(s, st, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	var m struct {
		Route struct {
			Rules []map[string]any `json:"rules"`
		} `json:"route"`
	}
	_ = json.Unmarshal(cfg, &m)
	got := ""
	for _, r := range m.Route.Rules {
		if us, ok := r["auth_user"].([]any); ok && us[0] == core.HopName(u) {
			got, _ = r["outbound"].(string)
		}
	}
	if got != UserOutbound(u) {
		t.Errorf("hop identity without an exit goes to %q, want %q", got, UserOutbound(u))
	}
	singBoxCheck(t, "server-hop-none", cfg)
}

// A hub that cannot reach 1.1.1.1 must not leave its users without names.
func TestDNSBackup(t *testing.T) {
	servers, rules := dnsBackup(core.DefaultRemoteDNS)
	if len(servers) != 2 || len(rules) != 6 {
		t.Fatalf("default: %d servers, %d rules", len(servers), len(rules))
	}
	for _, s := range servers {
		if s["detour"] != tagProxy {
			t.Errorf("%v is asked outside the tunnel", s["tag"])
		}
	}
	servers, _ = dnsBackup("https://9.9.9.9/dns-query")
	if len(servers) != 1 || servers[0]["tag"] != tagHubDNS {
		t.Errorf("a server the admin chose must not be raced: %v", servers)
	}
}
