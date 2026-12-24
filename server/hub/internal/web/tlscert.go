package web

import (
	"context"
	"crypto"
	"crypto/tls"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// The admin's own TLS certificate, pasted or uploaded in the panel, or
// fetched from Let's Encrypt (acmecert.go).
//
// It is served only to visitors who ask for a name it covers. Everyone
// else, above all apps and routers that imported a link with the server's
// IP and pinned the self-signed certificate, keeps getting that one: a
// certificate that is not the pinned one would cut them off from their
// subscription. A certificate that has run out is not served either.

// ownCertFile holds the uploaded chain and its key, in one file so the two
// can never be out of step.
func ownCertFile(dir string) string { return filepath.Join(dir, "panel-tls.pem") }

// certRoots replaces the system's trusted roots in tests.
var certRoots *x509.CertPool

type ownCert struct {
	tls     *tls.Certificate
	leaf    *x509.Certificate
	why     string // why devices do not trust it, "" when they do
	pin, fp string // see core.CertFingerprints
	key     string // the files' identity, to notice a renewal
}

// covers reports whether the certificate is valid for host now.
func (c *ownCert) covers(host string) bool {
	now := time.Now()
	return host != "" && c.leaf.VerifyHostname(host) == nil && now.After(c.leaf.NotBefore) && now.Before(c.leaf.NotAfter)
}

func newOwnCert(chain, key []byte) (*ownCert, error) {
	pair, err := tls.X509KeyPair(chain, key)
	if err != nil {
		return nil, err
	}
	leaf, err := x509.ParseCertificate(pair.Certificate[0])
	if err != nil {
		return nil, err
	}
	c := &ownCert{tls: &pair, leaf: leaf}
	pair.Leaf = leaf
	inter := x509.NewCertPool()
	for _, der := range pair.Certificate[1:] {
		if x, err := x509.ParseCertificate(der); err == nil {
			inter.AddCert(x)
		}
	}
	if _, err := leaf.Verify(x509.VerifyOptions{Roots: certRoots, Intermediates: inter}); err != nil {
		var unknown x509.UnknownAuthorityError
		switch {
		case leaf.CheckSignatureFrom(leaf) == nil || string(leaf.RawIssuer) == string(leaf.RawSubject):
			c.why = "這是自簽證書，瀏覽器會警告"
		case errors.As(err, &unknown) && len(pair.Certificate) == 1:
			c.why = "找不到受信任的簽發者，可能欠了中間證書：請貼上完整鏈（fullchain.pem）"
		default:
			c.why = "簽發者（" + issuerName(leaf) + "）不受一般裝置信任"
		}
	}
	c.pin, c.fp, err = core.CertFingerprints(string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: leaf.Raw})))
	return c, err
}

var ownCache struct {
	sync.Mutex
	c *ownCert
}

// loadOwnCert reads the certificate the settings point to. A renewed file
// is picked up at the next connection.
func loadOwnCert(set core.Settings) (*ownCert, error) {
	cf, kf := set.Panel.CertFile, set.Panel.KeyFile
	if cf == "" || kf == "" {
		return nil, errors.New("未有證書：請先在「TLS / SSL 證書」貼上或上載")
	}
	key := ""
	for _, f := range []string{cf, kf} {
		st, err := os.Stat(f)
		if err != nil {
			return nil, err
		}
		key += fmt.Sprintf("%s|%d|%d|", f, st.ModTime().UnixNano(), st.Size())
	}
	ownCache.Lock()
	defer ownCache.Unlock()
	if ownCache.c != nil && ownCache.c.key == key {
		return ownCache.c, nil
	}
	chain, err := os.ReadFile(cf)
	if err != nil {
		return nil, err
	}
	kb, err := os.ReadFile(kf)
	if err != nil {
		return nil, err
	}
	c, err := newOwnCert(chain, kb)
	if err != nil {
		return nil, err
	}
	c.key = key
	ownCache.c = c
	return c, nil
}

// servedOwn is the admin's certificate when a visitor asking for host gets
// it, nil when they get the self-signed one.
func servedOwn(set core.Settings, host string) *ownCert {
	if set.Panel.TLS != "file" {
		return nil
	}
	c, err := loadOwnCert(set)
	if err != nil || !c.covers(host) {
		return nil
	}
	return c
}

