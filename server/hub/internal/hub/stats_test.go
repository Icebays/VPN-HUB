package hub

import (
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
)

func TestStatsAccounting(t *testing.T) {
	set := core.DefaultSettings()
	set.PublicHost = "203.0.113.10"
	store, _, err := core.Init(t.TempDir(), set, "admin", "pw")
	if err != nil {
		t.Fatal(err)
	}
	var amy, bob *core.User
	if err := store.Update(func(s *core.Settings, st *core.State) error {
		var err error
		if amy, err = core.AddUser(s, st, "amy", "", nil); err != nil {
			return err
		}
		bob, err = core.AddUser(s, st, "bob", "", nil)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	conn := func(id, user, typ, ip string, up, down int64) clashConn {
		c := clashConn{ID: id, Upload: up, Download: down, Chains: []string{gen.UserOutbound(user2(amy, bob, user))}}
		c.Metadata.Type, c.Metadata.SourceIP = typ, ip
		return c
	}
	s := NewStats(store)
	s.apply([]clashConn{
		conn("1", "amy", "vless/"+gen.TagVLESS, "1.1.1.1", 1000, 4000),
		conn("2", "amy", "hysteria2/"+gen.TagHy2, "1.1.1.2", 0, 2000),
		{ID: "3", Upload: 50, Download: 50, Chains: []string{"direct"}},
	}, nil, 2*time.Second)
	// Connection 2 closed; connection 1 grew.
	s.apply([]clashConn{conn("1", "amy", "vless/"+gen.TagVLESS, "1.1.1.1", 3000, 10000)}, nil, 2*time.Second)

	var u core.User
	store.Read(func(_ *core.Settings, st *core.State) { u = *st.FindUser(amy.ID) })
	l := s.Snapshot(&u)
	if !l.Online || l.Conns != 1 || l.Devices != 1 {
		t.Fatalf("live = %+v", l)
	}
	if l.UpBps != 1000 || l.DownBps != 3000 {
		t.Fatalf("speed up %d down %d, want 1000 / 3000", l.UpBps, l.DownBps)
	}
	if l.Upload != 3000 || l.Download != 12000 {
		t.Fatalf("totals up %d down %d, want 3000 / 12000", l.Upload, l.Download)
	}
	if len(l.Protocols) != 1 || l.Protocols[0] != "VLESS-Reality" {
		t.Fatalf("protocols %v", l.Protocols)
	}
	s.save()
	store.Read(func(_ *core.Settings, st *core.State) { u = *st.FindUser(amy.ID) })
	if u.Upload != 3000 || u.Download != 12000 || u.LastSeen == nil {
		t.Fatalf("saved %+v", u)
	}
	if l := s.Snapshot(&u); l.Upload != 3000 {
		t.Fatalf("after save the total must not double: %d", l.Upload)
	}
	var b core.User
	store.Read(func(_ *core.Settings, st *core.State) { b = *st.FindUser(bob.ID) })
	if l := s.Snapshot(&b); l.Online || l.Upload != 0 {
		t.Fatalf("bob %+v", l)
	}

	// sing-box unreachable: nobody is shown online.
	s.apply(nil, &httpError{"502"}, time.Second)
	if l := s.Snapshot(&u); l.Online || s.Error() == "" {
		t.Fatalf("after error %+v", l)
	}
}

func user2(a, b *core.User, name string) *core.User {
	if name == a.Name {
		return a
	}
	return b
}

// The apps test every line every few minutes: those tests do not say
// which line is in use.
func TestStatsProtocolIgnoresLatencyTests(t *testing.T) {
	set := core.DefaultSettings()
	set.PublicHost = "203.0.113.10"
	store, _, err := core.Init(t.TempDir(), set, "admin", "pw")
	if err != nil {
		t.Fatal(err)
	}
	var amy *core.User
	if err := store.Update(func(s *core.Settings, st *core.State) error {
		var err error
		amy, err = core.AddUser(s, st, "amy", "", nil)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	conn := func(id, typ, host string) clashConn {
		c := clashConn{ID: id, Chains: []string{gen.UserOutbound(amy)}}
		c.Metadata.Type, c.Metadata.Host = typ, host
		return c
	}
	s := NewStats(store)
	s.apply([]clashConn{
		conn("1", "shadowsocks/"+gen.TagSS, "www.youtube.com"),
		conn("2", "vless/"+gen.TagVLESS, "www.gstatic.com"),
		conn("3", "hysteria2/"+gen.TagHy2, "www.gstatic.com"),
	}, nil, time.Second)
	var u core.User
	store.Read(func(_ *core.Settings, st *core.State) { u = *st.FindUser(amy.ID) })
	if l := s.Snapshot(&u); len(l.Protocols) != 1 || l.Protocols[0] != "Shadowsocks" || l.Conns != 3 {
		t.Fatalf("live = %+v", l)
	}
	// Only tests open: they are all there is to show.
	s.apply([]clashConn{conn("2", "vless/"+gen.TagVLESS, "www.gstatic.com")}, nil, time.Second)
	if l := s.Snapshot(&u); len(l.Protocols) != 1 || l.Protocols[0] != "VLESS-Reality" {
		t.Fatalf("live = %+v", l)
	}
}
