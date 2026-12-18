package ddns

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func TestValidate(t *testing.T) {
	ok := []core.DDNSSettings{
		{},
		{Enabled: true, Provider: "cloudflare", Domain: "vpn.example.com", Token: "t"},
		{Enabled: true, Provider: "duckdns", Domain: "myhub", Token: "t"},
		{Enabled: true, Provider: "noip", Domain: "a.ddns.net", Username: "u", Password: "p"},
		{Enabled: true, Provider: "dnspod", Domain: "vpn.example.cn", Token: "1,abc"},
		{Enabled: true, Provider: "custom", URL: "https://x.example/u?ip={ip}"},
	}
	for _, s := range ok {
		if err := Validate(s); err != nil {
			t.Errorf("%+v: %v", s, err)
		}
	}
	bad := []core.DDNSSettings{
		{Enabled: true, Provider: "cloudflare", Domain: "vpn.example.com"},
		{Enabled: true, Provider: "cloudflare", Token: "t"},
		{Enabled: true, Provider: "dnspod", Domain: "vpn.example.cn", Token: "abc"},
		{Enabled: true, Provider: "dyndns2", Domain: "a.example.com", Username: "u", Password: "p"},
		{Enabled: true, Provider: "custom", URL: "ftp://x"},
		{Enabled: true, Provider: "nope", Domain: "a.b"},
		{Enabled: true, Provider: "dynv6", Domain: "http://a.b", Token: "t"},
	}
	for _, s := range bad {
		if Validate(s) == nil {
			t.Errorf("%+v accepted", s)
		}
	}
}

// fakeCF is a minimal Cloudflare API with one zone.
type fakeCF struct {
	mu      sync.Mutex
	records map[string]string // "A vpn.example.com" -> ip
	calls   []string
}

func (f *fakeCF) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, r.Method+" "+r.URL.Path)
	if r.Header.Get("Authorization") != "Bearer tok" {
		_ = json.NewEncoder(w).Encode(map[string]any{"success": false, "errors": []map[string]any{{"code": 10000, "message": "Authentication error"}}})
		return
	}
	ok := func(res any) { _ = json.NewEncoder(w).Encode(map[string]any{"success": true, "result": res}) }
	switch {
	case r.URL.Path == "/zones":
		if r.URL.Query().Get("name") == "example.com" {
			ok([]map[string]string{{"id": "z1"}})
		} else {
			ok([]any{})
		}
	case r.URL.Path == "/zones/z1/dns_records" && r.Method == http.MethodGet:
		key := r.URL.Query().Get("type") + " " + r.URL.Query().Get("name")
		if ip, found := f.records[key]; found {
			ok([]map[string]string{{"id": key, "content": ip}})
		} else {
			ok([]any{})
		}
	case r.URL.Path == "/zones/z1/dns_records" && r.Method == http.MethodPost:
		var b map[string]any
		_ = json.NewDecoder(r.Body).Decode(&b)
		f.records[b["type"].(string)+" "+b["name"].(string)] = b["content"].(string)
		ok(map[string]string{"id": "new"})
	case strings.HasPrefix(r.URL.Path, "/zones/z1/dns_records/") && r.Method == http.MethodPatch:
		var b map[string]any
		_ = json.NewDecoder(r.Body).Decode(&b)
		id, _ := url.PathUnescape(strings.TrimPrefix(r.URL.Path, "/zones/z1/dns_records/"))
		f.records[id] = b["content"].(string)
		ok(map[string]string{"id": id})
	default:
		http.NotFound(w, r)
	}
}

func TestCloudflareAndChangeDetection(t *testing.T) {
	cf := &fakeCF{records: map[string]string{}}
	srv := httptest.NewServer(cf)
	defer srv.Close()
	CloudflareAPI = srv.URL
	set := core.DDNSSettings{Enabled: true, Provider: "cloudflare", Domain: "vpn.hk.example.com", Token: "tok", IPv6: true}
	ip4, ip6 := "203.0.113.7", "2001:db8::7"
	u := New(func() core.DDNSSettings { return set })
	u.LookupIP = func(_ context.Context, n string) (string, error) {
		if n == "tcp4" {
			return ip4, nil
		}
		return ip6, nil
	}
	st, err := u.Update(context.Background(), false)
	if err != nil || st.Message != "已更新" || st.IPv4 != ip4 || st.IPv6 != ip6 {
		t.Fatalf("first update: %+v %v", st, err)
	}
	if cf.records["A vpn.hk.example.com"] != ip4 || cf.records["AAAA vpn.hk.example.com"] != ip6 {
		t.Fatalf("records %v", cf.records)
	}
	n := len(cf.calls)
	if st, err = u.Update(context.Background(), false); err != nil || st.Message != "IP 沒有變化" || len(cf.calls) != n {
		t.Fatalf("unchanged ip should not call the API: %+v %v (%d calls)", st, err, len(cf.calls)-n)
	}
	ip4 = "203.0.113.8"
	if _, err = u.Update(context.Background(), false); err != nil || cf.records["A vpn.hk.example.com"] != ip4 {
		t.Fatalf("new ip: %v %v", err, cf.records)
	}
	set.Token = "wrong"
	if st, err = u.Update(context.Background(), false); err == nil || !strings.Contains(st.Error, "Authentication error") {
		t.Fatalf("bad token: %+v %v", st, err)
	}
}

