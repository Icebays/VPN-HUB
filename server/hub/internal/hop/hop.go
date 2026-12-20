// Package hop talks to the VPN providers behind Multi Hop: it checks a
// NordVPN access token, lists every NordVPN city and Surfshark location,
// and picks a server for each exit users chose.
//
// NordVPN: the access token (Nord Account → NordVPN → Manual setup →
// access token) gives the account's NordLynx private key through
// api.nordvpn.com/v1/users/services/credentials; servers come from
// /v1/servers/recommendations filtered to WireGuard and a city.
// Surfshark: the admin pastes the private key of a WireGuard key pair
// made in Manual setup; api.surfshark.com lists every location with its
// server and public key.
package hop

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// API endpoints (variables so tests can point them elsewhere).
var (
	NordAPI      = "https://api.nordvpn.com"
	SurfsharkAPI = "https://api.surfshark.com"
)

// Client fetches from the providers.
type Client struct {
	HTTP     *http.Client
	Resolver *net.Resolver
}

// New returns a client with sensible timeouts.
func New() *Client {
	return &Client{HTTP: &http.Client{Timeout: 25 * time.Second}, Resolver: net.DefaultResolver}
}

func (c *Client) getJSON(ctx context.Context, u string, auth func(*http.Request), out any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "vpnhub")
	if auth != nil {
		auth(req)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusUnauthorized || resp.StatusCode == http.StatusForbidden {
		return ErrUnauthorized
	}
	if resp.StatusCode != http.StatusOK {
		b, _ := io.ReadAll(io.LimitReader(resp.Body, 300))
		return fmt.Errorf("%s: HTTP %d %s", hostOf(u), resp.StatusCode, strings.TrimSpace(string(b)))
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 32<<20)).Decode(out)
}

func hostOf(u string) string {
	if p, err := url.Parse(u); err == nil {
		return p.Host
	}
	return u
}

// ErrUnauthorized means the provider refused the token.
var ErrUnauthorized = errors.New("服務商拒絕了這個 Token，請檢查是否已過期或複製完整")

// NordKey checks an access token and returns the account's NordLynx key.
func (c *Client) NordKey(ctx context.Context, token string) (string, error) {
	var out struct {
		Key string `json:"nordlynx_private_key"`
	}
	err := c.getJSON(ctx, NordAPI+"/v1/users/services/credentials", func(r *http.Request) { r.SetBasicAuth("token", token) }, &out)
	if err != nil {
		return "", err
	}
	if !core.ValidWGKey(out.Key) {
		return "", errors.New("NordVPN 沒有給出 NordLynx 金鑰，請確認訂閱仍然有效")
	}
	return out.Key, nil
}

// NordCatalog lists every NordVPN city.
func (c *Client) NordCatalog(ctx context.Context) ([]core.HopLocation, error) {
	var countries []struct {
		Name   string `json:"name"`
		Code   string `json:"code"`
		Cities []struct {
			ID          int64   `json:"id"`
			Name        string  `json:"name"`
			Lat         float64 `json:"latitude"`
			Lon         float64 `json:"longitude"`
			ServerCount int     `json:"serverCount"`
		} `json:"cities"`
	}
	if err := c.getJSON(ctx, NordAPI+"/v1/servers/countries", nil, &countries); err != nil {
		return nil, err
	}
	var out []core.HopLocation
	for _, co := range countries {
		for _, ci := range co.Cities {
			if ci.ServerCount == 0 {
				continue
			}
			out = append(out, core.HopLocation{
				ID: core.HopNord + ":" + strconv.FormatInt(ci.ID, 10), Provider: core.HopNord,
				Country: strings.ToUpper(co.Code), CountryName: co.Name, City: ci.Name, Lat: ci.Lat, Lon: ci.Lon,
			})
		}
	}
	if len(out) == 0 {
		return nil, errors.New("NordVPN 伺服器清單是空的")
	}
	return out, nil
}

// NordPeer picks the recommended WireGuard server of a city.
func (c *Client) NordPeer(ctx context.Context, cityID string) (*core.HopPeer, error) {
	q := url.Values{}
	q.Set("filters[servers_technologies][identifier]", "wireguard_udp")
	q.Set("filters[country_city_id]", cityID)
	q.Set("limit", "5")
	var servers []struct {
		Hostname     string `json:"hostname"`
		Station      string `json:"station"`
		Load         int    `json:"load"`
		Technologies []struct {
			Identifier string `json:"identifier"`
			Metadata   []struct {
				Name  string `json:"name"`
				Value string `json:"value"`
			} `json:"metadata"`
		} `json:"technologies"`
	}
	if err := c.getJSON(ctx, NordAPI+"/v1/servers/recommendations?"+q.Encode(), nil, &servers); err != nil {
		return nil, err
	}
	for _, s := range servers {
		for _, t := range s.Technologies {
			if t.Identifier != "wireguard_udp" {
				continue
			}
			for _, m := range t.Metadata {
				if m.Name == "public_key" && core.ValidWGKey(m.Value) && net.ParseIP(s.Station) != nil {
					return &core.HopPeer{Name: s.Hostname, Host: s.Station, Port: 51820, PublicKey: m.Value, Resolved: time.Now()}, nil
				}
			}
		}
	}
	return nil, errors.New("這個城市暫時沒有 NordVPN WireGuard 伺服器")
}

