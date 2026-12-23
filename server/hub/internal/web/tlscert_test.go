package web

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/json"
	"encoding/pem"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
)

type authority struct {
	cert *x509.Certificate
	key  *ecdsa.PrivateKey
	pem  string
}

func issue(t *testing.T, by *authority, name string, ca bool, names []string, from, to time.Time) (*authority, string) {
	t.Helper()
	k, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	n, _ := rand.Int(rand.Reader, big.NewInt(1<<60))
	tpl := &x509.Certificate{SerialNumber: n, Subject: pkix.Name{CommonName: name}, NotBefore: from, NotAfter: to, DNSNames: names, IsCA: ca, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign}
	parent, pk := tpl, k
	if by != nil {
		parent, pk = by.cert, by.key
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, parent, &k.PublicKey, pk)
	if err != nil {
		t.Fatal(err)
	}
	c, _ := x509.ParseCertificate(der)
	kb, _ := x509.MarshalPKCS8PrivateKey(k)
	return &authority{c, k, string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))}, string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: kb}))
}

// The whole life of an uploaded certificate, against the running listener.
func TestOwnCertificate(t *testing.T) {
	now := time.Now()
	root, _ := issue(t, nil, "Test Root", true, nil, now.Add(-time.Hour), now.AddDate(1, 0, 0))
	mid, _ := issue(t, root, "Test Intermediate", true, nil, now.Add(-time.Hour), now.AddDate(1, 0, 0))
	leaf, key := issue(t, mid, "vpn.example.test", false, []string{"vpn.example.test"}, now.Add(-time.Hour), now.AddDate(0, 0, 80))
	wild, wildKey := issue(t, mid, "wild", false, []string{"*.example.test"}, now.Add(-time.Hour), now.AddDate(0, 0, 80))
	old, oldKey := issue(t, mid, "old", false, []string{"vpn.example.test"}, now.AddDate(0, 0, -9), now.AddDate(0, 0, -1))
	certRoots = x509.NewCertPool()
	certRoots.AddCert(root.cert)
	defer func() { certRoots = nil }()

	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	addr := ln.Addr().String()
	_ = ln.Close()
	dir := t.TempDir()
	set := core.DefaultSettings()
	set.PublicHost, set.Panel.Listen, set.Firewall.Backend, set.Rotation.Enabled = "203.0.113.9", addr, "none", false
	st, _, err := core.Init(dir, set, "admin", "password1")
	if err != nil {
		t.Fatal(err)
	}
	h, err := hub.New(st)
	if err != nil {
		t.Fatal(err)
	}
	s := &Server{Hub: h}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	go func() { _ = s.ListenAndServe(ctx) }()
	for i := 0; i < 50; i++ {
		if c, err := net.Dial("tcp", addr); err == nil {
			_ = c.Close()
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	// shown is the certificate a visitor asking for name gets.
	shown := func(name string) string {
		c, err := tls.Dial("tcp", addr, &tls.Config{ServerName: name, InsecureSkipVerify: true})
		if err != nil {
			t.Fatal(err)
		}
		defer c.Close()
		sum := sha256.Sum256(c.ConnectionState().PeerCertificates[0].Raw)
		return hex.EncodeToString(sum[:])
	}
	var self string
	st.Read(func(_ *core.Settings, x *core.State) { self = x.Keys.PanelCertSHA256 })
	link := func() url.Values {
		var out string
		st.Read(func(a *core.Settings, b *core.State) { out = AppImportLink(*a, b, BaseURL(*a)+"/s/x") })
		u, _ := url.Parse(out)
		return u.Query()
	}

	client := &http.Client{Transport: &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: true}}}
	token := s.sessionToken("admin", time.Now().Add(time.Hour), false)
	call := func(method, path string, body any) (int, map[string]any) {
		b, _ := json.Marshal(body)
		req, _ := http.NewRequest(method, "https://"+addr+strings.TrimRight(s.settings().Panel.Path, "/")+"/api/"+path, bytes.NewReader(b))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", "Bearer "+token)
		r, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer r.Body.Close()
		raw, _ := io.ReadAll(r.Body)
		if strings.Contains(string(raw), strings.Split(key, "\n")[1]) {
			t.Errorf("%s %s sent the key back", method, path)
		}
		out := map[string]any{}
		_ = json.Unmarshal(raw, &out)
		return r.StatusCode, out
	}

	if shown("vpn.example.test") != self || link().Get("fp") != self {
		t.Fatal("not self-signed at first")
	}
	for name, c := range map[string]struct {
		body map[string]any
		want string
	}{
		"nothing":        {map[string]any{}, "找不到證書"},
		"no key":         {map[string]any{"cert": leaf.pem}, "找不到私鑰"},
		"other key":      {map[string]any{"cert": leaf.pem, "key": wildKey}, "不是一對"},
		"expired":        {map[string]any{"cert": old.pem, "key": oldKey}, "過期"},
		"other domain":   {map[string]any{"cert": leaf.pem, "key": key, "domain": "x.example.test"}, "不包括"},
		"wildcard alone": {map[string]any{"cert": wild.pem, "key": wildKey}, "通配證書"},
		"locked key":     {map[string]any{"cert": leaf.pem, "key": "-----BEGIN ENCRYPTED PRIVATE KEY-----\nAAAA\n-----END ENCRYPTED PRIVATE KEY-----"}, "密碼"},
		"half a cert":    {map[string]any{"cert": "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----", "key": key}, "不完整"},
	} {
		if code, out := call("PUT", "tls", c.body); code != 400 || !strings.Contains(out["error"].(string), c.want) {
			t.Errorf("%s: %d %v", name, code, out)
		}
	}
	if code, out := call("PUT", "tls", map[string]any{"cert": leaf.pem, "key": key, "dry_run": true}); code != 200 || out["cert"].(map[string]any)["trusted"] != false || !strings.Contains(out["cert"].(map[string]any)["why"].(string), "中間證書") {
		t.Errorf("missing intermediate not noticed: %d %v", code, out)
	}
	if s.settings().Panel.TLS != "self-signed" {
		t.Fatal("a refused or trial certificate was put to use")
	}
	// A form saved with "own certificate" but none uploaded must not stick.
	form := s.settings()
	form.Panel.TLS = "file"
	if code, _ := call("PUT", "settings", form); code != 400 {
		t.Errorf("own certificate without one: %d", code)
	}

	// Chain upside down, all in one box, Windows line ends and a BOM.
	mess := "\ufeff" + strings.ReplaceAll(key+root.pem+mid.pem+"  "+leaf.pem, "\n", "\r\n")
	code, out := call("PUT", "tls", map[string]any{"cert": mess})
	if code != 200 || out["restart_needed"] != false || out["domain"] != "vpn.example.test" || out["cert"].(map[string]any)["trusted"] != true {
		t.Fatalf("upload: %d %v", code, out)
	}
	if fi, err := os.Stat(ownCertFile(dir)); err != nil || fi.Mode().Perm() != 0o600 {
		t.Errorf("key file: %v %v", fi, err)
	}
	// An ordinary check passes, intermediates included, without a restart.
	c, err := tls.Dial("tcp", addr, &tls.Config{ServerName: "vpn.example.test", RootCAs: certRoots})
	if err != nil {
		t.Fatalf("a browser would refuse it: %v", err)
	}
	_ = c.Close()
	// Apps that pinned the self-signed certificate by IP still get it.
	if shown("") != self || shown("other.test") != self {
		t.Error("apps imported by IP are cut off")
	}
	if q := link(); q.Get("fp") != "" || !strings.HasPrefix(q.Get("url"), "https://vpn.example.test:") {
		t.Errorf("new links: %v", q)
	}
	if relyingParty(s.settings()).ID != "vpn.example.test" {
		t.Error("passkeys still not possible")
	}
	if _, out := call("GET", "status", nil); out["cert_expires"] == nil {
		t.Error("status does not say when it expires")
	}
	// Saving the settings form keeps it and asks for no restart.
	if code, out := call("PUT", "settings", s.settings()); code != 200 || out["restart_needed"] != false {
		t.Errorf("settings: %d %v", code, out)
	}
	form = s.settings()
	form.Panel.Path = "/elsewhere"
	if !s.needsRestart(s.settings().Panel, form.Panel) {
		t.Error("a new path needs a restart")
	}

	// Replaced by a wildcard, then taken away.
	if code, out := call("PUT", "tls", map[string]any{"cert": wild.pem + mid.pem, "key": wildKey, "domain": "hk.example.test"}); code != 200 || out["domain"] != "hk.example.test" {
		t.Fatalf("wildcard: %d %v", code, out)
	}
	if shown("hk.example.test") == self {
		t.Error("the new certificate is not served")
	}
	if code, _ := call("DELETE", "tls", nil); code != 200 || shown("hk.example.test") != self || link().Get("fp") != self {
		t.Error("not back to self-signed")
	}
	if _, err := os.Stat(ownCertFile(dir)); !os.IsNotExist(err) {
		t.Error("the key is still on disk")
	}
}

// A certificate that runs out, or whose file is gone, must not take the
// panel down: it falls back to the self-signed one, and so do new links.
func TestOwnCertificateGone(t *testing.T) {
	now := time.Now()
	a, key := issue(t, nil, "vpn.example.test", false, []string{"vpn.example.test"}, now.Add(-2*time.Hour), now.Add(-time.Hour))
	path := ownCertFile(t.TempDir())
	if err := writeSecret(path, []byte(a.pem+key)); err != nil {
		t.Fatal(err)
	}
	var set core.Settings
	set.Panel.TLS, set.Panel.Domain, set.Panel.Listen, set.Panel.CertFile, set.Panel.KeyFile = "file", "vpn.example.test", ":8443", path, path
	st := &core.State{}
	st.Keys.PanelCertSHA256 = "self"
	if fp, _ := linkPin(set, st); fp != "self" || servedOwn(set, "vpn.example.test") != nil {
		t.Error("an expired certificate is still used")
	}
	_ = os.Remove(path)
	if fp, _ := linkPin(set, st); fp != "self" {
		t.Error("a missing file is still used")
	}
}
