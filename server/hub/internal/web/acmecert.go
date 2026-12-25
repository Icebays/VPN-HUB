package web

import (
	"context"
	"crypto"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/acme"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
)

// Certificates from Let's Encrypt, asked for in the panel or the app.
//
// The result is kept and served like a certificate the admin uploaded
// (tlscert.go), so nothing restarts and apps that pinned the self-signed
// certificate go on working. The domain is proven with a DNS record, which
// needs no open port, or with a page on port 80.

// Replaced in tests; VPNHUB_ACME_DIRECTORY picks another authority, such
// as Let's Encrypt's staging one.
var (
	acmeDirectory = envOr("VPNHUB_ACME_DIRECTORY", acme.LetsEncryptURL)
	acmeClient    = &http.Client{Timeout: 30 * time.Second}
	acmeHTTPAddr  = ":80"
	acmeSeen      = waitTXT
)

func envOr(name, def string) string {
	if v := os.Getenv(name); v != "" {
		return v
	}
	return def
}

// acmeRun is the request under way, and how the last one ended.
type acmeRun struct {
	sync.Mutex
	busy   bool
	domain string
	step   string
	err    string
	at     time.Time // when it ended
	retry  time.Time // no renewal before
}

type acmeView struct {
	// Auto: the certificate in use came from here and renews by itself.
	Auto     bool   `json:"auto"`
	Method   string `json:"method,omitempty"`
	Provider string `json:"provider,omitempty"` // "" with dns: the account under DDNS
	Domain   string `json:"domain,omitempty"`   // suggested, or being asked for
	Busy     bool   `json:"busy"`
	Step     string `json:"step,omitempty"`
	Error    string `json:"error,omitempty"`
	// DDNSProvider is set when the account under DDNS can do the DNS check.
	DDNSProvider string   `json:"ddns_provider,omitempty"`
	Providers    []string `json:"providers"`
}

func (s *Server) acmeView(set core.Settings) acmeView {
	v := acmeView{Providers: ddns.TXTProviders}
	if ddns.CanTXT(set.DDNS.Provider) && (set.DDNS.Token != "" || set.DDNS.Password != "") {
		v.DDNSProvider = set.DDNS.Provider
	}
	if a := set.Panel.ACMEAuto; a != nil && set.Panel.TLS == "file" {
		v.Auto, v.Method = true, a.Method
		if a.DNS != nil {
			v.Provider = a.DNS.Provider
		}
	}
	for _, d := range []string{set.Panel.Domain, hostOfURL(set.Panel.PublicURL), set.DDNS.Domain, set.PublicHost} {
		if d = strings.ToLower(d); isDomain(d) {
			v.Domain = d
			break
		}
	}
	s.acme.Lock()
	defer s.acme.Unlock()
	v.Busy, v.Step, v.Error = s.acme.busy, s.acme.step, s.acme.err
	if v.Busy {
		v.Domain = s.acme.domain
	}
	return v
}

func hostOfURL(u string) string {
	_, rest, _ := strings.Cut(u, "://")
	rest, _, _ = strings.Cut(rest, "/")
	if h, _, err := net.SplitHostPort(rest); err == nil {
		return h
	}
	return rest
}

// handleACME starts a request; GET /api/tls tells how it goes.
func (s *Server) handleACME(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Domain   string `json:"domain"`
		Method   string `json:"method"`   // "dns" or "http"
		Provider string `json:"provider"` // "": the account under DDNS
		Token    string `json:"token"`
		Username string `json:"username"`
		Password string `json:"password"`
		Zone     string `json:"zone"`
	}
	if !decode(w, r, &req) {
		return
	}
	set := s.settings()
	domain := strings.TrimSuffix(strings.ToLower(strings.TrimSpace(req.Domain)), ".")
	want := &core.ACMESettings{Method: req.Method}
	err := func() error {
		if !isDomain(domain) || strings.ContainsAny(domain, "*/: ") {
			return errors.New("網域只填名稱，例如 vpn.example.com")
		}
		switch req.Method {
		case "http":
			return nil
		case "dns":
		default:
			return errors.New("請選擇驗證方法")
		}
		if req.Provider != "" {
			d := core.DDNSSettings{Enabled: true, Provider: req.Provider, Domain: domain, Token: strings.TrimSpace(req.Token),
				Username: strings.TrimSpace(req.Username), Password: strings.TrimSpace(req.Password), Zone: strings.TrimSpace(req.Zone)}
			// Left empty: the secret saved last time.
			if a := set.Panel.ACMEAuto; a != nil && a.DNS != nil && a.DNS.Provider == d.Provider {
				if d.Token == "" {
					d.Token = a.DNS.Token
				}
				if d.Password == "" {
					d.Password = a.DNS.Password
				}
			}
			want.DNS = &d
		}
		d := dnsAccount(set, want, domain)
		if !ddns.CanTXT(d.Provider) {
			return errors.New("DDNS 那個服務商不能做 DNS 驗證，請另外選一個")
		}
		if err := ddns.Validate(d); err != nil {
			return errors.New(strings.TrimPrefix(err.Error(), "DDNS："))
		}
		if d.Provider == "duckdns" && !strings.HasSuffix(domain, ".duckdns.org") {
			return errors.New("DuckDNS 只可以驗證 duckdns.org 的網域")
		}
		return nil
	}()
	if err == nil {
		err = s.startACME(domain, want)
	}
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, s.tlsView())
}

