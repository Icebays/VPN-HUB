// Package ddns keeps a DNS name pointing at this server's public IP
// address (dynamic DNS), so that clients connecting by name follow the
// server to a new IP without changing anything.
package ddns

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// Providers in the order the panel lists them.
var Providers = []string{"cloudflare", "duckdns", "dynv6", "noip", "dynu", "dnspod", "aliyun", "dyndns2", "custom"}

// Status is what the panel shows.
type Status struct {
	Enabled   bool      `json:"enabled"`
	Provider  string    `json:"provider,omitempty"`
	Domain    string    `json:"domain,omitempty"`
	IPv4      string    `json:"ipv4,omitempty"`
	IPv6      string    `json:"ipv6,omitempty"`
	CheckedAt time.Time `json:"checked_at,omitempty"`
	UpdatedAt time.Time `json:"updated_at,omitempty"`
	// State: idle or updating.
	State string `json:"state"`
	// Message describes the last successful check ("已更新", "沒有變化").
	Message string `json:"message,omitempty"`
	Error   string `json:"error,omitempty"`
}

// refresh re-sends an unchanged address once a day, which some free
// services need to keep the name alive.
const refresh = 24 * time.Hour

// Updater checks the public IP and updates the DNS record when it changes.
type Updater struct {
	Settings func() core.DDNSSettings
	Client   *http.Client
	// LookupIP finds the public address of a family ("tcp4" or "tcp6");
	// tests replace it.
	LookupIP func(ctx context.Context, network string) (string, error)

	mu   sync.Mutex
	run  sync.Mutex // one update at a time
	st   Status
	sent map[string]sent // "A" / "AAAA" -> last address the provider accepted
	conf string          // fingerprint of the settings that sent was made with
	next time.Time
	wake chan struct{}
}

type sent struct {
	ip string
	at time.Time
}

// New returns an updater reading its settings from settings.
func New(settings func() core.DDNSSettings) *Updater {
	return &Updater{
		Settings: settings,
		Client:   &http.Client{Timeout: 30 * time.Second},
		LookupIP: LookupIP,
		st:       Status{State: "idle"},
		sent:     map[string]sent{},
		wake:     make(chan struct{}, 1),
	}
}

// Status returns a snapshot.
func (u *Updater) Status() Status {
	set := u.Settings()
	u.mu.Lock()
	defer u.mu.Unlock()
	st := u.st
	st.Enabled, st.Provider, st.Domain = set.Enabled, set.Provider, set.Domain
	return st
}

// Kick makes Run check right away (after a settings change).
func (u *Updater) Kick() {
	u.mu.Lock()
	u.next = time.Time{}
	u.mu.Unlock()
	select {
	case u.wake <- struct{}{}:
	default:
	}
}

// Run checks every Interval (default 5 minutes) until ctx ends.
func (u *Updater) Run(ctx context.Context) {
	t := time.NewTicker(20 * time.Second)
	defer t.Stop()
	for {
		u.mu.Lock()
		due := !time.Now().Before(u.next)
		u.mu.Unlock()
		if due {
			set := u.Settings()
			every := set.Interval.D()
			if every < time.Minute {
				every = 5 * time.Minute
			}
			u.mu.Lock()
			u.next = time.Now().Add(every)
			u.mu.Unlock()
			if set.Enabled {
				if _, err := u.Update(ctx, false); err != nil {
					log.Printf("ddns: %v", err)
				}
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-t.C:
		case <-u.wake:
		}
	}
}

// Update looks up the public address and sends it to the provider if it
// changed (or always, with force).
func (u *Updater) Update(ctx context.Context, force bool) (Status, error) {
	u.run.Lock()
	defer u.run.Unlock()
	set := u.Settings()
	if !set.Enabled {
		return u.Status(), errors.New("DDNS 未啟用")
	}
	if err := Validate(set); err != nil {
		u.finish("", "", "", err)
		return u.Status(), err
	}
	u.mu.Lock()
	u.st.State = "updating"
	if fp := fingerprint(set); fp != u.conf {
		u.conf, u.sent = fp, map[string]sent{}
	}
	u.mu.Unlock()

	fams := []struct{ rec, network string }{{"A", "tcp4"}}
	if set.IPv6 {
		fams = append(fams, struct{ rec, network string }{"AAAA", "tcp6"})
	}
	var ip4, ip6, msg string
	var errs []string
	changed := false
	for _, f := range fams {
		ip, err := u.LookupIP(ctx, f.network)
		if err != nil {
			if f.rec == "A" && !set.IPv6 {
				errs = append(errs, "找不到公網 IPv4："+err.Error())
			} else if f.rec == "AAAA" {
				errs = append(errs, "找不到公網 IPv6："+err.Error())
			}
			continue
		}
		if f.rec == "A" {
			ip4 = ip
		} else {
			ip6 = ip
		}
		u.mu.Lock()
		last := u.sent[f.rec]
		u.mu.Unlock()
		if !force && last.ip == ip && time.Since(last.at) < refresh {
			continue
		}
		if err := send(ctx, u.Client, set, f.rec, ip); err != nil {
			errs = append(errs, f.rec+"："+err.Error())
			continue
		}
		u.mu.Lock()
		u.sent[f.rec] = sent{ip, time.Now()}
		u.mu.Unlock()
		changed = true
		log.Printf("ddns: %s %s -> %s (%s)", set.Domain, f.rec, ip, set.Provider)
	}
	if ip4 == "" && ip6 == "" && len(errs) == 0 {
		errs = append(errs, "找不到公網 IP")
	}
	if changed {
		msg = "已更新"
	} else if len(errs) == 0 {
		msg = "IP 沒有變化"
	}
	var err error
	if len(errs) > 0 {
		err = errors.New(strings.Join(errs, "；"))
	}
	u.finish(ip4, ip6, msg, err)
	if changed {
		u.mu.Lock()
		u.st.UpdatedAt = time.Now()
		u.mu.Unlock()
	}
	return u.Status(), err
}

func (u *Updater) finish(ip4, ip6, msg string, err error) {
	u.mu.Lock()
	defer u.mu.Unlock()
	u.st.State, u.st.CheckedAt, u.st.Message, u.st.Error = "idle", time.Now(), msg, ""
	if ip4 != "" || ip6 != "" {
		u.st.IPv4, u.st.IPv6 = ip4, ip6
	}
	if err != nil {
		u.st.Error = err.Error()
	}
}

func fingerprint(set core.DDNSSettings) string {
	set.Interval, set.UseAsPublicHost, set.PreviousHost = 0, false, ""
	b, _ := json.Marshal(set)
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:8])
}

