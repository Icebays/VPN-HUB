package gen

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net"
	"net/netip"
	"net/url"
	"strconv"
	"strings"

	"gopkg.in/yaml.v3"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func hostPort(h string, p int) string { return net.JoinHostPort(h, strconv.Itoa(p)) }

// ShareLink returns a v2rayN / Shadowrocket / NekoBox style URI for a node.
// OpenVPN has no URI scheme and returns "".
func ShareLink(s *core.Settings, st *core.State, u *core.User, n Node) string {
	p := s.Protocols
	k := st.Keys
	frag := "#" + url.PathEscape(s.Name+" "+n.Tag)
	switch n.Proto {
	case core.ProtoVLESS:
		q := url.Values{}
		q.Set("encryption", "none")
		q.Set("flow", "xtls-rprx-vision")
		q.Set("security", "reality")
		q.Set("sni", p.VLESS.ServerName)
		q.Set("fp", orDefault(p.VLESS.Fingerprint, "chrome"))
		q.Set("pbk", k.RealityPublicKey)
		q.Set("sid", k.RealityShortIDs[0])
		q.Set("type", "tcp")
		return "vless://" + u.UUID + "@" + hostPort(n.Host, n.Port) + "?" + q.Encode() + frag
	case core.ProtoVMess:
		v := map[string]any{
			"v": "2", "ps": s.Name + " " + n.Tag, "add": n.Host, "port": strconv.Itoa(n.Port),
			"id": u.UUID, "aid": "0", "scy": "auto", "net": "ws", "type": "none",
			"host": p.VMess.Host, "path": p.VMess.Path, "tls": "",
		}
		b, _ := json.Marshal(v)
		return "vmess://" + base64.StdEncoding.EncodeToString(b)
	case core.ProtoSS:
		// SIP002; 2022 methods use plain percent-encoded userinfo.
		userinfo := url.PathEscape(p.SS.Method) + ":" + url.PathEscape(k.SSServerKey+":"+u.SSKey)
		return "ss://" + userinfo + "@" + hostPort(n.Host, n.Port) + frag
	case core.ProtoHysteria2:
		q := url.Values{}
		q.Set("sni", p.Hysteria2.ServerName)
		q.Set("obfs", "salamander")
		q.Set("obfs-password", k.Hy2ObfsPassword)
		q.Set("insecure", "1")
		q.Set("pinSHA256", k.Hy2CertSHA256)
		if n.HopEnd > 0 {
			q.Set("mport", fmt.Sprintf("%d-%d", n.Port, n.HopEnd))
		}
		return "hysteria2://" + url.PathEscape(u.Password) + "@" + hostPort(n.Host, n.Port) + "/?" + q.Encode() + frag
	case core.ProtoWireGuard:
		q := url.Values{}
		q.Set("publickey", k.WGPublicKey)
		q.Set("presharedkey", u.WGPresharedKey)
		q.Set("address", u.WGAddress)
		q.Set("mtu", strconv.Itoa(p.WireGuard.MTU))
		return "wireguard://" + url.PathEscape(u.WGPrivateKey) + "@" + hostPort(n.Host, n.Port) + "?" + q.Encode() + frag
	}
	return ""
}

// V2RaySubscription returns the base64 list of share links.
func V2RaySubscription(s *core.Settings, st *core.State, u *core.User) string {
	var lines []string
	for _, n := range Nodes(s, st) {
		if l := ShareLink(s, st, u, n); l != "" {
			lines = append(lines, l)
		}
	}
	// Multi Hop: the same servers with the hop identity, named "多跳 …".
	hid := core.HopIdentity(u)
	for _, n := range HopNodes(s, st, u) {
		if l := ShareLink(s, st, hid, n); l != "" {
			lines = append(lines, l)
		}
	}
	return base64.StdEncoding.EncodeToString([]byte(strings.Join(lines, "\n")))
}

// ---- Clash Meta (mihomo) ----

type clashConfig struct {
	MixedPort    int              `yaml:"mixed-port"`
	AllowLan     bool             `yaml:"allow-lan"`
	Mode         string           `yaml:"mode"`
	LogLevel     string           `yaml:"log-level"`
	IPv6         bool             `yaml:"ipv6"`
	UnifiedDelay bool             `yaml:"unified-delay"`
	DNS          map[string]any   `yaml:"dns"`
	Proxies      []map[string]any `yaml:"proxies"`
	ProxyGroups  []map[string]any `yaml:"proxy-groups"`
	Rules        []string         `yaml:"rules"`
}

