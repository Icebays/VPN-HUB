package gen

import (
	"encoding/json"
	"net/url"
	"strings"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// ClientOptions tune the generated sing-box client profile.
type ClientOptions struct {
	// Mode: "tun" (system VPN), "proxy" (system proxy), "socks" (local
	// SOCKS/HTTP only, e.g. Android with an external tun2socks).
	Mode string
	// Platform: "android", "ios", "macos", "windows", "linux", "openwrt".
	Platform string
	// MixedPort is the local SOCKS5/HTTP port (default 2080).
	MixedPort int
	// BypassCN overrides Settings.Client.BypassCN when non-nil.
	BypassCN *bool
	// ClashAPI enables the local controller used by the VPN-HUB app.
	ClashAPI       bool
	ClashAPISecret string
	// NoIPv6 leaves the IPv6 address off the TUN interface, for systems
	// with IPv6 disabled (sing-box cannot start the TUN there otherwise).
	NoIPv6 bool
}

const (
	tagProxy  = "proxy"
	tagAuto   = "auto"
	tagDirect = "direct"
	// TagHop is the group of a Multi Hop user's hop nodes: traffic sent
	// to it leaves through the exit the user picked. The app routes
	// whole devices or chosen domains to it.
	TagHop = "hop"
)

// HopTag names the Multi Hop twin of a node.
func HopTag(nodeTag string) string { return "多跳 " + nodeTag }

// HopNodes are the proxy nodes a Multi Hop user reaches the exit through
// (WireGuard and OpenVPN tunnels carry one identity only). A user who may
// hop but has picked no exit has none: the app sends everything through
// them when it finds any, and there is nowhere to send it on to.
func HopNodes(s *core.Settings, st *core.State, u *core.User) []Node {
	if !u.MultiHop || u.HopExit == "" {
		return nil
	}
	var out []Node
	for _, n := range Nodes(s, st) {
		if n.Proto == core.ProtoWireGuard || n.Proto == core.ProtoOpenVPN {
			continue
		}
		n.Tag = HopTag(n.Tag)
		out = append(out, n)
	}
	return out
}

// ClientOutbound renders a sing-box outbound/endpoint for a node.
// It returns isEndpoint=true for WireGuard/OpenVPN.
func ClientOutbound(s *core.Settings, st *core.State, u *core.User, n Node) (M, bool) {
	p := s.Protocols
	k := st.Keys
	switch n.Proto {
	case core.ProtoVLESS:
		return M{
			"type": "vless", "tag": n.Tag, "server": n.Host, "server_port": n.Port,
			"uuid": u.UUID, "flow": "xtls-rprx-vision",
			"tls": M{
				"enabled":     true,
				"server_name": p.VLESS.ServerName,
				"utls":        M{"enabled": true, "fingerprint": orDefault(p.VLESS.Fingerprint, "chrome")},
				"reality":     M{"enabled": true, "public_key": k.RealityPublicKey, "short_id": k.RealityShortIDs[0]},
			},
		}, false
	case core.ProtoVMess:
		tr := M{"type": "ws", "path": p.VMess.Path}
		if p.VMess.Host != "" {
			tr["headers"] = M{"Host": p.VMess.Host}
		}
		return M{
			"type": "vmess", "tag": n.Tag, "server": n.Host, "server_port": n.Port,
			"uuid": u.UUID, "security": "auto", "alter_id": 0, "transport": tr,
		}, false
	case core.ProtoSS:
		return M{
			"type": "shadowsocks", "tag": n.Tag, "server": n.Host, "server_port": n.Port,
			"method": p.SS.Method, "password": k.SSServerKey + ":" + u.SSKey,
		}, false
	case core.ProtoHysteria2:
		o := M{
			"type": "hysteria2", "tag": n.Tag, "server": n.Host, "server_port": n.Port,
			"up_mbps": p.Hysteria2.UpMbps, "down_mbps": p.Hysteria2.DownMbps,
			"password": u.Password,
			"obfs":     M{"type": "salamander", "password": k.Hy2ObfsPassword},
			"tls": M{
				"enabled":                       true,
				"server_name":                   p.Hysteria2.ServerName,
				"alpn":                          []string{"h3"},
				"certificate_public_key_sha256": []string{k.Hy2PinSHA256},
			},
		}
		if n.HopEnd > 0 {
			o["server_ports"] = []string{n.HopRange()}
			o["hop_interval"] = p.Hysteria2.HopInterval.D().String()
		}
		return o, false
	case core.ProtoWireGuard:
		return M{
			"type": "wireguard", "tag": n.Tag, "mtu": p.WireGuard.MTU,
			"address":     []string{u.WGAddress},
			"private_key": u.WGPrivateKey,
			"peers": []M{{
				"address": n.Host, "port": n.Port,
				"public_key": k.WGPublicKey, "pre_shared_key": u.WGPresharedKey,
				// No keepalive: with one the tunnel greets the hub every
				// 25 s though another line is in use.
				"allowed_ips": []string{"0.0.0.0/0", "::/0"},
			}},
		}, true
	case core.ProtoOpenVPN:
		var servers []M
		for _, port := range n.Ports {
			servers = append(servers, M{"server": n.Host, "server_port": port, "network": p.OpenVPN.Network})
		}
		return M{
			"type": "openvpn-client", "tag": n.Tag,
			"servers":  servers,
			"username": u.Name, "password": u.Password,
			"tls": M{
				"certificate":            pemLines(k.OVPNCACertPEM),
				"remote_certificate_tls": "server",
				"control_wrap":           M{"type": "tls_crypt", "key": pemLines(k.OVPNTLSCryptKey)},
			},
		}, true
	}
	return nil, false
}

// dnsServer converts "https://1.1.1.1/dns-query", "tls://8.8.8.8",
// "udp://223.5.5.5" or a bare IP into a sing-box 1.12+ DNS server object.
func dnsServer(tag, addr string) M {
	if !strings.Contains(addr, "://") {
		return M{"type": "udp", "tag": tag, "server": addr}
	}
	uu, err := url.Parse(addr)
	if err != nil {
		return M{"type": "udp", "tag": tag, "server": addr}
	}
	m := M{"type": uu.Scheme, "tag": tag, "server": uu.Hostname()}
	if port := uu.Port(); port != "" {
		var n int
		for _, c := range port {
			n = n*10 + int(c-'0')
		}
		m["server_port"] = n
	}
	if (uu.Scheme == "https" || uu.Scheme == "h3") && uu.Path != "" && uu.Path != "/dns-query" {
		m["path"] = uu.Path
	}
	return m
}

// tagHubDNS is answered by the hub's own resolver: the hub takes every DNS
// query that comes out of the tunnel, wherever it is addressed.
const tagHubDNS = "remote-hub"

// dnsBackup keeps names resolving when the hub cannot reach the remote DNS
// server. That server alone answered every name, so a hub whose provider
// drops 1.1.1.1 left its users without internet on every line, while a
// Multi Hop exit, which asks from another country, worked. The app does the
// same to profiles from older hubs (profile_fix.dart).
//
// The default server is asked together with a second one and the first
// answer is used; a server the admin chose (a filter, say) is asked alone.
// The hub's resolver, which may be the provider's, comes last.
func dnsBackup(remote string) (servers, rules []M) {
	tags := []string{"remote"}
	if remote == core.DefaultRemoteDNS {
		servers = append(servers, M{"type": "https", "tag": "remote-2", "server": "8.8.8.8", "detour": tagProxy})
		tags = append(tags, "remote-2")
	}
	servers = append(servers, M{"type": "tcp", "tag": tagHubDNS, "server": "8.8.8.8", "detour": tagProxy})
	for _, t := range tags {
		rules = append(rules, M{"action": "evaluate", "tag": t, "server": t, "timeout": "3s"})
	}
	for _, t := range tags {
		for _, code := range []string{"NOERROR", "NXDOMAIN"} {
			rules = append(rules, M{"match_response": t, "response_rcode": code, "action": "respond", "race": true})
		}
	}
	return servers, rules
}

// ClientConfig renders a full sing-box client profile for user u.
func ClientConfig(s *core.Settings, st *core.State, u *core.User, o ClientOptions) ([]byte, error) {
	if o.MixedPort == 0 {
		o.MixedPort = 2080
	}
	if o.Mode == "" {
		o.Mode = "tun"
	}
	bypass := s.Client.BypassCN
	if o.BypassCN != nil {
		bypass = *o.BypassCN
	}

	var outbounds, endpoints []M
	var proxyTags, tunnelTags []string
	for _, n := range Nodes(s, st) {
		ob, isEP := ClientOutbound(s, st, u, n)
		if ob == nil {
			continue
		}
		if isEP {
			endpoints = append(endpoints, ob)
			tunnelTags = append(tunnelTags, n.Tag)
		} else {
			outbounds = append(outbounds, ob)
			proxyTags = append(proxyTags, n.Tag)
		}
	}

	var hopTags []string
	hid := core.HopIdentity(u)
	for _, n := range HopNodes(s, st, u) {
		if ob, _ := ClientOutbound(s, st, hid, n); ob != nil {
			outbounds = append(outbounds, ob)
			hopTags = append(hopTags, n.Tag)
		}
	}

	selector := []string{}
	if len(proxyTags) > 0 {
		selector = append(selector, tagAuto)
	}
	selector = append(selector, proxyTags...)
	selector = append(selector, tunnelTags...)
	selector = append(selector, tagDirect)

	var groups []M
	groups = append(groups, M{"type": "selector", "tag": tagProxy, "outbounds": selector, "default": selector[0], "interrupt_exist_connections": false})
	if len(proxyTags) > 0 {
		groups = append(groups, M{
			"type": "urltest", "tag": tagAuto, "outbounds": proxyTags,
			// For other sing-box apps: VPN-HUB's own replace both groups
			// and test nothing while the line in use works. Each round
			// tries every protocol, which a network that looks for
			// proxies notices, so no more often than sing-box's default.
			"url": s.Client.URLTestURL, "interval": "3m", "tolerance": 100, "idle_timeout": "5m",
			// Switching node only affects new connections: open ones (a
			// video call, a download) are not cut every time a probe
			// finds a slightly faster node.
			"interrupt_exist_connections": false,
		})
	}
	if len(hopTags) > 0 {
		groups = append(groups, M{
			"type": "urltest", "tag": TagHop, "outbounds": hopTags,
			"url": s.Client.URLTestURL, "interval": "3m", "tolerance": 150, "idle_timeout": "5m",
			"interrupt_exist_connections": false,
		})
	}
	all := append(groups, outbounds...)
	all = append(all, M{"type": "direct", "tag": tagDirect})

	var inbounds []M
	mixed := M{"type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": o.MixedPort}
	switch o.Mode {
	case "tun":
		tun := M{
			"type": "tun", "tag": "tun-in",
			"address":      tunAddrs(o.NoIPv6),
			"mtu":          9000,
			"auto_route":   true,
			"strict_route": true,
			"stack":        "mixed",
		}
		if o.Platform == "openwrt" || o.Platform == "linux" {
			tun["auto_redirect"] = true
			tun["stack"] = "system"
		}
		if o.Platform == "ios" || o.Platform == "android" {
			tun["stack"] = "gvisor"
		}
		inbounds = append(inbounds, tun, mixed)
	case "proxy":
		// On Linux, sing-box can only set the GNOME/KDE proxy and treats
		// any failure (other desktops, running as root) as fatal, so the
		// app shows the local proxy address there instead.
		if o.Platform != "linux" {
			mixed["set_system_proxy"] = true
		}
		inbounds = append(inbounds, mixed)
	default: // socks
		inbounds = append(inbounds, mixed)
	}

	rules := []M{
		{"action": "sniff"},
		{"protocol": "dns", "action": "hijack-dns"},
		{"ip_is_private": true, "outbound": tagDirect},
	}
	// The VPN-HUB router publishes this name through the LAN's DNS; the app
	// looks it up to pause itself on that network, so never ask the tunnel.
	dnsRules := []M{{"domain_suffix": []string{"vpnhub-router.internal"}, "action": "route", "server": "system"}}
	var ruleSets []M
	if bypass {
		rules = append(rules, M{"rule_set": []string{"geosite-cn", "geoip-cn"}, "outbound": tagDirect})
		dnsRules = append(dnsRules, M{"rule_set": "geosite-cn", "action": "route", "server": "local"})
		ruleSets = []M{
			{"type": "remote", "tag": "geosite-cn", "format": "binary", "url": s.Client.GeositeCNURL, "http_client": "via-proxy", "update_interval": "72h"},
			{"type": "remote", "tag": "geoip-cn", "format": "binary", "url": s.Client.GeoIPCNURL, "http_client": "via-proxy", "update_interval": "72h"},
		}
	}

	// QUIC (UDP 443) through the proxy: turned away, so browsers use
	// HTTPS over TCP at once. Through the mobile apps' SOCKS UDP relay,
	// Chrome's QUIC could start and then break on every line
	// (ERR_QUIC_PROTOCOL_ERROR). Direct traffic above keeps QUIC.
	rules = append(rules, M{"network": []string{"udp"}, "port": []int{443}, "action": "reject"})

	remote := dnsServer("remote", s.Client.RemoteDNS)
	remote["detour"] = tagProxy
	backup, backupRules := dnsBackup(s.Client.RemoteDNS)
	route := M{
		"rules":                   rules,
		"final":                   tagProxy,
		"default_domain_resolver": "local",
	}
	if o.Mode == "tun" {
		route["auto_detect_interface"] = true
	}
	if len(ruleSets) > 0 {
		route["rule_set"] = ruleSets
		route["default_http_client"] = "via-proxy"
	}
	cfg := M{
		"log": M{"level": "warn", "timestamp": true},
		"dns": M{
			"servers": append([]M{remote, dnsServer("local", s.Client.LocalDNS), {"type": "local", "tag": "system"}}, backup...),
			"rules":   append(dnsRules, backupRules...),
			"final":   tagHubDNS,
			// IPv4 addresses only: phones often have IPv6 (mainland and
			// Hong Kong mobile networks) while many servers, Docker ones
			// included, do not. An app given an IPv6 address connects to
			// the tunnel at once (it answers for every address), then the
			// server cannot reach that address and the connection closes:
			// Chrome showed ERR_CONNECTION_CLOSED / ERR_QUIC_PROTOCOL_ERROR
			// on every line. With A records only, apps use IPv4.
			"strategy": "ipv4_only",
		},
		"inbounds":  inbounds,
		"outbounds": all,
		"route":     route,
		"experimental": M{
			"cache_file": M{"enabled": true},
		},
	}
	if len(ruleSets) > 0 {
		// Not `proxy`: with a WireGuard or OpenVPN line picked there, the
		// tunnel is not up yet when the core fetches the lists to start.
		via := tagProxy
		if len(proxyTags) > 0 {
			via = tagAuto
		}
		cfg["http_clients"] = []M{{"tag": "via-proxy", "detour": via}}
	}
	if len(endpoints) > 0 {
		cfg["endpoints"] = endpoints
	}
	if o.ClashAPI {
		cfg["experimental"].(M)["clash_api"] = M{
			"external_controller": "127.0.0.1:9090",
			"secret":              o.ClashAPISecret,
		}
	}
	return json.MarshalIndent(cfg, "", "  ")
}

func tunAddrs(noIPv6 bool) []string {
	if noIPv6 {
		return []string{"172.19.0.1/30"}
	}
	return []string{"172.19.0.1/30", "fdfe:dcba:9876::1/126"}
}
