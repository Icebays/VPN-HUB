// Package gen renders sing-box server/client configurations and the
// subscription formats understood by third-party clients.
package gen

import (
	"encoding/json"
	"net/netip"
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

	var inbounds, endpoints []M

	if p.VLESS.Enabled {
		var us []M
		for _, u := range users {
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
		for _, u := range users {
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
		for _, u := range users {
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
		for _, u := range users {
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

	cfg := M{
		"log": M{"level": orDefault(s.SingBox.LogLevel, "warn"), "timestamp": true},
		"dns": M{
			"servers": []M{{"type": "local", "tag": "local"}},
		},
		"inbounds": nonNil(inbounds),
		"outbounds": []M{
			{"type": "direct", "tag": "direct"},
		},
		"route": M{
			"rules": []M{
				{"action": "sniff"},
				{"protocol": "dns", "action": "hijack-dns"},
				// Never let VPN users reach the server's LAN / loopback.
				{"ip_is_private": true, "action": "reject"},
				{"protocol": "bittorrent", "action": "reject"},
			},
			"final":                   "direct",
			"default_domain_resolver": "local",
		},
	}
	if len(endpoints) > 0 {
		cfg["endpoints"] = endpoints
	}
	return json.MarshalIndent(cfg, "", "  ")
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
