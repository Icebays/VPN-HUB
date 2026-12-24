package web

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
)

func acmeServer(t *testing.T) (*Server, func(method, path string, body any) (int, tlsView, string)) {
	t.Helper()
	dir := t.TempDir()
	set := core.DefaultSettings()
	set.PublicHost, set.Firewall.Backend, set.Rotation.Enabled = "203.0.113.9", "none", false
	st, _, err := core.Init(dir, set, "admin", "password1")
	if err != nil {
		t.Fatal(err)
	}
	h, err := hub.New(st)
	if err != nil {
		t.Fatal(err)
	}
	s := &Server{Hub: h}
	token := s.sessionToken("admin", time.Now().Add(time.Hour), false)
	hd := s.Handler()
	return s, func(method, path string, body any) (int, tlsView, string) {
		b, _ := json.Marshal(body)
		r := httptest.NewRequest(method, strings.TrimRight(s.settings().Panel.Path, "/")+"/api/"+path, bytes.NewReader(b))
		r.Header.Set("Content-Type", "application/json")
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		hd.ServeHTTP(w, r)
		var v tlsView
		_ = json.Unmarshal(w.Body.Bytes(), &v)
		return w.Code, v, w.Body.String()
	}
}

func TestACMERequests(t *testing.T) {
	s, call := acmeServer(t)
	for _, c := range []struct {
		body map[string]any
		want string
	}{
		{map[string]any{"method": "dns"}, "網域只填名稱"},
		{map[string]any{"domain": "*.example.com", "method": "dns"}, "網域只填名稱"},
		{map[string]any{"domain": "203.0.113.9", "method": "http"}, "網域只填名稱"},
		{map[string]any{"domain": "vpn.example.com"}, "驗證方法"},
		{map[string]any{"domain": "vpn.example.com", "method": "dns"}, "另外選一個"},
		{map[string]any{"domain": "vpn.example.com", "method": "dns", "provider": "noip", "username": "a", "password": "b"}, "另外選一個"},
		{map[string]any{"domain": "vpn.example.com", "method": "dns", "provider": "aliyun", "username": "a"}, "AccessKey Secret"},
		{map[string]any{"domain": "vpn.example.com", "method": "dns", "provider": "duckdns", "token": "a"}, "duckdns.org"},
	} {
		if code, _, body := call("POST", "tls/acme", c.body); code != 400 || !strings.Contains(body, c.want) {
			t.Errorf("%v: %d %s", c.body, code, body)
		}
	}
	// The account under DDNS is offered when it can do the check, also
	// while DDNS itself is off; the name of the panel comes first.
	_ = s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error {
		set.DDNS = core.DDNSSettings{Provider: "aliyun", Domain: "direct.example.com", Username: "a", Password: "b"}
		set.Panel.PublicURL = "https://panel.example.com:8443/"
		return nil
	})
	if _, v, _ := call("GET", "tls", nil); v.ACME.DDNSProvider != "aliyun" || v.ACME.Domain != "panel.example.com" || v.ACME.Auto || v.ACME.Busy {
		t.Errorf("%+v", v.ACME)
	}
}