// Validate reports what is missing for the chosen provider.
func Validate(set core.DDNSSettings) error {
	if !set.Enabled {
		return nil
	}
	need := func(v, what string) error {
		if strings.TrimSpace(v) == "" {
			return fmt.Errorf("DDNS：請填寫%s", what)
		}
		return nil
	}
	switch set.Provider {
	case "custom":
		if err := need(set.URL, "更新網址"); err != nil {
			return err
		}
		if !strings.HasPrefix(set.URL, "https://") && !strings.HasPrefix(set.URL, "http://") {
			return errors.New("DDNS：更新網址要以 https:// 開頭")
		}
		return nil
	case "cloudflare", "duckdns", "dynv6", "dnspod":
		if err := need(set.Token, " API Token"); err != nil {
			return err
		}
		if set.Provider == "dnspod" && !strings.Contains(set.Token, ",") {
			return errors.New("DDNS：DNSPod 的 Token 格式是「ID,Token」")
		}
	case "aliyun":
		if err := need(set.Username, " AccessKey ID"); err != nil {
			return err
		}
		if err := need(set.Password, " AccessKey Secret"); err != nil {
			return err
		}
	case "noip", "dynu", "dyndns2":
		if err := need(set.Username, "用戶名"); err != nil {
			return err
		}
		if err := need(set.Password, "密碼"); err != nil {
			return err
		}
		if set.Provider == "dyndns2" {
			if err := need(set.Server, "更新伺服器"); err != nil {
				return err
			}
		}
	default:
		return fmt.Errorf("DDNS：不支援的服務 %q", set.Provider)
	}
	if err := need(set.Domain, "域名"); err != nil {
		return err
	}
	if strings.ContainsAny(set.Domain, "/: ") || !strings.Contains(set.Domain, ".") && set.Provider != "duckdns" {
		return fmt.Errorf("DDNS：域名 %q 格式不對，例如 vpn.example.com", set.Domain)
	}
	return nil
}

// ---- public IP ----

// Lookup services, overridable for tests (and with VPNHUB_DDNS_LOOKUP4 /
// VPNHUB_DDNS_LOOKUP6, space-separated URLs).
var (
	LookupV4 = lookupList("VPNHUB_DDNS_LOOKUP4", "https://api.ipify.org", "https://ipv4.icanhazip.com", "https://ifconfig.me/ip")
	LookupV6 = lookupList("VPNHUB_DDNS_LOOKUP6", "https://api6.ipify.org", "https://ipv6.icanhazip.com")
)

func lookupList(env string, def ...string) []string {
	if v := strings.Fields(os.Getenv(env)); len(v) > 0 {
		return v
	}
	return def
}

// LookupIP asks public services for this machine's address over network
// ("tcp4" or "tcp6"), directly (never through a proxy, which would
// report its own address).
func LookupIP(ctx context.Context, network string) (string, error) {
	urls := LookupV4
	if network == "tcp6" {
		urls = LookupV6
	}
	d := &net.Dialer{Timeout: 10 * time.Second}
	c := &http.Client{Timeout: 15 * time.Second, Transport: &http.Transport{
		Proxy:       nil,
		DialContext: func(ctx context.Context, _, addr string) (net.Conn, error) { return d.DialContext(ctx, network, addr) },
	}}
	var last error
	for _, url := range urls {
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
		req.Header.Set("User-Agent", "vpnhub-ddns")
		resp, err := c.Do(req)
		if err != nil {
			last = err
			continue
		}
		b, _ := io.ReadAll(io.LimitReader(resp.Body, 256))
		resp.Body.Close()
		ip := net.ParseIP(strings.TrimSpace(string(b)))
		if resp.StatusCode != http.StatusOK || ip == nil || (ip.To4() != nil) != (network == "tcp4") {
			last = fmt.Errorf("%s: unexpected answer", url)
			continue
		}
		return ip.String(), nil
	}
	return "", last
}