// linkPin is the certificate fingerprint an app needs to trust the host in
// our links; empty when an ordinary certificate check will do.
func linkPin(set core.Settings, st *core.State) (fp, pin string) {
	switch set.Panel.TLS {
	case "self-signed", "":
	case "file":
		if set.Panel.PublicURL != "" {
			return "", "" // the proxy's certificate, not ours
		}
		h, _, _ := net.SplitHostPort(hostForLog(set))
		if c := servedOwn(set, h); c != nil {
			if c.why == "" {
				return "", ""
			}
			return c.fp, c.pin
		}
	default:
		return "", ""
	}
	return st.Keys.PanelCertSHA256, st.Keys.PanelPinSHA256
}

// panelCertificate picks the certificate for one connection.
func (s *Server) panelCertificate(hello *tls.ClientHelloInfo) (*tls.Certificate, error) {
	set := s.settings()
	host := strings.TrimSuffix(hello.ServerName, ".")
	if host == "" && net.ParseIP(set.PublicHost) != nil {
		host = set.PublicHost // connected by IP: no name is sent
	}
	if c := servedOwn(set, host); c != nil {
		return c.tls, nil
	}
	var keys core.ServerKeys
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { keys = st.Keys })
	s.selfMu.Lock()
	defer s.selfMu.Unlock()
	if s.selfCert == nil || s.selfPEM != keys.PanelCertPEM {
		c, err := tls.X509KeyPair([]byte(keys.PanelCertPEM), []byte(keys.PanelKeyPEM))
		if err != nil {
			return nil, err
		}
		s.selfCert, s.selfPEM = &c, keys.PanelCertPEM
	}
	return s.selfCert, nil
}

func plainHTTP(mode string) bool { return mode == "off" || mode == "none" || mode == "" }

// needsRestart: what the running listener cannot take up by itself.
func (s *Server) needsRestart(old, next core.PanelSettings) bool {
	if p := s.started.Load(); p != nil {
		old = *p
	}
	return old.Listen != next.Listen || old.Path != next.Path ||
		plainHTTP(old.TLS) != plainHTTP(next.TLS) ||
		next.TLS == "acme" && (old.TLS != "acme" || old.Domain != next.Domain)
}

// ---- reading what the admin pasted ----

func issuerName(c *x509.Certificate) string {
	if len(c.Issuer.Organization) > 0 && c.Issuer.Organization[0] != c.Issuer.CommonName {
		return strings.TrimSpace(c.Issuer.Organization[0] + " " + c.Issuer.CommonName)
	}
	return c.Issuer.CommonName
}

// normalizePair turns pasted text into a chain (server certificate first)
// and its key. Order does not matter, nor which box holds what.
func normalizePair(certText, keyText string) (chain, key []byte, err error) {
	var certs []*x509.Certificate
	text := strings.ReplaceAll(certText+"\n"+keyText, "\ufeff", "")
	lines := strings.Split(strings.ReplaceAll(text, "\r", "\n"), "\n")
	for i := range lines {
		lines[i] = strings.TrimSpace(lines[i])
	}
	rest := []byte(strings.Join(lines, "\n"))
	for {
		var b *pem.Block
		if b, rest = pem.Decode(rest); b == nil {
			break
		}
		switch {
		case strings.Contains(b.Type, "ENCRYPTED") || strings.Contains(b.Headers["Proc-Type"], "ENCRYPTED"):
			return nil, nil, errors.New("私鑰有密碼保護，請先解除密碼再貼上（openssl pkey -in key.pem -out plain.pem）")
		case b.Type == "CERTIFICATE":
			c, err := x509.ParseCertificate(b.Bytes)
			if err != nil {
				return nil, nil, errors.New("證書內容不完整或已損壞；如果是 .pfx / .p12，請先轉成 PEM")
			}
			certs = append(certs, c)
		case strings.HasSuffix(b.Type, "PRIVATE KEY"):
			if key != nil {
				return nil, nil, errors.New("只可以有一條私鑰")
			}
			key = pem.EncodeToMemory(&pem.Block{Type: b.Type, Bytes: b.Bytes})
		case b.Type == "CERTIFICATE REQUEST" || b.Type == "NEW CERTIFICATE REQUEST":
			return nil, nil, errors.New("這是證書申請檔（CSR），不是證書；請用簽發機構發回的證書")
		}
	}
	if len(certs) == 0 {
		return nil, nil, errors.New("找不到證書：要有 -----BEGIN CERTIFICATE----- 開頭的內容")
	}
	if key == nil {
		return nil, nil, errors.New("找不到私鑰：要有 -----BEGIN PRIVATE KEY----- 開頭的內容")
	}
	var cur *x509.Certificate
	for _, c := range certs {
		one := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: c.Raw})
		if _, err := tls.X509KeyPair(one, key); err == nil {
			cur = c
			break
		}
	}
	if cur == nil {
		if _, err := parseKey(key); err != nil {
			return nil, nil, errors.New("私鑰內容不完整或格式不支援")
		}
		return nil, nil, errors.New("私鑰和證書不是一對")
	}
	used := map[string]bool{}
	for cur != nil {
		used[string(cur.Raw)] = true
		chain = append(chain, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: cur.Raw})...)
		var next *x509.Certificate
		for _, c := range certs {
			if !used[string(c.Raw)] && cur.CheckSignatureFrom(c) == nil {
				next = c
				break
			}
		}
		cur = next
	}
	return chain, key, nil
}