// SurfsharkCatalog lists every Surfshark location with its server.
func (c *Client) SurfsharkCatalog(ctx context.Context) ([]core.HopLocation, error) {
	var list []struct {
		Country        string `json:"country"`
		CountryCode    string `json:"countryCode"`
		Location       string `json:"location"`
		ConnectionName string `json:"connectionName"`
		PubKey         string `json:"pubKey"`
		Load           int    `json:"load"`
		Coordinates    struct {
			Lat float64 `json:"latitude"`
			Lon float64 `json:"longitude"`
		} `json:"coordinates"`
	}
	if err := c.getJSON(ctx, SurfsharkAPI+"/v4/server/clusters/generic", nil, &list); err != nil {
		return nil, err
	}
	var out []core.HopLocation
	for _, s := range list {
		if s.ConnectionName == "" || !core.ValidWGKey(s.PubKey) {
			continue
		}
		out = append(out, core.HopLocation{
			ID: core.HopSurfshark + ":" + s.ConnectionName, Provider: core.HopSurfshark,
			Country: strings.ToUpper(s.CountryCode), CountryName: s.Country, City: s.Location,
			Lat: s.Coordinates.Lat, Lon: s.Coordinates.Lon, Load: s.Load,
			Host: s.ConnectionName, PublicKey: s.PubKey,
		})
	}
	if len(out) == 0 {
		return nil, errors.New("Surfshark 伺服器清單是空的")
	}
	return out, nil
}

// lookup resolves a server name to an IPv4 address (the exits run over
// IPv4; many hubs have no IPv6).
func (c *Client) lookup(ctx context.Context, host string) (string, error) {
	if ip := net.ParseIP(host); ip != nil {
		return host, nil
	}
	ips, err := c.Resolver.LookupIP(ctx, "ip4", host)
	if err != nil {
		return "", err
	}
	if len(ips) == 0 {
		return "", fmt.Errorf("%s: no address", host)
	}
	return ips[0].String(), nil
}

// Manager keeps the catalog and the exits' servers up to date.
type Manager struct {
	Store *core.Store
	C     *Client
	// Apply re-renders the sing-box config after a change.
	Apply func() error

	mu sync.Mutex // one refresh at a time
}

// peerTTL: how long a picked server is kept before asking again (the
// recommended server changes with load).
const peerTTL = 24 * time.Hour