// ClashConfig renders a mihomo (Clash Meta) profile. OpenVPN is omitted
// because mihomo does not support it.
func ClashConfig(s *core.Settings, st *core.State, u *core.User) ([]byte, error) {
	p := s.Protocols
	k := st.Keys
	var proxies []map[string]any
	var names, tunnels, hops []string
	type entry struct {
		n  Node
		id *core.User
	}
	var list []entry
	for _, n := range Nodes(s, st) {
		list = append(list, entry{n, u})
	}
	hid := core.HopIdentity(u)
	for _, n := range HopNodes(s, st, u) {
		list = append(list, entry{n, hid})
	}
	for _, e := range list {
		n, u := e.n, e.id
		var px map[string]any
		switch n.Proto {
		case core.ProtoVLESS:
			px = map[string]any{
				"type": "vless", "server": n.Host, "port": n.Port, "uuid": u.UUID,
				"network": "tcp", "tls": true, "udp": true, "flow": "xtls-rprx-vision",
				"servername": p.VLESS.ServerName, "client-fingerprint": orDefault(p.VLESS.Fingerprint, "chrome"),
				"reality-opts": map[string]any{"public-key": k.RealityPublicKey, "short-id": k.RealityShortIDs[0]},
			}
		case core.ProtoVMess:
			ws := map[string]any{"path": p.VMess.Path}
			if p.VMess.Host != "" {
				ws["headers"] = map[string]any{"Host": p.VMess.Host}
			}
			px = map[string]any{
				"type": "vmess", "server": n.Host, "port": n.Port, "uuid": u.UUID, "alterId": 0,
				"cipher": "auto", "udp": true, "network": "ws", "ws-opts": ws,
			}
		case core.ProtoSS:
			px = map[string]any{
				"type": "ss", "server": n.Host, "port": n.Port, "cipher": p.SS.Method,
				"password": k.SSServerKey + ":" + u.SSKey, "udp": true,
			}
		case core.ProtoHysteria2:
			px = map[string]any{
				"type": "hysteria2", "server": n.Host, "port": n.Port, "password": u.Password,
				"sni": p.Hysteria2.ServerName, "skip-cert-verify": true, "fingerprint": k.Hy2CertSHA256,
				"obfs": "salamander", "obfs-password": k.Hy2ObfsPassword,
				"alpn": []string{"h3"}, "up": fmt.Sprintf("%d Mbps", p.Hysteria2.UpMbps), "down": fmt.Sprintf("%d Mbps", p.Hysteria2.DownMbps),
			}
			if n.HopEnd > 0 {
				px["ports"] = fmt.Sprintf("%d-%d", n.Port, n.HopEnd)
				px["hop-interval"] = int(p.Hysteria2.HopInterval.D().Seconds())
			}
		case core.ProtoWireGuard:
			addr := u.WGAddress
			if pf, err := netip.ParsePrefix(addr); err == nil {
				addr = pf.Addr().String()
			}
			px = map[string]any{
				"type": "wireguard", "server": n.Host, "port": n.Port, "ip": addr,
				"private-key": u.WGPrivateKey, "public-key": k.WGPublicKey,
				"pre-shared-key": u.WGPresharedKey, "mtu": p.WireGuard.MTU, "udp": true,
				"remote-dns-resolve": true, "dns": []string{p.WireGuard.DNS},
			}
		default:
			continue
		}
		px["name"] = n.Tag
		proxies = append(proxies, px)
		if e.id == hid {
			hops = append(hops, n.Tag)
		} else if IsTunnel(n.Proto) {
			tunnels = append(tunnels, n.Tag)
		} else {
			names = append(names, n.Tag)
		}
	}
	sel := append([]string{"♻️ 自動選擇"}, names...)
	if len(hops) > 0 {
		sel = append([]string{"♻️ 自動選擇", "🌍 多跳"}, names...)
	}
	sel = append(sel, tunnels...)
	sel = append(sel, "DIRECT")
	groups := []map[string]any{
		{"name": "🚀 節點選擇", "type": "select", "proxies": sel},
		{"name": "♻️ 自動選擇", "type": "url-test", "proxies": nonEmpty(names, tunnels), "url": s.Client.URLTestURL, "interval": 180, "tolerance": 100, "lazy": true},
	}
	if len(hops) > 0 {
		groups = append(groups, map[string]any{"name": "🌍 多跳", "type": "url-test", "proxies": hops, "url": s.Client.URLTestURL, "interval": 300, "tolerance": 150, "lazy": true})
	}
	rules := []string{"GEOIP,private,DIRECT,no-resolve"}
	if s.Client.BypassCN {
		rules = append(rules, "GEOSITE,cn,DIRECT", "GEOIP,CN,DIRECT")
	}
	rules = append(rules, "MATCH,🚀 節點選擇")
	cfg := clashConfig{
		MixedPort: 7890, Mode: "rule", LogLevel: "warning", IPv6: true, UnifiedDelay: true,
		DNS: map[string]any{
			"enable":                  true,
			"enhanced-mode":           "fake-ip",
			"fake-ip-range":           "198.18.0.1/16",
			"default-nameserver":      []string{"223.5.5.5", "119.29.29.29"},
			"nameserver":              []string{s.Client.RemoteDNS},
			"nameserver-policy":       map[string]any{"geosite:cn": []string{s.Client.LocalDNS}},
			"proxy-server-nameserver": []string{s.Client.LocalDNS},
		},
		Proxies: proxies, ProxyGroups: groups, Rules: rules,
	}
	return yaml.Marshal(cfg)
}

