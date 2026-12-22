package hub

import (
	"context"
	"encoding/json"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
)

// Live is what a user is doing right now, as the panel shows it.
type Live struct {
	Online bool `json:"online"`
	// Conns is the number of open connections.
	Conns int `json:"conns"`
	// Protocols in use, e.g. ["VLESS-Reality"].
	Protocols []string `json:"protocols,omitempty"`
	// Devices: distinct source addresses.
	Devices int `json:"devices"`
	// Current speed in bytes per second (from the user's point of view).
	UpBps   int64 `json:"up_bps"`
	DownBps int64 `json:"down_bps"`
	// Totals: stored plus not yet saved.
	Upload   int64 `json:"upload"`
	Download int64 `json:"download"`
}

// Stats polls sing-box's connection list and keeps per-user figures.
type Stats struct {
	store  *core.Store
	client *http.Client

	mu      sync.Mutex
	conns   map[string][2]int64 // connection id -> bytes up/down already counted
	live    map[string]*Live    // user id
	pending map[string][2]int64 // user id -> bytes not yet saved
	lastErr string
	saved   time.Time
}

// NewStats returns a poller for the hub's store.
func NewStats(store *core.Store) *Stats {
	return &Stats{
		store:   store,
		client:  &http.Client{Timeout: 3 * time.Second},
		conns:   map[string][2]int64{},
		live:    map[string]*Live{},
		pending: map[string][2]int64{},
		saved:   time.Now(),
	}
}

type clashConn struct {
	ID       string `json:"id"`
	Upload   int64  `json:"upload"`
	Download int64  `json:"download"`
	Chains   []string
	Metadata struct {
		Type     string `json:"type"` // "vless/vless-reality-in"
		SourceIP string `json:"sourceIP"`
		Host     string `json:"host"` // sniffed domain, if any
	} `json:"metadata"`
}

type clashConns struct {
	Connections []clashConn `json:"connections"`
}

// Run polls every interval until ctx ends, and saves totals once a
// minute and on exit.
func (s *Stats) Run(ctx context.Context, interval time.Duration) {
	t := time.NewTicker(interval)
	defer t.Stop()
	last := time.Now()
	for {
		select {
		case <-ctx.Done():
			s.save()
			return
		case now := <-t.C:
			s.poll(now.Sub(last))
			last = now
			if now.Sub(s.saved) >= time.Minute {
				s.save()
			}
		}
	}
}

func (s *Stats) fetch() ([]clashConn, error) {
	var secret string
	s.store.Read(func(_ *core.Settings, st *core.State) { secret = gen.StatsSecret(st) })
	req, _ := http.NewRequest(http.MethodGet, "http://"+gen.StatsListen+"/connections", nil)
	req.Header.Set("Authorization", "Bearer "+secret)
	resp, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, &httpError{resp.Status}
	}
	var out clashConns
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return nil, err
	}
	return out.Connections, nil
}

type httpError struct{ status string }

func (e *httpError) Error() string { return "stats api: " + e.status }

func (s *Stats) poll(dt time.Duration) {
	conns, err := s.fetch()
	s.apply(conns, err, dt)
}

// apply folds one connection listing into the figures.
func (s *Stats) apply(conns []clashConn, err error, dt time.Duration) {
	// Outbound tag -> user id.
	owner := map[string]string{}
	probes := map[string]bool{"www.gstatic.com": true, "cp.cloudflare.com": true}
	s.store.Read(func(set *core.Settings, st *core.State) {
		if u, err := url.Parse(set.Client.URLTestURL); err == nil && u.Hostname() != "" {
			probes[strings.ToLower(u.Hostname())] = true
		}
		for _, u := range st.Users {
			owner[gen.UserOutbound(u)] = u.ID
			owner[gen.HopOutbound(u)] = u.ID
		}
	})
	s.mu.Lock()
	defer s.mu.Unlock()
	if err != nil {
		s.lastErr = err.Error()
		s.live = map[string]*Live{}
		s.conns = map[string][2]int64{}
		return
	}
	s.lastErr = ""
	type acc struct {
		live   Live
		protos map[string]bool
		// Protocols seen only in the apps' latency tests: the apps test
		// every line every few minutes, which said nothing about the line
		// in use (it showed VLESS-Reality whatever line was picked).
		probed  map[string]bool
		devices map[string]bool
	}
	users := map[string]*acc{}
	seen := map[string][2]int64{}
	for _, c := range conns {
		var uid string
		for _, tag := range c.Chains {
			if id, ok := owner[tag]; ok {
				uid = id
				break
			}
		}
		if uid == "" {
			continue
		}
		a := users[uid]
		if a == nil {
			a = &acc{protos: map[string]bool{}, probed: map[string]bool{}, devices: map[string]bool{}}
			users[uid] = a
		}
		prev := s.conns[c.ID]
		up, down := max(c.Upload-prev[0], 0), max(c.Download-prev[1], 0)
		seen[c.ID] = [2]int64{c.Upload, c.Download}
		p := s.pending[uid]
		s.pending[uid] = [2]int64{p[0] + up, p[1] + down}
		a.live.Conns++
		a.live.UpBps += up
		a.live.DownBps += down
		if _, tag, ok := strings.Cut(c.Metadata.Type, "/"); ok {
			if probes[strings.ToLower(c.Metadata.Host)] {
				a.probed[gen.InboundLabel(tag)] = true
			} else {
				a.protos[gen.InboundLabel(tag)] = true
			}
		}
		if c.Metadata.SourceIP != "" {
			a.devices[c.Metadata.SourceIP] = true
		}
	}
	s.conns = seen
	secs := dt.Seconds()
	if secs <= 0 {
		secs = 1
	}
	s.live = map[string]*Live{}
	for uid, a := range users {
		l := a.live
		l.Online = true
		l.UpBps = int64(float64(l.UpBps) / secs)
		l.DownBps = int64(float64(l.DownBps) / secs)
		shown := a.protos
		if len(shown) == 0 {
			shown = a.probed // only tests open now: better than nothing
		}
		for p := range shown {
			l.Protocols = append(l.Protocols, p)
		}
		sort.Strings(l.Protocols)
		l.Devices = len(a.devices)
		s.live[uid] = &l
	}
}

// save adds the counted bytes to the users' totals and marks active
// users as seen.
func (s *Stats) save() {
	s.mu.Lock()
	pending := s.pending
	s.pending = map[string][2]int64{}
	online := map[string]bool{}
	for id := range s.live {
		online[id] = true
	}
	s.saved = time.Now()
	s.mu.Unlock()
	if len(pending) == 0 && len(online) == 0 {
		return
	}
	now := time.Now().UTC().Truncate(time.Minute)
	_ = s.store.Update(func(_ *core.Settings, st *core.State) error {
		for _, u := range st.Users {
			if p, ok := pending[u.ID]; ok {
				u.Upload += p[0]
				u.Download += p[1]
			}
			if online[u.ID] {
				u.LastSeen = &now
			}
		}
		return nil
	})
}

// Snapshot returns the live figures for user u (totals included).
func (s *Stats) Snapshot(u *core.User) Live {
	s.mu.Lock()
	defer s.mu.Unlock()
	var l Live
	if v := s.live[u.ID]; v != nil {
		l = *v
	}
	p := s.pending[u.ID]
	l.Upload = u.Upload + p[0]
	l.Download = u.Download + p[1]
	return l
}

// Error is the last failure to read the statistics, if any.
func (s *Stats) Error() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.lastErr
}
