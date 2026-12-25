// Package core holds the VPN Hub data model, persistent store, key material
// generation and the port-rotation engine.
package core

import (
	"encoding/json"
	"fmt"
	"time"
)

// Proto identifies one of the protocols served by the hub.
type Proto string

const (
	ProtoVLESS     Proto = "vless-reality"
	ProtoVMess     Proto = "vmess-ws"
	ProtoSS        Proto = "shadowsocks"
	ProtoHysteria2 Proto = "hysteria2"
	ProtoWireGuard Proto = "wireguard"
	ProtoOpenVPN   Proto = "openvpn"
)

// AllProtos lists protocols in display order.
var AllProtos = []Proto{ProtoVLESS, ProtoHysteria2, ProtoSS, ProtoVMess, ProtoWireGuard, ProtoOpenVPN}

// DisplayName is a short human readable label.
func (p Proto) DisplayName() string {
	switch p {
	case ProtoVLESS:
		return "VLESS-Reality"
	case ProtoVMess:
		return "VMess-WS"
	case ProtoSS:
		return "Shadowsocks"
	case ProtoHysteria2:
		return "Hysteria2"
	case ProtoWireGuard:
		return "WireGuard"
	case ProtoOpenVPN:
		return "OpenVPN"
	}
	return string(p)
}

// Duration is a time.Duration that (un)marshals as a Go duration string ("6h").
type Duration time.Duration

func (d Duration) MarshalJSON() ([]byte, error) { return json.Marshal(time.Duration(d).String()) }

func (d *Duration) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err != nil {
		var n int64
		if err2 := json.Unmarshal(b, &n); err2 != nil {
			return fmt.Errorf("duration: %w", err)
		}
		*d = Duration(time.Duration(n) * time.Second)
		return nil
	}
	v, err := time.ParseDuration(s)
	if err != nil {
		return err
	}
	*d = Duration(v)
	return nil
}

func (d Duration) D() time.Duration { return time.Duration(d) }

// Settings is the admin-editable configuration (config.json).
type Settings struct {
	// PublicHost is the IP address or domain clients connect to.
	PublicHost string `json:"public_host"`
	// Name is shown as the subscription / profile name.
	Name string `json:"name"`
	// Location puts the server on the app's map: a country code ("HK") or
	// an airport code ("HKG"). Empty: detected automatically.
	Location string `json:"location,omitempty"`

	Panel     PanelSettings    `json:"panel"`
	Firewall  FirewallSettings `json:"firewall"`
	SingBox   SingBoxSettings  `json:"sing_box"`
	Rotation  RotationSettings `json:"rotation"`
	Protocols ProtocolSettings `json:"protocols"`
	Client    ClientSettings   `json:"client"`
	Update    UpdateSettings   `json:"update"`
	DDNS      DDNSSettings     `json:"ddns"`
}

// DDNSSettings keeps a DNS name pointing at the server's public IP, so a
// new IP (for example after the old one was blocked) reaches clients that
// connect by name without anyone changing their settings.
type DDNSSettings struct {
	Enabled bool `json:"enabled"`
	// Provider: cloudflare, duckdns, dynv6, noip, dynu, dyndns2, dnspod,
	// aliyun or custom.
	Provider string `json:"provider"`
	// Domain is the full name to update, e.g. "vpn.example.com".
	Domain string `json:"domain"`
	// Zone is the DNS zone (e.g. "example.com") for Cloudflare, DNSPod and Aliyun;
	// found automatically when empty.
	Zone string `json:"zone,omitempty"`
	// Token: API token (Cloudflare, DuckDNS, dynv6) or "ID,Token" (DNSPod).
	Token string `json:"token,omitempty"`
	// Username and Password; the AccessKey ID and Secret for Aliyun.
	Username string `json:"username,omitempty"`
	Password string `json:"password,omitempty"`
	// Server is the update host of a generic DynDNS2 service.
	Server string `json:"server,omitempty"`
	// URL is called for the custom provider; {ip}, {type} and {domain}
	// are replaced.
	URL string `json:"url,omitempty"`
	// IPv6 also keeps an AAAA record up to date.
	IPv6 bool `json:"ipv6,omitempty"`
	// Interval between checks of the public IP (default 5m).
	Interval Duration `json:"interval,omitempty"`
	// UseAsPublicHost makes Domain the address in every subscription.
	UseAsPublicHost bool `json:"use_as_public_host,omitempty"`
	// PreviousHost is the address Domain took the place of.
	PreviousHost string `json:"previous_host,omitempty"`
}