// dnsAccount is who holds domain's records.
func dnsAccount(set core.Settings, a *core.ACMESettings, domain string) core.DDNSSettings {
	d := set.DDNS
	if a.DNS != nil {
		d = *a.DNS
	}
	d.Enabled, d.Domain = true, domain
	return d
}

func (s *Server) startACME(domain string, want *core.ACMESettings) error {
	s.acme.Lock()
	defer s.acme.Unlock()
	if s.acme.busy {
		return errors.New("正在申請，請等它完成")
	}
	s.acme.busy, s.acme.domain, s.acme.step, s.acme.err = true, domain, "正在連接 Let's Encrypt", ""
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Minute)
		defer cancel()
		err := s.runACME(ctx, domain, want)
		s.acme.Lock()
		defer s.acme.Unlock()
		s.acme.busy, s.acme.step, s.acme.at, s.acme.retry = false, "", time.Now(), time.Time{}
		if err != nil {
			s.acme.err = err.Error()
			// Let's Encrypt allows only a few failures an hour.
			s.acme.retry = time.Now().Add(6 * time.Hour)
			log.Printf("panel: certificate for %s: %v", domain, err)
		}
	}()
	return nil
}

func (s *Server) acmeStep(t string) {
	s.acme.Lock()
	s.acme.step = t
	s.acme.Unlock()
}

func (s *Server) runACME(ctx context.Context, domain string, want *core.ACMESettings) error {
	chain, key, err := s.obtain(ctx, domain, want)
	if err != nil {
		return acmeErr(err)
	}
	c, err := newOwnCert(chain, key)
	if err != nil {
		return err
	}
	return s.useCert(c, append(chain, key...), domain, want)
}

func (s *Server) obtain(ctx context.Context, domain string, want *core.ACMESettings) (chain, key []byte, err error) {
	account, err := loadOrMakeKey(filepath.Join(s.Hub.Store.Dir(), "acme-account.pem"))
	if err != nil {
		return nil, nil, err
	}
	c := &acme.Client{Key: account, DirectoryURL: acmeDirectory, HTTPClient: acmeClient, UserAgent: "vpnhub/" + s.Version}
	if _, err := c.Register(ctx, &acme.Account{}, acme.AcceptTOS); err != nil && !errors.Is(err, acme.ErrAccountAlreadyExists) {
		return nil, nil, err
	}
	order, err := c.AuthorizeOrder(ctx, acme.DomainIDs(domain))
	if err != nil {
		return nil, nil, err
	}
	for _, u := range order.AuthzURLs {
		if err := s.prove(ctx, c, u, domain, want); err != nil {
			return nil, nil, err
		}
	}
	s.acmeStep("驗證成功，正在簽發證書")
	if order, err = c.WaitOrder(ctx, order.URI); err != nil {
		return nil, nil, err
	}
	leaf, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, nil, err
	}
	csr, err := x509.CreateCertificateRequest(rand.Reader, &x509.CertificateRequest{DNSNames: []string{domain}}, leaf)
	if err != nil {
		return nil, nil, err
	}
	ders, _, err := c.CreateCertFromOrder(ctx, order, csr, true)
	if err != nil {
		return nil, nil, err
	}
	for _, der := range ders {
		chain = append(chain, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})...)
	}
	key, err = keyPEM(leaf)
	return chain, key, err
}

// prove shows the authority that domain is ours.
func (s *Server) prove(ctx context.Context, c *acme.Client, authz, domain string, want *core.ACMESettings) error {
	a, err := c.GetAuthorization(ctx, authz)
	if err != nil || a.Status == acme.StatusValid {
		return err
	}
	kind := map[string]string{"dns": "dns-01", "http": "http-01"}[want.Method]
	var ch *acme.Challenge
	for _, x := range a.Challenges {
		if x.Type == kind {
			ch = x
		}
	}
	if ch == nil {
		return errors.New("Let's Encrypt 不接受這個驗證方法")
	}
	if want.Method == "dns" {
		value, err := c.DNS01ChallengeRecord(ch.Token)
		if err != nil {
			return err
		}
		s.acmeStep("正在加入 DNS 驗證記錄")
		name := "_acme-challenge." + domain
		remove, err := ddns.SetTXT(ctx, dnsAccount(s.settings(), want, domain), name, value)
		if err != nil {
			return err
		}
		defer func() {
			ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
			defer cancel()
			if err := remove(ctx); err != nil {
				log.Printf("panel: the TXT record %s could not be removed: %v", name, err)
			}
		}()
		s.acmeStep("等候 DNS 記錄生效，通常要一兩分鐘")
		acmeSeen(ctx, name, value)
	} else {
		path := c.HTTP01ChallengePath(ch.Token)
		body, err := c.HTTP01ChallengeResponse(ch.Token)
		if err != nil {
			return err
		}
		ln, err := net.Listen("tcp", acmeHTTPAddr)
		if err != nil {
			return errors.New("這部伺服器的 80 端口已被其他程式使用，請改用 DNS 驗證")
		}
		srv := &http.Server{ReadHeaderTimeout: 10 * time.Second, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != path {
				http.NotFound(w, r)
				return
			}
			_, _ = w.Write([]byte(body))
		})}
		go func() { _ = srv.Serve(ln) }()
		defer srv.Close()
	}
	s.acmeStep("Let's Encrypt 正在驗證網域")
	if _, err := c.Accept(ctx, ch); err != nil {
		return err
	}
	_, err = c.WaitAuthorization(ctx, a.URI)
	return err
}