func parseKey(p []byte) (crypto.PrivateKey, error) {
	b, _ := pem.Decode(p)
	if b == nil {
		return nil, errors.New("no key")
	}
	if k, err := x509.ParsePKCS8PrivateKey(b.Bytes); err == nil {
		return k, nil
	}
	if k, err := x509.ParsePKCS1PrivateKey(b.Bytes); err == nil {
		return k, nil
	}
	return x509.ParseECPrivateKey(b.Bytes)
}

// pickDomain is the name the panel and new links will use.
func pickDomain(c *ownCert, asked string, set core.Settings) (string, error) {
	asked = strings.TrimSuffix(strings.ToLower(strings.TrimSpace(asked)), ".")
	if asked != "" {
		if !isDomain(asked) || strings.ContainsAny(asked, "*/: ") {
			return "", errors.New("網域只填名稱，例如 vpn.example.com")
		}
		if c.leaf.VerifyHostname(asked) != nil {
			return "", fmt.Errorf("這張證書不包括 %s，只包括 %s", asked, strings.Join(certNames(c.leaf), "、"))
		}
		return asked, nil
	}
	for _, d := range append([]string{set.Panel.Domain, set.PublicHost}, c.leaf.DNSNames...) {
		if d = strings.ToLower(d); isDomain(d) && !strings.Contains(d, "*") && c.leaf.VerifyHostname(d) == nil {
			return d, nil
		}
	}
	if len(c.leaf.DNSNames) > 0 {
		return "", fmt.Errorf("這是通配證書（%s），請填要用的網域", strings.Join(c.leaf.DNSNames, "、"))
	}
	if net.ParseIP(set.PublicHost) != nil && c.leaf.VerifyHostname(set.PublicHost) == nil {
		return "", nil // a certificate for the IP address itself
	}
	return "", errors.New("證書內沒有可用的網域")
}

func certNames(c *x509.Certificate) []string {
	out := append([]string{}, c.DNSNames...)
	for _, ip := range c.IPAddresses {
		out = append(out, ip.String())
	}
	return out
}

// ---- API ----

type certView struct {
	Names     []string  `json:"names"`
	Issuer    string    `json:"issuer"`
	NotBefore time.Time `json:"not_before"`
	NotAfter  time.Time `json:"not_after"`
	Trusted   bool      `json:"trusted"`
	Why       string    `json:"why,omitempty"`
	Chain     int       `json:"chain"`
	SHA256    string    `json:"sha256"`
}

func (c *ownCert) view() *certView {
	return &certView{Names: certNames(c.leaf), Issuer: issuerName(c.leaf), NotBefore: c.leaf.NotBefore, NotAfter: c.leaf.NotAfter,
		Trusted: c.why == "", Why: c.why, Chain: len(c.tls.Certificate), SHA256: c.fp}
}

type tlsView struct {
	Mode          string    `json:"mode"`
	Domain        string    `json:"domain,omitempty"`
	PanelURL      string    `json:"panel_url"`
	Cert          *certView `json:"cert,omitempty"`
	Error         string    `json:"error,omitempty"`
	Warning       string    `json:"warning,omitempty"`
	SelfSHA256    string    `json:"self_sha256"`
	RestartNeeded bool      `json:"restart_needed"`
	ACME          acmeView  `json:"acme"`
}

func (s *Server) tlsView() tlsView {
	set := s.settings()
	out := tlsView{Mode: set.Panel.TLS, Domain: set.Panel.Domain, PanelURL: PanelURL(set) + "/", RestartNeeded: s.needsRestart(set.Panel, set.Panel), ACME: s.acmeView(set)}
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { out.SelfSHA256 = st.Keys.PanelCertSHA256 })
	if set.Panel.TLS == "file" {
		if c, err := loadOwnCert(set); err != nil {
			out.Error = err.Error()
		} else {
			out.Cert = c.view()
		}
	}
	return out
}

