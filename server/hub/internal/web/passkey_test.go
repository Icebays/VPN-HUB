package web

import (
	"strings"
	"testing"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func TestRelyingParty(t *testing.T) {
	set := func(tls, domain, public, listen string) core.Settings {
		var s core.Settings
		s.Panel.TLS, s.Panel.Domain, s.Panel.PublicURL, s.Panel.Listen = tls, domain, public, listen
		return s
	}
	cases := []struct {
		name   string
		s      core.Settings
		id     string
		origin string
	}{
		{"self-signed IP", set("self-signed", "", "", ":8443"), "", ""},
		{"self-signed with a domain", set("self-signed", "vpn.example.com", "", ":8443"), "", ""},
		{"acme", set("acme", "vpn.example.com", "", ":8443"), "vpn.example.com", "https://vpn.example.com:8443"},
		{"acme on 443", set("acme", "VPN.example.com", "", ":443"), "vpn.example.com", "https://vpn.example.com"},
		{"cdn public url", set("self-signed", "", "https://sub.example.com", ":8443"), "sub.example.com", "https://sub.example.com"},
		{"public url on an IP", set("self-signed", "", "https://203.0.113.9:8443", ":8443"), "", ""},
		{"http public url", set("off", "", "http://vpn.example.com", ":80"), "", ""},
		{"localhost", set("off", "", "http://localhost:18443", ":18443"), "localhost", "http://localhost:18443"},
	}
	for _, c := range cases {
		p := relyingParty(c.s)
		if p.ID != c.id {
			t.Errorf("%s: rp id %q, want %q", c.name, p.ID, c.id)
		}
		if c.id == "" && p.Reason == "" {
			t.Errorf("%s: no reason given", c.name)
		}
		if c.origin != "" && (len(p.Origins) == 0 || p.Origins[0] != c.origin) {
			t.Errorf("%s: origins %v, want %s", c.name, p.Origins, c.origin)
		}
	}
}

func TestOpenURL(t *testing.T) {
	var s core.Settings
	s.Panel.PublicURL = "https://sub.example.com"
	u := OpenURL(s, "vpnhub://import?url=https%3A%2F%2Fx&name=a b")
	if !strings.HasPrefix(u, "https://sub.example.com/s/open#vpnhub%3A%2F%2Fimport%3F") || strings.Contains(u, "+") {
		t.Fatalf("open url %s", u)
	}
	if ShareURL(s, "tok") != "https://sub.example.com/s/tok/open" {
		t.Fatal(ShareURL(s, "tok"))
	}
}

func TestPendingOnce(t *testing.T) {
	var p pendingStore
	id := p.put("pair", "admin", true, ticketTTL)
	if p.get(id, "ticket") != nil {
		t.Fatal("wrong kind accepted")
	}
	if p.take(id, "pair", "auth") == nil || p.take(id, "pair") != nil {
		t.Fatal("code must work exactly once")
	}
}