// waitTXT returns once every name server of the domain has the record, or
// after three minutes: then the authority's own look decides.
func waitTXT(ctx context.Context, name, value string) {
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()
	var servers []*net.NS
	for zone := name; strings.Contains(zone, ".") && len(servers) == 0; {
		_, zone, _ = strings.Cut(zone, ".")
		servers, _ = net.DefaultResolver.LookupNS(ctx, zone+".")
	}
	has := func(ns string) bool {
		r := &net.Resolver{PreferGo: true, Dial: func(ctx context.Context, network, _ string) (net.Conn, error) {
			return (&net.Dialer{Timeout: 5 * time.Second}).DialContext(ctx, network, net.JoinHostPort(strings.TrimSuffix(ns, "."), "53"))
		}}
		one, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		got, _ := r.LookupTXT(one, name+".")
		for _, v := range got {
			if v == value {
				return true
			}
		}
		return false
	}
	sleep := func(d time.Duration) bool {
		select {
		case <-ctx.Done():
			return false
		case <-time.After(d):
			return true
		}
	}
	if len(servers) == 0 { // cannot look for ourselves
		sleep(time.Minute)
		return
	}
	for {
		left := servers[:0]
		for _, ns := range servers {
			if !has(ns.Host) {
				left = append(left, ns)
			}
		}
		servers = left
		if !sleep(5*time.Second) || len(servers) == 0 {
			return
		}
	}
}

// acmeErr puts an authority's refusal in words.
func acmeErr(err error) error {
	var ae *acme.AuthorizationError
	if errors.As(err, &ae) && len(ae.Errors) > 0 {
		err = ae.Errors[0]
	}
	if wait, limited := acme.RateLimit(err); limited {
		if wait > 0 {
			return fmt.Errorf("Let's Encrypt：申請次數太多，請在 %d 小時後再試", int(wait.Hours())+1)
		}
		return errors.New("Let's Encrypt：申請次數太多，請遲些再試")
	}
	var e *acme.Error
	if errors.As(err, &e) {
		switch {
		case strings.HasSuffix(e.ProblemType, ":connection"):
			return errors.New("Let's Encrypt 連不到這部伺服器的 80 端口，請檢查防火牆和網域指向，或改用 DNS 驗證")
		case strings.HasSuffix(e.ProblemType, ":dns"):
			return errors.New("Let's Encrypt 查不到這個網域的 DNS 記錄，請檢查網域是否正確")
		}
		return fmt.Errorf("Let's Encrypt：%s", e.Detail)
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return errors.New("Let's Encrypt 沒有及時回應，請再試一次")
	}
	return err
}

// RenewCerts renews a certificate from here in the last third of its life.
func (s *Server) RenewCerts(ctx context.Context) {
	for wait := time.Minute; ; wait = time.Hour {
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
		s.renewIfDue(time.Now())
	}
}

func (s *Server) renewIfDue(now time.Time) bool {
	set := s.settings()
	a := set.Panel.ACMEAuto
	if a == nil || set.Panel.TLS != "file" {
		return false
	}
	c, err := loadOwnCert(set)
	if err != nil || len(c.leaf.DNSNames) == 0 {
		return false
	}
	if c.leaf.NotAfter.Sub(now) > c.leaf.NotAfter.Sub(c.leaf.NotBefore)/3 {
		return false
	}
	s.acme.Lock()
	early := now.Before(s.acme.retry)
	s.acme.Unlock()
	return !early && s.startACME(c.leaf.DNSNames[0], a) == nil
}

func keyPEM(k crypto.PrivateKey) ([]byte, error) {
	der, err := x509.MarshalPKCS8PrivateKey(k)
	if err != nil {
		return nil, err
	}
	return pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}), nil
}

func loadOrMakeKey(path string) (crypto.Signer, error) {
	if b, err := os.ReadFile(path); err == nil {
		if k, err := parseKey(b); err == nil {
			if signer, ok := k.(crypto.Signer); ok {
				return signer, nil
			}
		}
	}
	k, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return nil, err
	}
	b, err := keyPEM(k)
	if err != nil {
		return nil, err
	}
	return k, writeSecret(path, b)
}