// UpdateSettings controls updates from GitHub releases. A hotfix (same
// major.minor, higher patch) is installed as soon as it is found; larger
// updates wait for the night window.
type UpdateSettings struct {
	AutoHotfix bool `json:"auto_hotfix"`
	AutoMajor  bool `json:"auto_major"`
	// Window is the server-local time range for larger updates, "03:00-05:00".
	Window string `json:"window"`
	// Repo is the GitHub repository releases come from, "owner/name".
	Repo string `json:"repo"`
	// Skip is the newest release the admin passed over by picking an older
	// one: it and those before it are not installed by themselves.
	Skip string `json:"skip,omitempty"`
}

type PanelSettings struct {
	// Listen address of the admin panel and subscription server, e.g. ":8443".
	Listen string `json:"listen"`
	// Path is a secret URL prefix for the admin panel, e.g. "/x7Kp2q".
	Path string `json:"path"`
	// TLS: "self-signed" (default), "acme", "file" or "off".
	TLS       string `json:"tls"`
	Domain    string `json:"domain,omitempty"`
	ACMEEmail string `json:"acme_email,omitempty"`
	CertFile  string `json:"cert_file,omitempty"`
	KeyFile   string `json:"key_file,omitempty"`
	// ACMEAuto: CertFile came from Let's Encrypt and is renewed this way.
	ACMEAuto *ACMESettings `json:"acme_auto,omitempty"`
	// PublicURL overrides the base URL printed in subscription links,
	// e.g. "https://sub.example.com" when the panel sits behind a CDN.
	PublicURL string `json:"public_url,omitempty"`
	// IOSAppURL and AndroidAppURL are where "open in app" pages send
	// people without the app: the App Store listing once there is one.
	IOSAppURL     string `json:"ios_app_url,omitempty"`
	AndroidAppURL string `json:"android_app_url,omitempty"`
	// TrustedProxies lists extra reverse proxies (IPs or CIDRs, comma
	// separated) whose X-Forwarded-For / X-Forwarded-Proto are believed.
	// Loopback, private addresses and Cloudflare are always trusted.
	TrustedProxies string `json:"trusted_proxies,omitempty"`
}

// ACMESettings is how a domain is proven to Let's Encrypt.
type ACMESettings struct {
	// Method: "dns" (a TXT record) or "http" (a page on port 80).
	Method string `json:"method"`
	// DNS is the account that holds the domain's records; nil: the one
	// under DDNS.
	DNS *DDNSSettings `json:"dns,omitempty"`
}

type FirewallSettings struct {
	// Backend: "auto", "nft", "iptables" or "none".
	Backend string `json:"backend"`
	// HideInternalPorts drops traffic that hits the fixed internal ports
	// directly, so only the rotating public ports are reachable.
	HideInternalPorts bool `json:"hide_internal_ports"`
}

type SingBoxSettings struct {
	Path     string `json:"path"`
	LogLevel string `json:"log_level"`
	// Manage: when true the hub starts and supervises sing-box itself.
	// When false it only writes the config and runs ReloadCommand.
	Manage        bool   `json:"manage"`
	ReloadCommand string `json:"reload_command,omitempty"`
}

type RotationSettings struct {
	Enabled bool `json:"enabled"`
	// Interval between automatic rotations.
	Interval Duration `json:"interval"`
	// Grace keeps retired ports working so clients have time to refresh.
	Grace   Duration `json:"grace"`
	PortMin int      `json:"port_min"`
	PortMax int      `json:"port_max"`
	// PortsPerProtocol is how many single public ports each TCP/UDP
	// protocol has at the same time.
	PortsPerProtocol int `json:"ports_per_protocol"`
	// HopRangeSize is the size of the UDP port-hopping range (Hysteria2).
	HopRangeSize int `json:"hop_range_size"`
	// AutoRotateOnReport rotates a protocol immediately when clients
	// report its port as blocked.
	AutoRotateOnReport bool `json:"auto_rotate_on_report"`
	// ReportThreshold distinct users must report before auto rotation.
	ReportThreshold int `json:"report_threshold"`
	// MinRotateGap prevents rotation storms triggered by reports.
	MinRotateGap Duration `json:"min_rotate_gap"`
	// BurnFor keeps a reported-blocked port out of the pool.
	BurnFor Duration `json:"burn_for"`
	// ExcludePorts are never used as public ports.
	ExcludePorts []int `json:"exclude_ports,omitempty"`
}

type ProtocolSettings struct {
	VLESS     VLESSSettings     `json:"vless_reality"`
	VMess     VMessSettings     `json:"vmess_ws"`
	SS        SSSettings        `json:"shadowsocks"`
	Hysteria2 Hysteria2Settings `json:"hysteria2"`
	WireGuard WireGuardSettings `json:"wireguard"`
	OpenVPN   OpenVPNSettings   `json:"openvpn"`
}

