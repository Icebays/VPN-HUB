package geo

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestParse(t *testing.T) {
	c, colo := Parse("fl=1\nh=www.cloudflare.com\nip=203.0.113.10\nts=1\ncolo=HKG\nloc=HK\ntls=TLSv1.3\n")
	if c != "HK" || colo != "HKG" {
		t.Fatalf("got %q %q", c, colo)
	}
	if c, colo := Parse("loc=xx1\ncolo=H\n"); c != "" || colo != "" {
		t.Fatalf("bad values accepted: %q %q", c, colo)
	}
}

func TestResolveAndValid(t *testing.T) {
	auto := Location{Country: "JP", Colo: "NRT", Source: "auto"}
	if l := Resolve("", auto); l != auto {
		t.Fatalf("empty: %+v", l)
	}
	if l := Resolve(" hk ", auto); l.Country != "HK" || l.Colo != "" || l.Source != "manual" {
		t.Fatalf("country: %+v", l)
	}
	if l := Resolve("nrt", auto); l.Colo != "NRT" || l.Country != "JP" {
		t.Fatalf("same colo keeps country: %+v", l)
	}
	if l := Resolve("SIN", auto); l.Colo != "SIN" || l.Country != "" {
		t.Fatalf("other colo: %+v", l)
	}
	for _, ok := range []string{"", "HK", "hkg"} {
		if ValidManual(ok) != nil {
			t.Fatalf("%q rejected", ok)
		}
	}
	for _, bad := range []string{"H", "HONG", "1K", "香港"} {
		if ValidManual(bad) == nil {
			t.Fatalf("%q accepted", bad)
		}
	}
}

func TestCheckKeepsLastOnFailure(t *testing.T) {
	ok := true
	ts := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !ok {
			http.Error(w, "no", http.StatusBadGateway)
			return
		}
		_, _ = w.Write([]byte("colo=FRA\nloc=DE\n"))
	}))
	defer ts.Close()
	d := New()
	d.URL = ts.URL
	if l := d.Check(context.Background()); l.Country != "DE" || l.Colo != "FRA" || l.Error != "" {
		t.Fatalf("first: %+v", l)
	}
	ok = false
	l := d.Check(context.Background())
	if l.Error == "" || l.Country != "DE" || l.Colo != "FRA" {
		t.Fatalf("failure should keep the last location: %+v", l)
	}
}