func nonEmpty(a, b []string) []string {
	if len(a) > 0 {
		return a
	}
	if len(b) > 0 {
		return b
	}
	return []string{"DIRECT"}
}

// ---- native configs ----

// WireGuardConf renders a wg-quick configuration for the user.
func WireGuardConf(s *core.Settings, st *core.State, u *core.User) (string, error) {
	var node *Node
	for _, n := range Nodes(s, st) {
		if n.Proto == core.ProtoWireGuard {
			n := n
			node = &n
		}
	}
	if node == nil {
		return "", fmt.Errorf("wireguard is disabled")
	}
	p := s.Protocols.WireGuard
	return fmt.Sprintf(`# %s - %s (WireGuard)
# Public port rotates; refresh this file from your subscription when it stops working.
[Interface]
PrivateKey = %s
Address = %s
DNS = %s
MTU = %d

[Peer]
PublicKey = %s
PresharedKey = %s
Endpoint = %s
AllowedIPs = 0.0.0.0/0, ::/0
PersistentKeepalive = 25
`, s.Name, u.Name, u.WGPrivateKey, u.WGAddress, p.DNS, p.MTU, st.Keys.WGPublicKey, u.WGPresharedKey, hostPort(node.Host, node.Port)), nil
}

// OpenVPNConf renders an inline .ovpn profile for OpenVPN 2.6 / Connect.
func OpenVPNConf(s *core.Settings, st *core.State, u *core.User) (string, error) {
	var node *Node
	for _, n := range Nodes(s, st) {
		if n.Proto == core.ProtoOpenVPN {
			n := n
			node = &n
		}
	}
	if node == nil {
		return "", fmt.Errorf("openvpn is disabled")
	}
	p := s.Protocols.OpenVPN
	proto := "udp"
	if p.Network == "tcp" {
		proto = "tcp-client"
	}
	var b strings.Builder
	fmt.Fprintf(&b, "# %s - %s (OpenVPN)\n# Ports rotate; re-download from your subscription when it stops working.\n", s.Name, u.Name)
	b.WriteString("client\ndev tun\nnobind\npersist-key\npersist-tun\nremote-random\n")
	fmt.Fprintf(&b, "proto %s\n", proto)
	for _, port := range node.Ports {
		fmt.Fprintf(&b, "remote %s %d\n", node.Host, port)
	}
	b.WriteString("resolv-retry infinite\nremote-cert-tls server\nverify-x509-name vpnhub-server name\n")
	b.WriteString("data-ciphers AES-256-GCM:AES-128-GCM:CHACHA20-POLY1305\nauth-nocache\nverb 3\n")
	b.WriteString("auth-user-pass\n")
	fmt.Fprintf(&b, "<auth-user-pass>\n%s\n%s\n</auth-user-pass>\n", u.Name, u.Password)
	fmt.Fprintf(&b, "<ca>\n%s\n</ca>\n", strings.TrimSpace(st.Keys.OVPNCACertPEM))
	fmt.Fprintf(&b, "<tls-crypt>\n%s\n</tls-crypt>\n", strings.TrimSpace(st.Keys.OVPNTLSCryptKey))
	return b.String(), nil
}