type VLESSSettings struct {
	Enabled bool `json:"enabled"`
	// Port is the fixed internal listen port; public ports rotate.
	Port int `json:"port"`
	// ServerName is the SNI clients present; HandshakeServer the real site
	// Reality borrows its TLS handshake from.
	ServerName      string `json:"server_name"`
	HandshakeServer string `json:"handshake_server"`
	HandshakePort   int    `json:"handshake_port"`
	Fingerprint     string `json:"fingerprint"`
}

type VMessSettings struct {
	Enabled bool   `json:"enabled"`
	Port    int    `json:"port"`
	Path    string `json:"path"`
	Host    string `json:"host,omitempty"`
}

type SSSettings struct {
	Enabled bool   `json:"enabled"`
	Port    int    `json:"port"`
	Method  string `json:"method"`
}

type Hysteria2Settings struct {
	Enabled     bool     `json:"enabled"`
	Port        int      `json:"port"`
	ServerName  string   `json:"server_name"`
	UpMbps      int      `json:"up_mbps"`
	DownMbps    int      `json:"down_mbps"`
	HopInterval Duration `json:"hop_interval"`
}

type WireGuardSettings struct {
	Enabled bool   `json:"enabled"`
	Port    int    `json:"port"`
	Subnet  string `json:"subnet"`
	MTU     int    `json:"mtu"`
	DNS     string `json:"dns"`
}

type OpenVPNSettings struct {
	Enabled bool   `json:"enabled"`
	Port    int    `json:"port"`
	Network string `json:"network"` // udp or tcp
	Subnet  string `json:"subnet"`
	DNS     string `json:"dns"`
}

type ClientSettings struct {
	// RemoteDNS is resolved through the tunnel, LocalDNS directly.
	RemoteDNS string `json:"remote_dns"`
	LocalDNS  string `json:"local_dns"`
	// BypassCN routes mainland China domains/IPs directly.
	BypassCN   bool   `json:"bypass_cn"`
	URLTestURL string `json:"urltest_url"`
	// Rule-set URLs used for the China bypass (downloaded through the proxy).
	GeositeCNURL string `json:"geosite_cn_url"`
	GeoIPCNURL   string `json:"geoip_cn_url"`
	// UpdateIntervalHours is advertised to subscription clients.
	UpdateIntervalHours int `json:"update_interval_hours"`
	// MinAppVersion and MinIOSVersion are the oldest VPN-HUB apps that may
	// connect ("3.6.1"; empty: any). iPhone has its own: the App Store
	// gets a version later than GitHub.
	MinAppVersion string `json:"min_app_version,omitempty"`
	MinIOSVersion string `json:"min_ios_version,omitempty"`
}

// User is a VPN user with credentials for every protocol.
type User struct {
	ID        string     `json:"id"`
	Name      string     `json:"name"`
	Note      string     `json:"note,omitempty"`
	Enabled   bool       `json:"enabled"`
	CreatedAt time.Time  `json:"created_at"`
	ExpiresAt *time.Time `json:"expires_at,omitempty"`

	// Token is the secret used in the subscription URL.
	Token    string `json:"token"`
	UUID     string `json:"uuid"`
	SSKey    string `json:"ss_key"`
	Password string `json:"password"` // Hysteria2 + OpenVPN

	WGPrivateKey   string `json:"wg_private_key"`
	WGPublicKey    string `json:"wg_public_key"`
	WGPresharedKey string `json:"wg_preshared_key"`
	WGAddress      string `json:"wg_address"`

	LastSeen *time.Time `json:"last_seen,omitempty"`

	// MultiHop lets the user send traffic on through an exit abroad
	// (set by the admin); HopExit is the exit the user picked.
	MultiHop bool   `json:"multi_hop,omitempty"`
	HopExit  string `json:"hop_exit,omitempty"`

	// Bytes sent (Upload) and received (Download) by the user through
	// the hub, counted from sing-box's connection statistics.
	Upload   int64 `json:"upload,omitempty"`
	Download int64 `json:"download,omitempty"`
}

// Active reports whether the user may connect at time now.
func (u *User) Active(now time.Time) bool {
	if !u.Enabled {
		return false
	}
	if u.ExpiresAt != nil && now.After(*u.ExpiresAt) {
		return false
	}
	return true
}

// PortRange is a public port (Start==End) or a hopping range.
type PortRange struct {
	Start     int        `json:"start"`
	End       int        `json:"end"`
	Since     time.Time  `json:"since"`
	ExpiresAt *time.Time `json:"expires_at,omitempty"`
}

func (r PortRange) Single() bool { return r.Start == r.End }

func (r PortRange) String() string {
	if r.Single() {
		return fmt.Sprintf("%d", r.Start)
	}
	return fmt.Sprintf("%d-%d", r.Start, r.End)
}

