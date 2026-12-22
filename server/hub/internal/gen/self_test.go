package gen

import (
	"encoding/json"
	"testing"
	"time"
)

// Through the hub, a user's connection to the hub's own panel goes to the
// panel on this machine: clouds often do not route a machine's traffic to
// its own public address.
func TestServerConfigReachesItsOwnPanel(t *testing.T) {
	s, st, _ := newTestStore(t)
	s.Panel.Listen = ":8443"
	s.DDNS.Domain = "vpn.example.com"
	cfg, err := ServerConfig(s, st, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	singBoxCheck(t, "server-self", cfg)
	var m struct {
		Route struct {
			Rules []map[string]any `json:"rules"`
		} `json:"route"`
	}
	if err := json.Unmarshal(cfg, &m); err != nil {
		t.Fatal(err)
	}
	var self map[string]any
	at, private := -1, -1
	for i, r := range m.Route.Rules {
		if r["override_address"] != nil {
			self, at = r, i
		}
		if r["ip_is_private"] == true && private < 0 {
			private = i
		}
	}
	if self == nil {
		t.Fatalf("no rule for the hub's own panel: %v", m.Route.Rules)
	}
	if at > private {
		t.Errorf("the panel rule (%d) must come before the private-address reject (%d)", at, private)
	}
	if self["override_address"] != "127.0.0.1" || self["outbound"] != "direct" {
		t.Errorf("rule: %v", self)
	}
	if got := self["ip_cidr"].([]any); len(got) != 1 || got[0] != "203.0.113.10/32" {
		t.Errorf("ip_cidr = %v", got)
	}
	if got := self["domain"].([]any); len(got) != 1 || got[0] != "vpn.example.com" {
		t.Errorf("domain = %v", got)
	}
	if got := self["port"].([]any); len(got) != 1 || got[0] != float64(8443) {
		t.Errorf("port = %v", got)
	}
}

func TestSelfRuleNeedsAPort(t *testing.T) {
	s, _, _ := newTestStore(t)
	s.Panel.Listen = "bad"
	if r := selfRule(s); r != nil {
		t.Errorf("rule without a panel port: %v", r)
	}
	s.Panel.Listen = "198.51.100.7:9000"
	if r := selfRule(s); r["override_address"] != "198.51.100.7" {
		t.Errorf("panel on one address: %v", r)
	}
}
