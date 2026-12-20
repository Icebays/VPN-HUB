package hop

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

const key = "YNXtAzepDqRv9H52osJVDQnznT5AL11eh9t6A1XGXHE="

func fake(t *testing.T) {
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/users/services/credentials", func(w http.ResponseWriter, r *http.Request) {
		if u, p, _ := r.BasicAuth(); u != "token" || p != "good-token-0123456789" {
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		w.Write([]byte(`{"nordlynx_private_key":"` + key + `"}`))
	})
	mux.HandleFunc("/v1/servers/countries", func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`[{"name":"Germany","code":"DE","cities":[{"id":2234906,"name":"Hamburg","latitude":53.55,"longitude":10,"serverCount":3},{"id":1,"name":"Empty","serverCount":0}]}]`))
	})
	mux.HandleFunc("/v1/servers/recommendations", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("filters[country_city_id]") != "2234906" {
			w.Write([]byte(`[]`))
			return
		}
		w.Write([]byte(`[{"hostname":"de1547.nordvpn.com","station":"187.40.53.124","technologies":[{"identifier":"wireguard_udp","metadata":[{"name":"public_key","value":"S27UOJOd0db8/ItIrFRn4PAHmJy0UrG0XD/L9bx5FkU="}]}]}]`))
	})
	mux.HandleFunc("/v4/server/clusters/generic", func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`[{"country":"Japan","countryCode":"JP","location":"Tokyo","connectionName":"192.0.2.9","pubKey":"S27UOJOd0db8/ItIrFRn4PAHmJy0UrG0XD/L9bx5FkU=","load":20,"coordinates":{"latitude":35.6,"longitude":139.7}}]`))
	})
	srv := httptest.NewServer(mux)
	t.Cleanup(srv.Close)
	NordAPI, SurfsharkAPI = srv.URL, srv.URL
}

func TestNordKey(t *testing.T) {
	fake(t)
	c := New()
	if k, err := c.NordKey(context.Background(), "good-token-0123456789"); err != nil || k != key {
		t.Fatalf("%q %v", k, err)
	}
	if _, err := c.NordKey(context.Background(), "bad"); err != ErrUnauthorized {
		t.Fatalf("bad token: %v", err)
	}
}

func TestRefresh(t *testing.T) {
	fake(t)
	dir := t.TempDir()
	s := core.DefaultSettings()
	s.PublicHost = "203.0.113.10"
	store, _, err := core.Init(dir, s, "admin", "pw")
	if err != nil {
		t.Fatal(err)
	}
	applied := 0
	m := &Manager{Store: store, C: New(), Apply: func() error { applied++; return nil }}
	_ = store.Update(func(s *core.Settings, st *core.State) error {
		u, _ := core.AddUser(s, st, "alice", "", nil)
		u.MultiHop, u.HopExit = true, "nordvpn:2234906"
		v, _ := core.AddUser(s, st, "bob", "", nil)
		v.MultiHop, v.HopExit = true, "surfshark:192.0.2.9"
		st.Hop = &core.HopState{Nord: &core.NordAccount{Token: "t", PrivateKey: key}, Surfshark: &core.SurfsharkAccount{PrivateKey: key}}
		return nil
	})
	if err := m.Refresh(context.Background(), false); err != nil {
		t.Fatal(err)
	}
	store.Read(func(_ *core.Settings, st *core.State) {
		if len(st.Hop.Catalog) != 2 {
			t.Errorf("catalog %+v", st.Hop.Catalog)
		}
		for _, id := range []string{"nordvpn:2234906", "surfshark:192.0.2.9"} {
			if _, ok := st.Hop.ExitConf(id); !ok {
				t.Errorf("%s not ready: %+v", id, st.Hop.Peers[id])
			}
		}
		if p := st.Hop.Peers["nordvpn:2234906"]; p == nil || p.Host != "187.40.53.124" || time.Since(p.Resolved) > time.Minute {
			t.Errorf("nord peer %+v", p)
		}
	})
	if applied != 1 {
		t.Errorf("applied %d times", applied)
	}
	// A city with no WireGuard server: the error is kept for the user.
	_ = store.Update(func(_ *core.Settings, st *core.State) error {
		st.Users[0].HopExit = "nordvpn:1"
		return nil
	})
	_ = m.Refresh(context.Background(), false)
	store.Read(func(_ *core.Settings, st *core.State) {
		if p := st.Hop.Peers["nordvpn:1"]; p == nil || p.Error == "" {
			t.Errorf("want an error, got %+v", p)
		}
	})
}
