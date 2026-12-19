// Package geo finds out roughly where the server is, so the VPN-HUB app
// can put it on its map.
//
// The server asks Cloudflare's trace endpoint, which answers with the
// country of the server's IP (`loc=HK`) and the Cloudflare data centre it
// reached (`colo=HKG`, an IATA airport code). Nothing is sent but the
// request itself. The admin can set the location by hand instead.
package geo

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"sync"
	"time"
)

// DefaultTraceURL answers with key=value lines, among them loc= and colo=.
const DefaultTraceURL = "https://www.cloudflare.com/cdn-cgi/trace"

// Location is where the server is: an ISO 3166 country code and, when
// known, the IATA code of the nearest Cloudflare data centre.
type Location struct {
	Country string `json:"country,omitempty"`
	Colo    string `json:"colo,omitempty"`
	// Source is "auto" (detected) or "manual" (set by the admin).
	Source    string    `json:"source,omitempty"`
	CheckedAt time.Time `json:"checked_at,omitzero"`
	Error     string    `json:"error,omitempty"`
}

// Known reports whether the location says anything.
func (l Location) Known() bool { return l.Country != "" || l.Colo != "" }

// Parse reads loc= and colo= from a trace answer.
func Parse(body string) (country, colo string) {
	sc := bufio.NewScanner(strings.NewReader(body))
	for sc.Scan() {
		k, v, ok := strings.Cut(strings.TrimSpace(sc.Text()), "=")
		if !ok {
			continue
		}
		switch k {
		case "loc":
			if isCode(v, 2) {
				country = strings.ToUpper(v)
			}
		case "colo":
			if isCode(v, 3) {
				colo = strings.ToUpper(v)
			}
		}
	}
	return country, colo
}

func isCode(s string, n int) bool {
	if len(s) != n {
		return false
	}
	for _, r := range s {
		if (r < 'A' || r > 'Z') && (r < 'a' || r > 'z') {
			return false
		}
	}
	return true
}

// ValidManual checks the admin's setting: empty (detect), a two-letter
// country code ("HK") or a three-letter airport code ("HKG").
func ValidManual(s string) error {
	s = strings.TrimSpace(s)
	if s == "" || isCode(s, 2) || isCode(s, 3) {
		return nil
	}
	return errors.New("伺服器位置要填兩個字母的國家代碼（例如 HK、JP）或三個字母的機場代碼（例如 HKG、NRT），或留空自動偵測")
}

// Resolve gives the admin's setting precedence over the detected location.
func Resolve(manual string, auto Location) Location {
	m := strings.ToUpper(strings.TrimSpace(manual))
	switch {
	case isCode(m, 2):
		return Location{Country: m, Source: "manual"}
	case isCode(m, 3):
		l := Location{Colo: m, Source: "manual"}
		// Keep the detected country when it is the same place.
		if auto.Colo == m {
			l.Country = auto.Country
		}
		return l
	}
	return auto
}

// Detector looks the location up at start and twice a day.
type Detector struct {
	URL    string
	Every  time.Duration
	Client *http.Client

	mu   sync.Mutex
	cur  Location
	kick chan struct{}
}

// New returns a detector for the trace URL (VPNHUB_TRACE_URL overrides
// it, for tests).
func New() *Detector {
	u := os.Getenv("VPNHUB_TRACE_URL")
	if u == "" {
		u = DefaultTraceURL
	}
	return &Detector{URL: u, Every: 12 * time.Hour, Client: &http.Client{Timeout: 15 * time.Second}, kick: make(chan struct{}, 1)}
}

// Current is the last detected location.
func (d *Detector) Current() Location {
	if d == nil {
		return Location{}
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.cur
}

// Kick asks for a new lookup now (for example after the public IP changed).
func (d *Detector) Kick() {
	if d == nil {
		return
	}
	select {
	case d.kick <- struct{}{}:
	default:
	}
}

// Check looks the location up once.
func (d *Detector) Check(ctx context.Context) Location {
	l := Location{Source: "auto", CheckedAt: time.Now()}
	country, colo, err := d.fetch(ctx)
	if err != nil {
		l.Error = err.Error()
		// Keep what was known: a failed lookup does not move the server.
		prev := d.Current()
		l.Country, l.Colo = prev.Country, prev.Colo
	} else {
		l.Country, l.Colo = country, colo
	}
	d.mu.Lock()
	d.cur = l
	d.mu.Unlock()
	return l
}

func (d *Detector) fetch(ctx context.Context) (string, string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, d.URL, nil)
	if err != nil {
		return "", "", err
	}
	resp, err := d.Client.Do(req)
	if err != nil {
		return "", "", err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 8<<10))
	if err != nil {
		return "", "", err
	}
	if resp.StatusCode != http.StatusOK {
		return "", "", fmt.Errorf("位置查詢失敗：HTTP %d", resp.StatusCode)
	}
	country, colo := Parse(string(body))
	if country == "" && colo == "" {
		return "", "", errors.New("位置查詢沒有回傳國家")
	}
	return country, colo, nil
}

// Run checks shortly after start, then every [Every]; a failed check is
// retried after ten minutes.
func (d *Detector) Run(ctx context.Context) {
	wait := 5 * time.Second
	for {
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		case <-d.kick:
		}
		if l := d.Check(ctx); l.Error != "" {
			wait = 10 * time.Minute
		} else {
			wait = d.Every
		}
	}
}
