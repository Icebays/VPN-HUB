package core

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"net"
	"strconv"
	"strings"
	"time"
)

// Multi Hop: a user's traffic can go on from the hub through a WireGuard
// exit in another country: a server of the admin's NordVPN or Surfshark
// account, or any WireGuard file the admin uploads.

// Hop providers.
const (
	HopNord      = "nordvpn"
	HopSurfshark = "surfshark"
	HopWireGuard = "wireguard"
)

// HopState holds the admin's provider accounts and the exits users can pick.
type HopState struct {
	Nord      *NordAccount      `json:"nord,omitempty"`
	Surfshark *SurfsharkAccount `json:"surfshark,omitempty"`
	Custom    []*CustomExit     `json:"custom,omitempty"`

	// Catalog lists every exit of the accounts above, refreshed daily.
	Catalog      []HopLocation `json:"catalog,omitempty"`
	CatalogAt    time.Time     `json:"catalog_at,omitzero"`
	CatalogError string        `json:"catalog_error,omitempty"`

	// Peers are the servers picked for exits in use, by location ID.
	Peers map[string]*HopPeer `json:"peers,omitempty"`
}

// NordAccount is a NordVPN access token and the NordLynx key it gave.
type NordAccount struct {
	Token      string    `json:"token"`
	PrivateKey string    `json:"private_key"`
	Added      time.Time `json:"added"`
}

// SurfsharkAccount is the WireGuard key made in Surfshark's manual setup.
type SurfsharkAccount struct {
	PrivateKey string    `json:"private_key"`
	Address    string    `json:"address,omitempty"`
	Added      time.Time `json:"added"`
}

// CustomExit is an uploaded WireGuard file.
type CustomExit struct {
	ID      string    `json:"id"`
	Name    string    `json:"name"`
	Country string    `json:"country,omitempty"`
	City    string    `json:"city,omitempty"`
	Conf    WGConf    `json:"conf"`
	Added   time.Time `json:"added"`
}

// WGConf is the part of a WireGuard file the hub needs.
type WGConf struct {
	PrivateKey   string   `json:"private_key"`
	Address      []string `json:"address"`
	DNS          []string `json:"dns,omitempty"`
	MTU          int      `json:"mtu,omitempty"`
	PublicKey    string   `json:"public_key"`
	PresharedKey string   `json:"preshared_key,omitempty"`
	Endpoint     string   `json:"endpoint"` // host:port
	Keepalive    int      `json:"keepalive,omitempty"`
}

// HopLocation is one exit a user can pick.
type HopLocation struct {
	// ID is "nordvpn:<city id>", "surfshark:<server host>" or "wireguard:<id>".
	ID          string  `json:"id"`
	Provider    string  `json:"provider"`
	Country     string  `json:"country,omitempty"` // ISO 3166 code
	CountryName string  `json:"country_name,omitempty"`
	City        string  `json:"city,omitempty"`
	Lat         float64 `json:"lat,omitempty"`
	Lon         float64 `json:"lon,omitempty"`
	Load        int     `json:"load,omitempty"`
	// Surfshark lists each location's server with its key.
	Host      string `json:"host,omitempty"`
	PublicKey string `json:"public_key,omitempty"`
}

// HopPeer is the server an exit in use connects to.
type HopPeer struct {
	Name      string    `json:"name,omitempty"` // e.g. jp1179.nordvpn.com
	Host      string    `json:"host"`           // IP address
	Port      int       `json:"port"`
	PublicKey string    `json:"public_key"`
	Resolved  time.Time `json:"resolved"`
	Error     string    `json:"error,omitempty"`
}

// HopAccounts reports whether any exit source is set up.
func (h *HopState) HopAccounts() bool {
	return h != nil && (h.Nord != nil || h.Surfshark != nil || len(h.Custom) > 0)
}

// Location finds a catalog entry.
func (h *HopState) Location(id string) (HopLocation, bool) {
	if h == nil {
		return HopLocation{}, false
	}
	for _, l := range h.Catalog {
		if l.ID == id {
			return l, true
		}
	}
	return HopLocation{}, false
}

// ProviderOf returns the provider part of a location ID.
func ProviderOf(id string) string {
	p, _, _ := strings.Cut(id, ":")
	return p
}

// Provider DNS servers, reached through the exit.
var (
	NordDNS      = []string{"103.86.96.100", "103.86.99.100"}
	SurfsharkDNS = []string{"162.252.172.57", "149.154.159.92"}
)

// ExitConf is the WireGuard setup of exit id, when its account is set up
// and its server is known.
func (h *HopState) ExitConf(id string) (WGConf, bool) {
	if h == nil {
		return WGConf{}, false
	}
	switch ProviderOf(id) {
	case HopNord:
		p := h.Peers[id]
		if h.Nord == nil || p == nil || p.Host == "" {
			return WGConf{}, false
		}
		return WGConf{
			PrivateKey: h.Nord.PrivateKey, Address: []string{"10.5.0.2/32"}, DNS: NordDNS, MTU: 1420,
			PublicKey: p.PublicKey, Endpoint: net.JoinHostPort(p.Host, strconv.Itoa(orInt(p.Port, 51820))), Keepalive: 25,
		}, true
	case HopSurfshark:
		l, ok := h.Location(id)
		if h.Surfshark == nil || !ok {
			return WGConf{}, false
		}
		host := l.Host
		if p := h.Peers[id]; p != nil && p.Host != "" {
			host = p.Host
		}
		addr := h.Surfshark.Address
		if addr == "" {
			addr = "10.14.0.2/16"
		}
		return WGConf{
			PrivateKey: h.Surfshark.PrivateKey, Address: []string{addr}, DNS: SurfsharkDNS, MTU: 1420,
			PublicKey: l.PublicKey, Endpoint: net.JoinHostPort(host, "51820"), Keepalive: 25,
		}, true
	case HopWireGuard:
		for _, c := range h.Custom {
			if HopWireGuard+":"+c.ID == id {
				conf := c.Conf
				if p := h.Peers[id]; p != nil && p.Host != "" {
					_, port, err := net.SplitHostPort(conf.Endpoint)
					if err == nil {
						conf.Endpoint = net.JoinHostPort(p.Host, port)
					}
				}
				return conf, true
			}
		}
	}
	return WGConf{}, false
}

