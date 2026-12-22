// Package gen renders sing-box server/client configurations and the
// subscription formats understood by third-party clients.
package gen

import (
	"encoding/json"
	"net"
	"net/netip"
	"strconv"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// M is a JSON object.
type M = map[string]any

// Tags of server inbounds/endpoints.
const (
	TagVLESS = "vless-reality-in"
	TagVMess = "vmess-ws-in"
	TagSS    = "ss-in"
	TagHy2   = "hy2-in"
	TagWG    = "wg-in"
	TagOVPN  = "ovpn-in"
)

// StatsListen is where sing-box serves its Clash-compatible API, used by
// the hub to see who is connected and how much they transfer. Loopback
// only, with a secret derived from the hub's session secret.
const StatsListen = "127.0.0.1:19095"

// StatsSecret is the bearer token of the stats API.
func StatsSecret(st *core.State) string { return core.HMACHex(st.SessionSecret, "stats-api") }

// UserOutbound is the outbound a user's traffic leaves through: a plain
// "direct" outbound per user, so each connection names its user.
func UserOutbound(u *core.User) string { return "user-" + u.ID }

// InboundLabel names the protocol of an inbound tag.
func InboundLabel(tag string) string {
	switch tag {
	case TagVLESS:
		return "VLESS-Reality"
	case TagVMess:
		return "VMess-WS"
	case TagSS:
		return "Shadowsocks"
	case TagHy2:
		return "Hysteria2"
	case TagWG:
		return "WireGuard"
	case TagOVPN:
		return "OpenVPN"
	}
	return tag
}

// pemLines splits a PEM block into lines (sing-box accepts line arrays).
func pemLines(p string) []string {
	var out []string
	for _, l := range strings.Split(strings.TrimSpace(p), "\n") {
		if l = strings.TrimSpace(l); l != "" {
			out = append(out, l)
		}
	}
	return out
}

// serverAddr returns the first host address of a subnet with its prefix
// length, e.g. 10.66.0.0/24 -> 10.66.0.1/24.
func serverAddr(subnet string) string {
	p, err := netip.ParsePrefix(subnet)
	if err != nil {
		return subnet
	}
	return netip.PrefixFrom(p.Masked().Addr().Next(), p.Bits()).String()
}

// ServerConfig renders the sing-box server configuration.
func ServerConfig(s *core.Settings, st *core.State, now time.Time) ([]byte, error) {
	users := core.ActiveUsers(st, now)
	p := s.Protocols
	k := st.Keys
	hops := hopPlan(st, users)
	// Proxy protocols also accept each Multi Hop user's second identity.
	proxyUsers := append([]*core.User{}, users...)
	for _, h := range hops {
		proxyUsers = append(proxyUsers, h.id)
	}

	var inbounds, endpoints []M

	if p.VLESS.Enabled {
		var us []M
		for _, u := range proxyUsers {
			us = append(us, M{"name": u.Name, "uuid": u.UUID, "flow": "xtls-rprx-vision"})
		}
		inbounds = append(inbounds, M{
			"type": "vless", "tag": TagVLESS, "listen": "::", "listen_port": p.VLESS.Port,
			"users": nonNil(us),
			"tls": M{
				"enabled":     true,
				"server_name": p.VLESS.ServerName,
				"reality": M{
					"enabled":     true,
					"handshake":   M{"server": p.VLESS.HandshakeServer, "server_port": p.VLESS.HandshakePort},
					"private_key": k.RealityPrivateKey,
					"short_id":    k.RealityShortIDs,
				},
			},
		})
	}
	if p.VMess.Enabled {
		var us []M
		for _, u := range proxyUsers {
			us = append(us, M{"name": u.Name, "uuid": u.UUID, "alterId": 0})
		}
		tr := M{"type": "ws", "path": p.VMess.Path}
		inbounds = append(inbounds, M{
			"type": "vmess", "tag": TagVMess, "listen": "::", "listen_port": p.VMess.Port,
			"users": nonNil(us), "transport": tr,
		})
	}
	if p.SS.Enabled {
		var us []M
		for _, u := range proxyUsers {
			us = append(us, M{"name": u.Name, "password": u.SSKey})
		}
		inbounds = append(inbounds, M{
			"type": "shadowsocks", "tag": TagSS, "listen": "::", "listen_port": p.SS.Port,
			"method": p.SS.Method, "password": k.SSServerKey, "users": nonNil(us),
			"multiplex": M{"enabled": true},
		})
	}
	if p.Hysteria2.Enabled {
		var us []M
		for _, u := range proxyUsers {
			us = append(us, M{"name": u.Name, "password": u.Password})
		}
		inbounds = append(inbounds, M{
			"type": "hysteria2", "tag": TagHy2, "listen": "::", "listen_port": p.Hysteria2.Port,
			"up_mbps": p.Hysteria2.DownMbps, "down_mbps": p.Hysteria2.UpMbps, // server view is mirrored
			"obfs":  M{"type": "salamander", "password": k.Hy2ObfsPassword},
			"users": nonNil(us),
			"tls": M{
				"enabled":     true,
				"server_name": p.Hysteria2.ServerName,
				"alpn":        []string{"h3"},
				"certificate": pemLines(k.Hy2CertPEM),
				"key":         pemLines(k.Hy2KeyPEM),
			},
		})
	}
	if p.WireGuard.Enabled {
		var peers []M
		for _, u := range users {
			peers = append(peers, M{
				"public_key": u.WGPublicKey, "pre_shared_key": u.WGPresharedKey,
				"allowed_ips": []string{u.WGAddress},
			})
		}
		ep := M{
			"type": "wireguard", "tag": TagWG, "mtu": p.WireGuard.MTU,
			"address":     []string{serverAddr(p.WireGuard.Subnet)},
			"private_key": k.WGPrivateKey, "listen_port": p.WireGuard.Port,
			"peers": nonNil(peers),
		}
		endpoints = append(endpoints, ep)
	}
	if p.OpenVPN.Enabled {
		var us []M
		for _, u := range users {
			us = append(us, M{"username": u.Name, "password": u.Password})
		}
		if len(us) == 0 {
			// sing-box treats an empty user list as "no password auth";
			// keep a random unusable user so nobody gets in without one.
			// Deterministic so the rendered config stays stable between applies.
			us = append(us, M{"username": "_nobody", "password": core.HMACHex(st.SessionSecret, "ovpn-placeholder")})
		}
		push := M{"redirect_gateway": true, "redirect_gateway_flags": []string{"def1", "ipv6"}, "block_outside_dns": true}
		if p.OpenVPN.DNS != "" {
			push["dns"] = []string{p.OpenVPN.DNS}
		}
		endpoints = append(endpoints, M{
			"type": "openvpn-server", "tag": TagOVPN, "listen": "::", "listen_port": p.OpenVPN.Port,
			"network": p.OpenVPN.Network,
			"address": []string{serverAddr(p.OpenVPN.Subnet)},
			"users":   us,
			"tls": M{
				"certificate":               pemLines(k.OVPNServerCertPEM),
				"key":                       pemLines(k.OVPNServerKeyPEM),
				"verify_client_certificate": "none",
				"control_wrap":              M{"type": "tls_crypt", "key": pemLines(k.OVPNTLSCryptKey)},
			},
			"push": push,
		})
	}

	// One outbound per user, picked by the user's name (proxy protocols)
	// or tunnel address (WireGuard).
	outbounds := []M{{"type": "direct", "tag": "direct"}}
	rules := []M{
		{"action": "sniff"},
		{"protocol": "dns", "action": "hijack-dns"},
	}
	if r := selfRule(s); r != nil {
		rules = append(rules, r)
	}
	rules = append(rules, []M{
		// Never let VPN users reach the server's LAN / loopback.
		{"ip_is_private": true, "action": "reject"},
		{"protocol": "bittorrent", "action": "reject"},
	}...)
	for _, u := range users {
		tag := UserOutbound(u)
		outbounds = append(outbounds, M{"type": "direct", "tag": tag})
		rules = append(rules, M{"auth_user": []string{u.Name}, "action": "route", "outbound": tag})
		if p.WireGuard.Enabled && u.WGAddress != "" {
			rules = append(rules, M{"inbound": []string{TagWG}, "source_ip_cidr": []string{u.WGAddress}, "action": "route", "outbound": tag})
		}
	}

	dnsServers := []M{{"type": "local", "tag": "local"}}
	for _, ex := range hopExits(hops) {
		endpoints = append(endpoints, ex.endpoint)
		dnsServers = append(dnsServers, ex.dns)
	}
	for _, h := range hops {
		if h.exit == "" {
			// The exit is not ready (account removed, no server):
			// refuse rather than leave from the hub unnoticed.
			rules = append(rules, M{"auth_user": []string{h.id.Name}, "action": "reject"})
			continue
		}
		tag := HopOutbound(h.user)
		outbounds = append(outbounds, M{"type": "selector", "tag": tag, "outbounds": []string{h.exit}})
		rules = append(rules, M{"auth_user": []string{h.id.Name}, "action": "route", "outbound": tag})
	}

	cfg := M{
		"log": M{"level": orDefault(s.SingBox.LogLevel, "warn"), "timestamp": true},
		"dns": M{
			"servers": dnsServers,
		},
		"inbounds":  nonNil(inbounds),
		"outbounds": outbounds,
		"route": M{
			"rules":                   rules,
			"final":                   "direct",
			"default_domain_resolver": "local",
		},
		"experimental": M{
			"clash_api": M{"external_controller": StatsListen, "secret": StatsSecret(st)},
		},
	}
	if len(endpoints) > 0 {
		cfg["endpoints"] = endpoints
	}
	return json.MarshalIndent(cfg, "", "  ")
}

// selfRule sends users' connections to the hub's own panel (and
// subscription) to the panel on this machine. Many clouds (AWS, GCP,
// Oracle...) do not route a machine's traffic to its own public address
// back to it: through the hub, the app could not manage the hub, nor fetch
// the new ports after a rotation, which left it without internet until
// the VPN was turned off. Through a Multi Hop exit it worked.
func selfRule(s *core.Settings) M {
	host, port, err := net.SplitHostPort(s.Panel.Listen)
	if err != nil {
		return nil
	}
	p, err := strconv.Atoi(port)
	if err != nil || p <= 0 {
		return nil
	}
	target := "127.0.0.1"
	if a, err := netip.ParseAddr(host); err == nil && !a.IsUnspecified() {
		target = a.String()
	}
	var ips, domains []string
	seen := map[string]bool{}
	for _, h := range []string{s.PublicHost, s.Panel.Domain, s.DDNS.Domain} {
		h = strings.ToLower(strings.Trim(strings.TrimSpace(h), "[]"))
		if h == "" || seen[h] {
			continue
		}
		seen[h] = true
		if a, err := netip.ParseAddr(h); err == nil {
			ips = append(ips, netip.PrefixFrom(a, a.BitLen()).String())
		} else {
			domains = append(domains, h)
		}
	}
	if len(ips) == 0 && len(domains) == 0 {
		return nil
	}
	r := M{"port": []int{p}, "action": "route", "outbound": "direct", "override_address": target}
	if len(ips) > 0 {
		r["ip_cidr"] = ips
	}
	if len(domains) > 0 {
		r["domain"] = domains
	}
	return r
}

func nonNil(v []M) []M {
	if v == nil {
		return []M{}
	}
	return v
}

func orDefault(v, d string) string {
	if v == "" {
		return d
	}
	return v
}

// HopOutbound is the outbound of a user's Multi Hop traffic: a selector
// holding only the user's exit, so connection stats still name the user.
func HopOutbound(u *core.User) string { return "hop-" + u.ID }

// ExitTag names the endpoint of an exit location.
func ExitTag(id string) string { return "exit-" + core.HMACHex("exit", id)[:10] }

type hopUser struct {
	user *core.User
	id   *core.User // the Multi Hop identity
	exit string     // endpoint tag, "" when the exit is not ready
	conf core.WGConf
}

type exitOut struct{ endpoint, dns M }

func hopPlan(st *core.State, users []*core.User) []hopUser {
	var out []hopUser
	for _, u := range users {
		if !u.MultiHop {
			continue
		}
		h := hopUser{user: u, id: core.HopIdentity(u)}
		if u.HopExit != "" {
			if c, ok := st.Hop.ExitConf(u.HopExit); ok {
				h.exit, h.conf = ExitTag(u.HopExit), c
			}
		}
		out = append(out, h)
	}
	return out
}

// hopExits renders one WireGuard endpoint per exit in use, and a DNS
// server reached through it so names resolve as they would in that
// country.
func hopExits(hops []hopUser) []exitOut {
	seen := map[string]bool{}
	var out []exitOut
	for _, h := range hops {
		if h.exit == "" || seen[h.exit] {
			continue
		}
		seen[h.exit] = true
		c := h.conf
		host, port, _ := net.SplitHostPort(c.Endpoint)
		n, _ := strconv.Atoi(port)
		peer := M{
			"address": host, "port": n, "public_key": c.PublicKey,
			"allowed_ips": []string{"0.0.0.0/0", "::/0"},
		}
		if c.PresharedKey != "" {
			peer["pre_shared_key"] = c.PresharedKey
		}
		if c.Keepalive > 0 {
			peer["persistent_keepalive_interval"] = c.Keepalive
		}
		dns := "1.1.1.1"
		if len(c.DNS) > 0 {
			dns = c.DNS[0]
		}
		dnsTag := "dns-" + h.exit
		out = append(out, exitOut{
			endpoint: M{
				"type": "wireguard", "tag": h.exit, "mtu": orInt(c.MTU, 1420),
				"address": c.Address, "private_key": c.PrivateKey,
				"peers": []M{peer}, "domain_resolver": dnsTag,
			},
			dns: M{"type": "udp", "tag": dnsTag, "server": dns, "detour": h.exit},
		})
	}
	return out
}

func orInt(v, d int) int {
	if v == 0 {
		return d
	}
	return v
}