// Refresh rebuilds the catalog when it is old (or force) and picks a
// server for every exit in use that has none or an old one.
func (m *Manager) Refresh(ctx context.Context, force bool) error {
	m.mu.Lock()
	defer m.mu.Unlock()

	var hs core.HopState
	var inUse []string
	m.Store.Read(func(_ *core.Settings, st *core.State) {
		if st.Hop != nil {
			hs = *st.Hop
		}
		inUse = core.ExitsInUse(st, time.Now())
	})
	if !hs.HopAccounts() {
		if m.Apply != nil {
			return m.Apply()
		}
		return nil
	}

	var catalog []core.HopLocation
	var errs []string
	rebuild := force || hs.CatalogAt.IsZero() || time.Since(hs.CatalogAt) > peerTTL
	if rebuild {
		if hs.Nord != nil {
			l, err := m.C.NordCatalog(ctx)
			if err != nil {
				errs = append(errs, "NordVPN: "+err.Error())
				l = keep(hs.Catalog, core.HopNord)
			}
			catalog = append(catalog, l...)
		}
		if hs.Surfshark != nil {
			l, err := m.C.SurfsharkCatalog(ctx)
			if err != nil {
				errs = append(errs, "Surfshark: "+err.Error())
				l = keep(hs.Catalog, core.HopSurfshark)
			}
			catalog = append(catalog, l...)
		}
	} else {
		catalog = append(keep(hs.Catalog, core.HopNord), keep(hs.Catalog, core.HopSurfshark)...)
	}
	if hs.Nord == nil {
		catalog = drop(catalog, core.HopNord)
	}
	if hs.Surfshark == nil {
		catalog = drop(catalog, core.HopSurfshark)
	}
	for _, c := range hs.Custom {
		catalog = append(catalog, CustomLocation(c))
	}
	sort.SliceStable(catalog, func(i, j int) bool {
		a, b := catalog[i], catalog[j]
		if a.Provider != b.Provider {
			return a.Provider < b.Provider
		}
		if a.CountryName != b.CountryName {
			return a.CountryName < b.CountryName
		}
		return a.City < b.City
	})

	peers := map[string]*core.HopPeer{}
	for _, id := range inUse {
		old := hs.Peers[id]
		if old != nil && old.Error == "" && time.Since(old.Resolved) < peerTTL && !force {
			peers[id] = old
			continue
		}
		p, err := m.pick(ctx, &hs, catalog, id)
		if err != nil {
			log.Printf("multi hop %s: %v", id, err)
			if old != nil && old.Host != "" {
				cp := *old
				cp.Error = err.Error()
				peers[id] = &cp
			} else {
				peers[id] = &core.HopPeer{Error: err.Error(), Resolved: time.Now()}
			}
			continue
		}
		peers[id] = p
	}

	err := m.Store.Update(func(_ *core.Settings, st *core.State) error {
		if st.Hop == nil {
			return nil // removed meanwhile
		}
		st.Hop.Catalog = catalog
		if rebuild {
			st.Hop.CatalogAt = time.Now()
			st.Hop.CatalogError = strings.Join(errs, "；")
		}
		st.Hop.Peers = peers
		return nil
	})
	if err != nil {
		return err
	}
	if m.Apply != nil {
		if err := m.Apply(); err != nil {
			return err
		}
	}
	if len(errs) > 0 {
		return errors.New(strings.Join(errs, "；"))
	}
	return nil
}

func (m *Manager) pick(ctx context.Context, hs *core.HopState, catalog []core.HopLocation, id string) (*core.HopPeer, error) {
	prov, key, _ := strings.Cut(id, ":")
	switch prov {
	case core.HopNord:
		if hs.Nord == nil {
			return nil, errors.New("未連接 NordVPN")
		}
		return m.C.NordPeer(ctx, key)
	case core.HopSurfshark:
		for _, l := range catalog {
			if l.ID == id {
				ip, err := m.C.lookup(ctx, l.Host)
				if err != nil {
					return nil, err
				}
				return &core.HopPeer{Name: l.Host, Host: ip, Port: 51820, PublicKey: l.PublicKey, Resolved: time.Now()}, nil
			}
		}
		return nil, errors.New("Surfshark 已沒有這個地點")
	case core.HopWireGuard:
		for _, c := range hs.Custom {
			if c.ID == key {
				host, port, _ := net.SplitHostPort(c.Conf.Endpoint)
				ip, err := m.C.lookup(ctx, host)
				if err != nil {
					return nil, err
				}
				n, _ := strconv.Atoi(port)
				return &core.HopPeer{Name: host, Host: ip, Port: n, PublicKey: c.Conf.PublicKey, Resolved: time.Now()}, nil
			}
		}
		return nil, errors.New("這個 WireGuard 檔案已被刪除")
	}
	return nil, fmt.Errorf("不明的出口 %q", id)
}

// CustomLocation is the catalog entry of an uploaded file.
func CustomLocation(c *core.CustomExit) core.HopLocation {
	return core.HopLocation{ID: core.HopWireGuard + ":" + c.ID, Provider: core.HopWireGuard, Country: strings.ToUpper(c.Country), CountryName: c.Name, City: c.City}
}

func keep(l []core.HopLocation, prov string) []core.HopLocation {
	var out []core.HopLocation
	for _, x := range l {
		if x.Provider == prov {
			out = append(out, x)
		}
	}
	return out
}

func drop(l []core.HopLocation, prov string) []core.HopLocation {
	var out []core.HopLocation
	for _, x := range l {
		if x.Provider != prov {
			out = append(out, x)
		}
	}
	return out
}

// Run refreshes every few hours and when kicked.
func (m *Manager) Run(ctx context.Context, kick <-chan struct{}) {
	t := time.NewTicker(3 * time.Hour)
	defer t.Stop()
	first := time.After(20 * time.Second)
	for {
		select {
		case <-ctx.Done():
			return
		case <-first:
		case <-t.C:
		case <-kick:
		}
		rctx, cancel := context.WithTimeout(ctx, 2*time.Minute)
		if err := m.Refresh(rctx, false); err != nil {
			log.Printf("multi hop: %v", err)
		}
		cancel()
	}
}
