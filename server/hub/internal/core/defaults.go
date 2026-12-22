package core

import (
	"errors"
	"fmt"
	"net/netip"
	"strings"
	"time"
)

// DefaultSettings returns sensible defaults for a fresh install.
func DefaultSettings() *Settings {
	return &Settings{
		Name: "VPN-HUB",
		Panel: PanelSettings{
			Listen: ":8443",
			Path:   "/" + RandomString(10),
			TLS:    "self-signed",
		},
		Firewall: FirewallSettings{Backend: "auto", HideInternalPorts: true},
		SingBox:  SingBoxSettings{Path: "sing-box", LogLevel: "warn", Manage: true},
		Rotation: RotationSettings{
			Enabled:            true,
			Interval:           Duration(6 * time.Hour),
			Grace:              Duration(48 * time.Hour),
			PortMin:            20000,
			PortMax:            60000,
			PortsPerProtocol:   2,
			HopRangeSize:       1000,
			AutoRotateOnReport: true,
			ReportThreshold:    1,
			MinRotateGap:       Duration(10 * time.Minute),
			BurnFor:            Duration(7 * 24 * time.Hour),
		},
		Protocols: ProtocolSettings{
			VLESS: VLESSSettings{
				Enabled: true, Port: 10443,
				ServerName: "www.microsoft.com", HandshakeServer: "www.microsoft.com", HandshakePort: 443,
				Fingerprint: "chrome",
			},
			VMess:     VMessSettings{Enabled: true, Port: 10080, Path: "/" + RandomString(12)},
			SS:        SSSettings{Enabled: true, Port: 10388, Method: "2022-blake3-aes-128-gcm"},
			Hysteria2: Hysteria2Settings{Enabled: true, Port: 10444, ServerName: "www.bing.com", UpMbps: 100, DownMbps: 300, HopInterval: Duration(30 * time.Second)},
			WireGuard: WireGuardSettings{Enabled: true, Port: 10820, Subnet: "10.66.0.0/24", MTU: 1280, DNS: "1.1.1.1"},
			OpenVPN:   OpenVPNSettings{Enabled: true, Port: 10194, Network: "udp", Subnet: "10.67.0.0/24", DNS: "1.1.1.1"},
		},
		Update: UpdateSettings{AutoHotfix: true, AutoMajor: true, Window: "03:00-05:00", Repo: "icebays/vpn-hub"},
		Client: ClientSettings{
			RemoteDNS:           DefaultRemoteDNS,
			LocalDNS:            "223.5.5.5",
			BypassCN:            true,
			URLTestURL:          "https://www.gstatic.com/generate_204",
			GeositeCNURL:        "https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs",
			GeoIPCNURL:          "https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-cn.srs",
			UpdateIntervalHours: 1,
		},
	}
}

// DefaultRemoteDNS is the DNS server clients ask through the tunnel.
const DefaultRemoteDNS = "https://1.1.1.1/dns-query"

// DirectMode is true when no firewall redirect is available: clients then
// connect straight to the internal ports and rotation is impossible.
func (s *Settings) DirectMode() bool {
	return s.Firewall.Backend == "none" || s.Firewall.Backend == "off"
}

// ProtoInfo describes how a protocol is exposed.
type ProtoInfo struct {
	Proto    Proto
	Enabled  bool
	Internal int
	// L4 lists the transport protocols the port must be open on.
	L4 []string
	// Hop means the public side is a UDP hopping range instead of ports.
	Hop bool
}

// Protos returns exposure info for every protocol.
func (s *Settings) Protos() []ProtoInfo {
	p := s.Protocols
	ovpnL4 := "udp"
	if p.OpenVPN.Network == "tcp" {
		ovpnL4 = "tcp"
	}
	return []ProtoInfo{
		{ProtoVLESS, p.VLESS.Enabled, p.VLESS.Port, []string{"tcp"}, false},
		{ProtoHysteria2, p.Hysteria2.Enabled, p.Hysteria2.Port, []string{"udp"}, true},
		{ProtoSS, p.SS.Enabled, p.SS.Port, []string{"tcp", "udp"}, false},
		{ProtoVMess, p.VMess.Enabled, p.VMess.Port, []string{"tcp"}, false},
		{ProtoWireGuard, p.WireGuard.Enabled, p.WireGuard.Port, []string{"udp"}, false},
		{ProtoOpenVPN, p.OpenVPN.Enabled, p.OpenVPN.Port, []string{ovpnL4}, false},
	}
}

// ProtoInfoOf returns exposure info for one protocol.
func (s *Settings) ProtoInfoOf(p Proto) (ProtoInfo, bool) {
	for _, pi := range s.Protos() {
		if pi.Proto == p {
			return pi, true
		}
	}
	return ProtoInfo{}, false
}

// Validate checks settings for obvious mistakes.
func (s *Settings) Validate() error {
	var errs []string
	if s.PublicHost == "" {
		errs = append(errs, "public_host is required")
	}
	r := s.Rotation
	if r.PortMin < 1024 || r.PortMax > 65535 || r.PortMin >= r.PortMax {
		errs = append(errs, "rotation port range must be within 1024-65535")
	}
	if r.PortsPerProtocol < 1 || r.PortsPerProtocol > 16 {
		errs = append(errs, "ports_per_protocol must be 1-16")
	}
	if r.HopRangeSize < 1 || r.HopRangeSize > (r.PortMax-r.PortMin)/4 {
		errs = append(errs, "hop_range_size too large for the port range")
	}
	if r.Interval.D() < 5*time.Minute && r.Enabled {
		errs = append(errs, "rotation interval must be at least 5m")
	}
	seen := map[string]Proto{}
	for _, pi := range s.Protos() {
		if !pi.Enabled {
			continue
		}
		if pi.Internal < 1 || pi.Internal > 65535 {
			errs = append(errs, fmt.Sprintf("%s: invalid internal port", pi.Proto))
		}
		if pi.Internal >= r.PortMin && pi.Internal <= r.PortMax {
			errs = append(errs, fmt.Sprintf("%s: internal port %d must be outside the rotation range", pi.Proto, pi.Internal))
		}
		for _, l4 := range pi.L4 {
			k := fmt.Sprintf("%s/%d", l4, pi.Internal)
			if other, ok := seen[k]; ok {
				errs = append(errs, fmt.Sprintf("%s and %s share internal port %s", other, pi.Proto, k))
			}
			seen[k] = pi.Proto
		}
	}
	for _, sub := range []string{s.Protocols.WireGuard.Subnet, s.Protocols.OpenVPN.Subnet} {
		if p, err := netip.ParsePrefix(sub); err != nil || !p.Addr().Is4() || p.Bits() > 29 {
			errs = append(errs, fmt.Sprintf("invalid IPv4 subnet %q", sub))
		}
	}
	if s.Protocols.OpenVPN.Network != "udp" && s.Protocols.OpenVPN.Network != "tcp" {
		errs = append(errs, "openvpn.network must be udp or tcp")
	}
	if !strings.HasPrefix(s.Panel.Path, "/") || len(s.Panel.Path) < 2 {
		errs = append(errs, "panel.path must start with / and not be empty")
	}
	if len(errs) > 0 {
		return errors.New(strings.Join(errs, "; "))
	}
	return nil
}