// A certificate from Pebble, Let's Encrypt's own test server: with DNS
// through a stand-in for Alibaba Cloud, and with port 80. VPNHUB_PEBBLE is
// the directory with pebble and pebble-challtestsrv.
func TestACMEPebble(t *testing.T) {
	bin := os.Getenv("VPNHUB_PEBBLE")
	if bin == "" {
		t.Skip("VPNHUB_PEBBLE is not set")
	}
	dir := t.TempDir()
	port := func() string {
		ln, _ := net.Listen("tcp", "127.0.0.1:0")
		defer ln.Close()
		return ln.Addr().String()
	}
	api, mgmt, dns, manage, page := port(), port(), port(), port(), port()
	now := time.Now()
	ca, _ := issue(t, nil, "CA", true, nil, now.Add(-time.Hour), now.Add(time.Hour))
	leaf, key := issue(t, ca, "127.0.0.1", false, []string{"localhost"}, now.Add(-time.Hour), now.Add(time.Hour))
	write := func(name, text string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(text), 0o600); err != nil {
			t.Fatal(err)
		}
		return p
	}
	_, httpPort, _ := net.SplitHostPort(page)
	conf := write("pebble.json", fmt.Sprintf(`{"pebble":{"listenAddress":%q,"managementListenAddress":%q,"certificate":%q,"privateKey":%q,"httpPort":%s,"tlsPort":5001,"profiles":{"default":{"description":"x","validityPeriod":7776000}}}}`,
		api, mgmt, write("c.pem", leaf.pem), write("k.pem", key), httpPort))
	start := func(name string, args ...string) {
		cmd := exec.Command(filepath.Join(bin, name), args...)
		cmd.Env = append(os.Environ(), "PEBBLE_VA_NOSLEEP=1", "PEBBLE_WFE_NONCEREJECT=0", "PEBBLE_AUTHZREUSE=0")
		out := &bytes.Buffer{}
		cmd.Stdout, cmd.Stderr = out, out
		if err := cmd.Start(); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			_ = cmd.Process.Kill()
			_ = cmd.Wait()
			if t.Failed() {
				t.Logf("%s: %s", name, out)
			}
		})
	}
	start("pebble-challtestsrv", "-dnsserver", dns, "-management", manage, "-http01", "", "-https01", "", "-tlsalpn01", "", "-doh", "", "-defaultIPv4", "127.0.0.1", "-defaultIPv6", "")
	start("pebble", "-config", conf, "-dnsserver", dns)
	tell := func(op string, v any) {
		b, _ := json.Marshal(v)
		r, err := http.Post("http://"+manage+"/"+op, "application/json", bytes.NewReader(b))
		if err != nil {
			t.Error(err)
			return
		}
		r.Body.Close()
	}
	added, removed := 0, 0
	ali := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		switch r.Header.Get("x-acs-action") {
		case "DescribeSubDomainRecords":
			if q.Get("DomainName") != "example.test" {
				w.WriteHeader(400)
				_, _ = w.Write([]byte(`{"Code":"InvalidDomainName.NoExist","Message":"x"}`))
				return
			}
			_, _ = w.Write([]byte(`{"DomainRecords":{"Record":[]}}`))
		case "AddDomainRecord":
			added++
			tell("set-txt", map[string]string{"host": q.Get("RR") + ".example.test.", "value": q.Get("Value")})
			_, _ = w.Write([]byte(`{"RecordId":"1"}`))
		case "DeleteDomainRecord":
			removed++
			_, _ = w.Write([]byte(`{}`))
		}
	}))
	defer ali.Close()
	pool := x509.NewCertPool()
	pool.AddCert(ca.cert)
	client := &http.Client{Timeout: 10 * time.Second, Transport: &http.Transport{TLSClientConfig: &tls.Config{RootCAs: pool, ServerName: "localhost"}}}
	oldAli, oldDir, oldClient, oldAddr, oldSeen, oldRoots := ddns.AliyunAPI, acmeDirectory, acmeClient, acmeHTTPAddr, acmeSeen, certRoots
	defer func() {
		ddns.AliyunAPI, acmeDirectory, acmeClient, acmeHTTPAddr, acmeSeen, certRoots = oldAli, oldDir, oldClient, oldAddr, oldSeen, oldRoots
	}()
	ddns.AliyunAPI, acmeDirectory, acmeClient, acmeHTTPAddr = ali.URL, "https://"+api+"/dir", client, page
	acmeSeen = func(context.Context, string, string) {}
	for i := 0; ; i++ {
		r, err := client.Get("https://" + mgmt + "/roots/0")
		if err == nil {
			b, _ := io.ReadAll(r.Body)
			r.Body.Close()
			certRoots = x509.NewCertPool()
			certRoots.AppendCertsFromPEM(b)
			break
		}
		if i > 100 {
			t.Fatal(err)
		}
		time.Sleep(50 * time.Millisecond)
	}

	s, call := acmeServer(t)
	get := func(body map[string]any) tlsView {
		t.Helper()
		if code, v, raw := call("POST", "tls/acme", body); code != 200 || !v.ACME.Busy {
			t.Fatalf("%d %s", code, raw)
		}
		if code, _, raw := call("POST", "tls/acme", body); code != 400 || !strings.Contains(raw, "正在申請") {
			t.Fatalf("a second one: %d %s", code, raw)
		}
		return acmeDone(t, call)
	}
	v := get(map[string]any{"domain": "Panel.example.test", "method": "dns", "provider": "aliyun", "username": "id", "password": "top-secret"})
	if v.ACME.Error != "" || v.Mode != "file" || v.Domain != "panel.example.test" || v.Cert == nil || !v.Cert.Trusted || !v.ACME.Auto || v.ACME.Provider != "aliyun" || added != 1 || removed != 1 {
		t.Fatalf("dns: %+v %+v %d %d", v, v.Cert, added, removed)
	}
	if _, _, raw := call("GET", "tls", nil); strings.Contains(raw, "top-secret") || strings.Contains(raw, "PRIVATE") {
		t.Fatal("a secret came back: " + raw)
	}
	// Not due, then due: it renews the same way, by itself.
	first := v.Cert.SHA256
	if s.renewIfDue(time.Now().Add(24 * time.Hour)) {
		t.Fatal("renewed too early")
	}
	if !s.renewIfDue(time.Now().Add(70 * 24 * time.Hour)) {
		t.Fatal("not renewed")
	}
	if v = acmeDone(t, call); v.ACME.Error != "" || v.Cert.SHA256 == first || added != 2 {
		t.Fatalf("renewal: %+v", v)
	}
	if v = get(map[string]any{"domain": "home.example.test", "method": "http"}); v.ACME.Error != "" || v.Domain != "home.example.test" || v.ACME.Method != "http" {
		t.Fatalf("http: %+v", v)
	}
	// Port 80 taken: the certificate in use stays.
	ln, err := net.Listen("tcp", page)
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	if v = get(map[string]any{"domain": "other.example.test", "method": "http"}); !strings.Contains(v.ACME.Error, "80 端口") || v.Domain != "home.example.test" {
		t.Fatalf("port taken: %+v", v)
	}
	if s.renewIfDue(time.Now().Add(70*24*time.Hour)) != true {
		t.Fatal("long after a failure it is tried again")
	}
	if v = acmeDone(t, call); s.renewIfDue(time.Now().Add(time.Hour)) {
		t.Fatalf("tried again at once: %+v", v)
	}
	// Back to self-signed: nothing renews any more.
	if code, v, _ := call("DELETE", "tls", nil); code != 200 || v.ACME.Auto || s.renewIfDue(time.Now().Add(80*24*time.Hour)) {
		t.Fatalf("after delete: %+v", v)
	}
}

func acmeDone(t *testing.T, call func(string, string, any) (int, tlsView, string)) tlsView {
	t.Helper()
	for i := 0; i < 400; i++ {
		if _, v, _ := call("GET", "tls", nil); !v.ACME.Busy {
			return v
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatal("never done")
	return tlsView{}
}