func orInt(v, d int) int {
	if v == 0 {
		return d
	}
	return v
}

// ExitsInUse lists the exits that active Multi Hop users picked.
func ExitsInUse(st *State, now time.Time) []string {
	seen := map[string]bool{}
	var out []string
	for _, u := range ActiveUsers(st, now) {
		if u.MultiHop && u.HopExit != "" && !seen[u.HopExit] {
			seen[u.HopExit] = true
			out = append(out, u.HopExit)
		}
	}
	return out
}

// HopName is the user name of u's Multi Hop identity: the same person,
// asking the hub to send the traffic on to their exit.
func HopName(u *User) string { return u.Name + "+hop" }

func derive(secret, label string) []byte {
	m := hmac.New(sha256.New, []byte(secret))
	m.Write([]byte("vpnhub-hop:" + label))
	return m.Sum(nil)
}

// HopIdentity returns a copy of u with the credentials of its Multi Hop
// identity. They come from u's own secrets, so a reset changes both and
// nothing more has to be stored.
func HopIdentity(u *User) *User {
	h := *u
	h.Name = HopName(u)
	b := derive(u.UUID, "uuid")
	b[6] = b[6]&0x0f | 0x40
	b[8] = b[8]&0x3f | 0x80
	x := hex.EncodeToString(b[:16])
	h.UUID = fmt.Sprintf("%s-%s-%s-%s-%s", x[:8], x[8:12], x[12:16], x[16:20], x[20:32])
	n := 32
	if raw, err := base64.StdEncoding.DecodeString(u.SSKey); err == nil && len(raw) > 0 && len(raw) <= 32 {
		n = len(raw)
	}
	h.SSKey = base64.StdEncoding.EncodeToString(derive(u.SSKey, "ss")[:n])
	h.Password = hex.EncodeToString(derive(u.Password, "password")[:16])
	return &h
}

// ParseWGConf reads a WireGuard file ([Interface] and the first [Peer]).
func ParseWGConf(text string) (WGConf, error) {
	var c WGConf
	section := ""
	peers := 0
	for _, line := range strings.Split(text, "\n") {
		line = strings.TrimSpace(line)
		if i := strings.IndexAny(line, "#;"); i >= 0 {
			line = strings.TrimSpace(line[:i])
		}
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "[") {
			section = strings.ToLower(strings.Trim(line, "[] "))
			if section == "peer" {
				peers++
			}
			continue
		}
		k, v, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		k, v = strings.ToLower(strings.TrimSpace(k)), strings.TrimSpace(v)
		list := func() []string {
			var out []string
			for _, p := range strings.Split(v, ",") {
				if p = strings.TrimSpace(p); p != "" {
					out = append(out, p)
				}
			}
			return out
		}
		switch {
		case section == "interface" && k == "privatekey":
			c.PrivateKey = v
		case section == "interface" && k == "address":
			c.Address = append(c.Address, list()...)
		case section == "interface" && k == "dns":
			for _, d := range list() {
				if net.ParseIP(d) != nil {
					c.DNS = append(c.DNS, d)
				}
			}
		case section == "interface" && k == "mtu":
			c.MTU, _ = strconv.Atoi(v)
		case section == "peer" && peers == 1 && k == "publickey":
			c.PublicKey = v
		case section == "peer" && peers == 1 && k == "presharedkey":
			c.PresharedKey = v
		case section == "peer" && peers == 1 && k == "endpoint":
			c.Endpoint = v
		case section == "peer" && peers == 1 && k == "persistentkeepalive":
			c.Keepalive, _ = strconv.Atoi(v)
		}
	}
	if !ValidWGKey(c.PrivateKey) {
		return c, fmt.Errorf("檔案沒有有效的 PrivateKey")
	}
	if !ValidWGKey(c.PublicKey) {
		return c, fmt.Errorf("檔案沒有有效的 [Peer] PublicKey")
	}
	if c.PresharedKey != "" && !ValidWGKey(c.PresharedKey) {
		return c, fmt.Errorf("PresharedKey 無效")
	}
	if _, _, err := net.SplitHostPort(c.Endpoint); err != nil {
		return c, fmt.Errorf("檔案沒有有效的 Endpoint（主機:端口）")
	}
	if len(c.Address) == 0 {
		return c, fmt.Errorf("檔案沒有 Address")
	}
	for i, a := range c.Address {
		if !strings.Contains(a, "/") {
			if ip := net.ParseIP(a); ip != nil && ip.To4() != nil {
				c.Address[i] = a + "/32"
			} else {
				c.Address[i] = a + "/128"
			}
		}
		if _, _, err := net.ParseCIDR(c.Address[i]); err != nil {
			return c, fmt.Errorf("Address %q 無效", a)
		}
	}
	return c, nil
}

// ValidWGKey reports whether k is a base64 32-byte WireGuard key.
func ValidWGKey(k string) bool {
	b, err := base64.StdEncoding.DecodeString(strings.TrimSpace(k))
	return err == nil && len(b) == 32
}