func TestSimpleProviders(t *testing.T) {
	var got []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		user, pass, _ := r.BasicAuth()
		got = append(got, r.URL.Path+"?"+r.URL.RawQuery+" "+user+":"+pass)
		switch r.URL.Path {
		case "/duck":
			_, _ = io.WriteString(w, "OK")
		case "/nic/update":
			if user != "u" {
				_, _ = io.WriteString(w, "badauth")
				return
			}
			_, _ = io.WriteString(w, "good 203.0.113.9")
		default:
			_, _ = io.WriteString(w, "fine")
		}
	}))
	defer srv.Close()
	DuckDNSURL, Dynv6URL = srv.URL+"/duck", srv.URL+"/dynv6"
	ctx, c := context.Background(), srv.Client()
	cases := []struct {
		set  core.DDNSSettings
		want string
	}{
		{core.DDNSSettings{Provider: "duckdns", Domain: "myhub.duckdns.org", Token: "t"}, "/duck?domains=myhub&ip=203.0.113.9&token=t"},
		{core.DDNSSettings{Provider: "dynv6", Domain: "a.dynv6.net", Token: "t"}, "/dynv6?hostname=a.dynv6.net&ipv4=203.0.113.9&token=t"},
		{core.DDNSSettings{Provider: "dyndns2", Server: srv.URL, Domain: "a.example.com", Username: "u", Password: "p"}, "/nic/update?hostname=a.example.com&myip=203.0.113.9 u:p"},
		{core.DDNSSettings{Provider: "custom", URL: srv.URL + "/hook?h={domain}&ip={ip}&t={type}", Domain: "x.example.com"}, "/hook?h=x.example.com&ip=203.0.113.9&t=A"},
	}
	for _, tc := range cases {
		got = nil
		if err := send(ctx, c, tc.set, "A", "203.0.113.9"); err != nil {
			t.Errorf("%s: %v", tc.set.Provider, err)
		}
		if len(got) != 1 || !strings.HasPrefix(got[0], tc.want) {
			t.Errorf("%s: requests %q, want %q", tc.set.Provider, got, tc.want)
		}
	}
	bad := core.DDNSSettings{Provider: "dyndns2", Server: srv.URL, Domain: "a.example.com", Username: "x", Password: "p"}
	if err := send(ctx, c, bad, "A", "203.0.113.9"); err == nil || !strings.Contains(err.Error(), "密碼") {
		t.Errorf("badauth: %v", err)
	}
}

func TestDNSPod(t *testing.T) {
	records := map[string]string{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = r.ParseForm()
		if r.Form.Get("login_token") != "1,abc" || r.Form.Get("domain") != "example.cn" {
			_ = json.NewEncoder(w).Encode(map[string]any{"status": map[string]string{"code": "-1", "message": "登录失败"}})
			return
		}
		key := r.Form.Get("record_type") + " " + r.Form.Get("sub_domain")
		switch r.URL.Path {
		case "/Record.List":
			if v, ok := records[key]; ok {
				_ = json.NewEncoder(w).Encode(map[string]any{"status": map[string]string{"code": "1"}, "records": []map[string]string{{"id": "9", "value": v}}})
			} else {
				_ = json.NewEncoder(w).Encode(map[string]any{"status": map[string]string{"code": "10", "message": "记录列表为空"}})
			}
		case "/Record.Create", "/Record.Modify":
			records[key] = r.Form.Get("value")
			_ = json.NewEncoder(w).Encode(map[string]any{"status": map[string]string{"code": "1"}})
		}
	}))
	defer srv.Close()
	DNSPodAPI = srv.URL
	set := core.DDNSSettings{Provider: "dnspod", Domain: "vpn.example.cn", Token: "1,abc"}
	for _, ip := range []string{"203.0.113.1", "203.0.113.2"} {
		if err := send(context.Background(), srv.Client(), set, "A", ip); err != nil {
			t.Fatal(err)
		}
		if records["A vpn"] != ip {
			t.Fatalf("records %v", records)
		}
	}
	set.Token = "1,bad"
	if err := send(context.Background(), srv.Client(), set, "A", "203.0.113.3"); err == nil || !strings.Contains(err.Error(), "登录失败") {
		t.Fatalf("bad token: %v", err)
	}
}