// PortState is the set of public ports of one protocol.
type PortState struct {
	Current     []PortRange `json:"current"`
	Retired     []PortRange `json:"retired,omitempty"`
	LastRotated time.Time   `json:"last_rotated"`
}

// ReportKind classifies what a client found blocked.
type ReportKind string

const (
	// ReportPort: one port of a protocol fails while its other ports work.
	ReportPort ReportKind = "port"
	// ReportProtocol: every port of a protocol fails while other
	// protocols work (likely DPI identification of the protocol).
	ReportProtocol ReportKind = "protocol"
	// ReportServer: nothing on the server was reachable although the
	// client's own network worked (likely an IP block). Sent late, once
	// the client can reach the hub again.
	ReportServer ReportKind = "server"
)

// Report is a client report that something appears blocked.
type Report struct {
	Time   time.Time  `json:"time"`
	UserID string     `json:"user_id"`
	Kind   ReportKind `json:"kind,omitempty"` // empty = port (older clients)
	Proto  Proto      `json:"proto,omitempty"`
	Port   int        `json:"port,omitempty"`
	IP     string     `json:"ip,omitempty"`
	// Network is the client's network type (wifi, cellular, ethernet...).
	Network string `json:"network,omitempty"`
	// Detail is a short client-side diagnosis, e.g. "tcp-connect-timeout".
	Detail string `json:"detail,omitempty"`
}

// KindOrPort returns the report kind, treating empty as ReportPort.
func (r Report) KindOrPort() ReportKind {
	if r.Kind == "" {
		return ReportPort
	}
	return r.Kind
}

// ServerKeys holds generated server-side secrets.
type ServerKeys struct {
	RealityPrivateKey string   `json:"reality_private_key"`
	RealityPublicKey  string   `json:"reality_public_key"`
	RealityShortIDs   []string `json:"reality_short_ids"`

	SSServerKey string `json:"ss_server_key"`

	Hy2ObfsPassword string `json:"hy2_obfs_password"`
	Hy2CertPEM      string `json:"hy2_cert_pem"`
	Hy2KeyPEM       string `json:"hy2_key_pem"`
	Hy2PinSHA256    string `json:"hy2_pin_sha256"`  // base64 SPKI sha256
	Hy2CertSHA256   string `json:"hy2_cert_sha256"` // hex cert sha256 (URI pinSHA256)

	WGPrivateKey string `json:"wg_private_key"`
	WGPublicKey  string `json:"wg_public_key"`

	OVPNCACertPEM     string `json:"ovpn_ca_cert_pem"`
	OVPNCAKeyPEM      string `json:"ovpn_ca_key_pem"`
	OVPNServerCertPEM string `json:"ovpn_server_cert_pem"`
	OVPNServerKeyPEM  string `json:"ovpn_server_key_pem"`
	OVPNTLSCryptKey   string `json:"ovpn_tls_crypt_key"`

	PanelCertPEM    string `json:"panel_cert_pem"`
	PanelKeyPEM     string `json:"panel_key_pem"`
	PanelCertSHA256 string `json:"panel_cert_sha256"`
	PanelPinSHA256  string `json:"panel_pin_sha256"` // base64 SPKI sha256 (curl --pinnedpubkey)
}

// State is everything the hub persists besides Settings (state.json).
type State struct {
	Version       int                  `json:"version"`
	AdminUser     string               `json:"admin_user"`
	AdminPassHash string               `json:"admin_pass_hash"`
	SessionSecret string               `json:"session_secret"`
	Keys          ServerKeys           `json:"keys"`
	Users         []*User              `json:"users"`
	Ports         map[Proto]*PortState `json:"ports"`
	NextRotation  time.Time            `json:"next_rotation"`
	// Burned maps "tcp/12345" to the time the port may be reused.
	Burned  map[string]time.Time `json:"burned,omitempty"`
	Reports []Report             `json:"reports,omitempty"`

	// Admin passkeys (WebAuthn). With PasskeyRequired, signing in needs
	// the password and then one of them.
	AdminWebAuthnID string     `json:"admin_webauthn_id,omitempty"`
	Passkeys        []*Passkey `json:"passkeys,omitempty"`
	PasskeyRequired bool       `json:"passkey_required,omitempty"`

	// Multi Hop exits (NordVPN, Surfshark, WireGuard files).
	Hop *HopState `json:"hop,omitempty"`
}

// Passkey is one registered admin passkey.
type Passkey struct {
	ID       string     `json:"id"` // credential id, base64url
	Name     string     `json:"name"`
	RPID     string     `json:"rp_id"` // the domain it was made for
	Created  time.Time  `json:"created"`
	LastUsed *time.Time `json:"last_used,omitempty"`
	// Credential is the library's credential record (public key, counter).
	Credential json.RawMessage `json:"credential"`
}