func (s *Server) handleTLSGet(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, s.tlsView())
}

// domainWarning says when domain does not lead to this server (yet).
func domainWarning(ctx context.Context, domain, publicHost string) string {
	if domain == "" || strings.EqualFold(domain, publicHost) {
		return ""
	}
	ctx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()
	ips, err := net.DefaultResolver.LookupNetIP(ctx, "ip", domain)
	if err != nil || len(ips) == 0 {
		return fmt.Sprintf("查不到 %s 的 DNS 記錄。新的分享鏈接會用這個網域，請先把它指向這部伺服器。", domain)
	}
	want, err := netip.ParseAddr(publicHost)
	if err != nil {
		return ""
	}
	var got []string
	for _, ip := range ips {
		if ip.Unmap() == want.Unmap() {
			return ""
		}
		got = append(got, ip.Unmap().String())
	}
	return fmt.Sprintf("%s 現在指向 %s，不是 %s。如果沒有用 CDN，請更改 DNS 記錄。", domain, strings.Join(got, "、"), publicHost)
}

// handleTLSPut checks a pasted or uploaded certificate and, unless
// dry_run, puts it to use. The key is never sent back.
func (s *Server) handleTLSPut(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Cert   string `json:"cert"`
		Key    string `json:"key"`
		Domain string `json:"domain"`
		DryRun bool   `json:"dry_run"`
	}
	if !decode(w, r, &req) {
		return
	}
	fail := func(err error) { writeErr(w, http.StatusBadRequest, err) }
	chain, key, err := normalizePair(req.Cert, req.Key)
	if err != nil {
		fail(err)
		return
	}
	c, err := newOwnCert(chain, key)
	if err != nil {
		fail(err)
		return
	}
	if now := time.Now(); now.After(c.leaf.NotAfter) {
		fail(fmt.Errorf("證書已在 %s 過期", c.leaf.NotAfter.Format("2006-01-02")))
		return
	} else if now.Before(c.leaf.NotBefore) {
		fail(fmt.Errorf("證書要到 %s 才生效；如果日期不對，請檢查伺服器時間", c.leaf.NotBefore.Format("2006-01-02 15:04")))
		return
	}
	set := s.settings()
	domain, err := pickDomain(c, req.Domain, set)
	if err != nil {
		fail(err)
		return
	}
	if req.DryRun {
		writeJSON(w, http.StatusOK, tlsView{Mode: set.Panel.TLS, Domain: domain, Cert: c.view(), Warning: domainWarning(r.Context(), domain, set.PublicHost)})
		return
	}
	if err := s.useCert(c, append(chain, key...), domain, nil); err != nil {
		fail(err)
		return
	}
	out := s.tlsView()
	out.Warning = domainWarning(r.Context(), domain, set.PublicHost)
	writeJSON(w, http.StatusOK, out)
}

// useCert keeps the certificate (chain and key in one PEM) and serves it.
// auto: how it is renewed, nil for one the admin brought.
func (s *Server) useCert(c *ownCert, both []byte, domain string, auto *core.ACMESettings) error {
	path := ownCertFile(s.Hub.Store.Dir())
	before, readErr := os.ReadFile(path)
	if err := writeSecret(path, both); err != nil {
		return err
	}
	err := s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error {
		set.Panel.TLS, set.Panel.CertFile, set.Panel.KeyFile, set.Panel.Domain, set.Panel.ACMEAuto = "file", path, path, domain, auto
		return nil
	})
	if err != nil {
		if readErr == nil {
			_ = writeSecret(path, before)
		} else {
			_ = os.Remove(path)
		}
		return err
	}
	log.Printf("panel: certificate for %s in use, valid until %s", strings.Join(certNames(c.leaf), ", "), c.leaf.NotAfter.Format("2006-01-02"))
	return nil
}

// handleTLSDelete goes back to the self-signed certificate.
func (s *Server) handleTLSDelete(w http.ResponseWriter, r *http.Request) {
	path := ownCertFile(s.Hub.Store.Dir())
	err := s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error {
		if set.Panel.TLS != "file" {
			return errors.New("現在沒有使用自己的證書")
		}
		set.Panel.TLS, set.Panel.CertFile, set.Panel.KeyFile, set.Panel.ACMEAuto = "self-signed", "", "", nil
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	_ = os.Remove(path) // only the uploaded copy, never the admin's own files
	writeJSON(w, http.StatusOK, s.tlsView())
}

func writeSecret(path string, b []byte) error {
	tmp := path + ".tmp"
	_ = os.Remove(tmp)
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
