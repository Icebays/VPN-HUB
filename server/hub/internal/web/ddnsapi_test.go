package web

import (
	"context"
	"errors"
	"strings"
	"testing"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
)

// The address goes back to an IP when DDNS is turned off.
func TestPublicHostWithoutDDNS(t *testing.T) {
	on := core.DDNSSettings{Enabled: true, UseAsPublicHost: true, Provider: "duckdns", Domain: "a.duckdns.org", Token: "t"}
	off, notHost, other := on, on, on
	off.Enabled, notHost.UseAsPublicHost, other.Domain = false, false, "b.duckdns.org"
	prev := func(d core.DDNSSettings, h string) core.DDNSSettings { d.PreviousHost = h; return d }
	const name, now = "a.duckdns.org", "203.0.113.77"
	for _, c := range []struct {
		what         string
		oldHost      string
		old          core.DDNSSettings
		typed        string
		next         core.DDNSSettings
		noNet        bool
		host, before string
	}{
		{"on", "198.51.100.1", core.DDNSSettings{}, "198.51.100.1", on, false, name, "198.51.100.1"},
		{"saved again", name, prev(on, "198.51.100.1"), name, on, false, name, "198.51.100.1"},
		{"another name", name, prev(on, "198.51.100.1"), name, other, false, "b.duckdns.org", "198.51.100.1"},
		{"off: the IP of today", name, prev(on, "198.51.100.1"), name, off, false, now, ""},
		{"not as the address", name, prev(on, "198.51.100.1"), name, notHost, false, now, ""},
		{"turned on before this was kept", name, on, name, off, false, now, ""},
		{"off without internet", name, prev(on, "198.51.100.1"), name, off, true, "198.51.100.1", ""},
		{"off without internet, nothing kept", name, on, name, off, true, "", ""},
		{"a name of its own before", name, prev(on, "vpn.example.com"), name, off, false, "vpn.example.com", ""},
		{"off with an address typed", name, on, "vpn.example.com", off, false, "vpn.example.com", ""},
		{"off already, the name on purpose", name, off, name, off, false, name, ""},
		{"empty", name, off, " ", off, false, now, ""},
		{"never used", "198.51.100.1", core.DDNSSettings{}, "198.51.100.1", core.DDNSSettings{}, true, "198.51.100.1", ""},
	} {
		d := ddns.New(func() core.DDNSSettings { return c.old })
		d.LookupIP = func(context.Context, string) (string, error) {
			if c.noNet {
				return "", errors.New("no internet")
			}
			return now, nil
		}
		s := &Server{DDNS: d}
		next := core.Settings{PublicHost: c.typed, DDNS: c.next}
		err := s.settlePublicHost(context.Background(), core.Settings{PublicHost: c.oldHost, DDNS: c.old}, &next)
		if (err != nil) != (c.host == "") || next.PublicHost != c.host || (err == nil && next.DDNS.PreviousHost != c.before) {
			t.Errorf("%s: %q, before %q, %v", c.what, next.PublicHost, next.DDNS.PreviousHost, err)
		}
		if err != nil && !strings.Contains(err.Error(), "公網 IP") {
			t.Error(err)
		}
	}
}
