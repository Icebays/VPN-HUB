package core

import (
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/hmac"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/hex"
	"encoding/pem"
	"fmt"
	"math/big"
	"net"
	"strings"
	"time"
)

const alnum = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"

// RandomString returns an unambiguous random alphanumeric string.
func RandomString(n int) string {
	b := make([]byte, n)
	max := big.NewInt(int64(len(alnum)))
	for i := range b {
		v, err := rand.Int(rand.Reader, max)
		if err != nil {
			panic(err)
		}
		b[i] = alnum[v.Int64()]
	}
	return string(b)
}

// RandomBytes returns n cryptographically random bytes.
func RandomBytes(n int) []byte {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return b
}

// NewUUID returns a random RFC 4122 v4 UUID.
func NewUUID() string {
	b := RandomBytes(16)
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%x-%x-%x-%x-%x", b[0:4], b[4:6], b[6:8], b[8:10], b[10:16])
}

// X25519Pair generates a Curve25519 key pair, returning raw 32-byte keys.
func X25519Pair() (priv, pub []byte) {
	k, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		panic(err)
	}
	return k.Bytes(), k.PublicKey().Bytes()
}

// WireGuardKeyPair returns base64 (std) encoded WireGuard keys.
func WireGuardKeyPair() (priv, pub string) {
	a, b := X25519Pair()
	return base64.StdEncoding.EncodeToString(a), base64.StdEncoding.EncodeToString(b)
}

// WireGuardPublicKey derives the public key of a base64 private key.
func WireGuardPublicKey(priv string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(priv)
	if err != nil {
		return "", err
	}
	k, err := ecdh.X25519().NewPrivateKey(raw)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(k.PublicKey().Bytes()), nil
}

// RealityKeyPair returns base64 raw-url encoded keys as used by Reality.
func RealityKeyPair() (priv, pub string) {
	a, b := X25519Pair()
	return base64.RawURLEncoding.EncodeToString(a), base64.RawURLEncoding.EncodeToString(b)
}

// SSKey returns a base64 key of the size required by a Shadowsocks 2022 method.
func SSKey(method string) string {
	n := 32
	if strings.Contains(method, "aes-128") {
		n = 16
	}
	return base64.StdEncoding.EncodeToString(RandomBytes(n))
}

// HashPassword returns a PBKDF2-SHA256 password hash.
func HashPassword(pw string) string {
	salt := RandomBytes(16)
	const iter = 210000
	key, err := pbkdf2.Key(sha256.New, pw, salt, iter, 32)
	if err != nil {
		panic(err)
	}
	return fmt.Sprintf("pbkdf2-sha256$%d$%s$%s", iter,
		base64.RawStdEncoding.EncodeToString(salt), base64.RawStdEncoding.EncodeToString(key))
}

// CheckPassword verifies pw against a HashPassword hash.
func CheckPassword(hash, pw string) bool {
	parts := strings.Split(hash, "$")
	if len(parts) != 4 || parts[0] != "pbkdf2-sha256" {
		return false
	}
	var iter int
	if _, err := fmt.Sscanf(parts[1], "%d", &iter); err != nil || iter < 1000 {
		return false
	}
	salt, err1 := base64.RawStdEncoding.DecodeString(parts[2])
	want, err2 := base64.RawStdEncoding.DecodeString(parts[3])
	if err1 != nil || err2 != nil {
		return false
	}
	got, err := pbkdf2.Key(sha256.New, pw, salt, iter, len(want))
	if err != nil {
		return false
	}
	return subtle.ConstantTimeCompare(got, want) == 1
}

// HMACHex returns hex(HMAC-SHA256(key, msg)).
func HMACHex(key, msg string) string {
	m := hmac.New(sha256.New, []byte(key))
	m.Write([]byte(msg))
	return hex.EncodeToString(m.Sum(nil))
}

// OpenVPNStaticKey returns a 2048-bit key in OpenVPN static key V1 format,
// usable for tls-crypt / tls-auth.
func OpenVPNStaticKey() string {
	h := hex.EncodeToString(RandomBytes(256))
	var sb strings.Builder
	sb.WriteString("-----BEGIN OpenVPN Static key V1-----\n")
	for i := 0; i < len(h); i += 32 {
		sb.WriteString(h[i : i+32])
		sb.WriteByte('\n')
	}
	sb.WriteString("-----END OpenVPN Static key V1-----\n")
	return sb.String()
}

func newSerial() *big.Int {
	s, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 126))
	if err != nil {
		panic(err)
	}
	return s
}

func encodeKey(k *ecdsa.PrivateKey) string {
	der, err := x509.MarshalPKCS8PrivateKey(k)
	if err != nil {
		panic(err)
	}
	return string(pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der}))
}

func encodeCert(der []byte) string {
	return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
}

// CertPair is a PEM certificate and key.
type CertPair struct{ CertPEM, KeyPEM string }

// NewCA creates a self-signed ECDSA P-256 CA valid for 20 years.
func NewCA(cn string) (CertPair, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return CertPair{}, err
	}
	now := time.Now().Add(-time.Hour)
	tpl := &x509.Certificate{
		SerialNumber:          newSerial(),
		Subject:               pkix.Name{CommonName: cn},
		NotBefore:             now,
		NotAfter:              now.AddDate(20, 0, 0),
		KeyUsage:              x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		BasicConstraintsValid: true,
		IsCA:                  true,
		MaxPathLenZero:        true,
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, tpl, &key.PublicKey, key)
	if err != nil {
		return CertPair{}, err
	}
	return CertPair{encodeCert(der), encodeKey(key)}, nil
}

func parsePair(p CertPair) (*x509.Certificate, any, error) {
	cb, _ := pem.Decode([]byte(p.CertPEM))
	kb, _ := pem.Decode([]byte(p.KeyPEM))
	if cb == nil || kb == nil {
		return nil, nil, fmt.Errorf("invalid PEM")
	}
	cert, err := x509.ParseCertificate(cb.Bytes)
	if err != nil {
		return nil, nil, err
	}
	key, err := x509.ParsePKCS8PrivateKey(kb.Bytes)
	if err != nil {
		return nil, nil, err
	}
	return cert, key, nil
}

// NewServerCert issues a TLS server certificate. If ca is nil the
// certificate is self-signed. hosts may contain DNS names and IPs.
func NewServerCert(ca *CertPair, cn string, hosts []string, years int) (CertPair, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return CertPair{}, err
	}
	now := time.Now().Add(-time.Hour)
	tpl := &x509.Certificate{
		SerialNumber: newSerial(),
		Subject:      pkix.Name{CommonName: cn},
		NotBefore:    now,
		NotAfter:     now.AddDate(years, 0, 0),
		KeyUsage:     x509.KeyUsageDigitalSignature | x509.KeyUsageKeyAgreement,
		ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	for _, h := range hosts {
		if h == "" {
			continue
		}
		if ip := net.ParseIP(h); ip != nil {
			tpl.IPAddresses = append(tpl.IPAddresses, ip)
		} else {
			tpl.DNSNames = append(tpl.DNSNames, h)
		}
	}
	parent, signer := tpl, any(key)
	if ca != nil {
		caCert, caKey, err := parsePair(*ca)
		if err != nil {
			return CertPair{}, err
		}
		parent, signer = caCert, caKey
	}
	der, err := x509.CreateCertificate(rand.Reader, tpl, parent, &key.PublicKey, signer)
	if err != nil {
		return CertPair{}, err
	}
	return CertPair{encodeCert(der), encodeKey(key)}, nil
}

// CertFingerprints returns base64 SHA-256 of the SubjectPublicKeyInfo and the
// hex SHA-256 of the whole certificate.
func CertFingerprints(certPEM string) (spkiB64, certHex string, err error) {
	b, _ := pem.Decode([]byte(certPEM))
	if b == nil {
		return "", "", fmt.Errorf("invalid certificate PEM")
	}
	c, err := x509.ParseCertificate(b.Bytes)
	if err != nil {
		return "", "", err
	}
	s := sha256.Sum256(c.RawSubjectPublicKeyInfo)
	d := sha256.Sum256(c.Raw)
	return base64.StdEncoding.EncodeToString(s[:]), hex.EncodeToString(d[:]), nil
}

// GenerateServerKeys creates all server-side secrets for a fresh install.
func GenerateServerKeys(s *Settings) (ServerKeys, error) {
	var k ServerKeys
	k.RealityPrivateKey, k.RealityPublicKey = RealityKeyPair()
	k.RealityShortIDs = []string{hex.EncodeToString(RandomBytes(8)), hex.EncodeToString(RandomBytes(4))}
	k.SSServerKey = SSKey(s.Protocols.SS.Method)
	k.Hy2ObfsPassword = RandomString(24)
	k.WGPrivateKey, k.WGPublicKey = WireGuardKeyPair()
	k.OVPNTLSCryptKey = OpenVPNStaticKey()

	if err := k.RegenerateHy2Cert(s); err != nil {
		return k, err
	}
	ca, err := NewCA("VPN-HUB OpenVPN CA")
	if err != nil {
		return k, err
	}
	k.OVPNCACertPEM, k.OVPNCAKeyPEM = ca.CertPEM, ca.KeyPEM
	srv, err := NewServerCert(&ca, "vpnhub-server", []string{"vpnhub-server"}, 10)
	if err != nil {
		return k, err
	}
	k.OVPNServerCertPEM, k.OVPNServerKeyPEM = srv.CertPEM, srv.KeyPEM
	if err := k.RegeneratePanelCert(s); err != nil {
		return k, err
	}
	return k, nil
}

// RegenerateHy2Cert issues a new self-signed Hysteria2 certificate.
func (k *ServerKeys) RegenerateHy2Cert(s *Settings) error {
	c, err := NewServerCert(nil, s.Protocols.Hysteria2.ServerName, []string{s.Protocols.Hysteria2.ServerName}, 10)
	if err != nil {
		return err
	}
	k.Hy2CertPEM, k.Hy2KeyPEM = c.CertPEM, c.KeyPEM
	k.Hy2PinSHA256, k.Hy2CertSHA256, err = CertFingerprints(c.CertPEM)
	return err
}

// RegeneratePanelCert issues a new self-signed panel certificate.
func (k *ServerKeys) RegeneratePanelCert(s *Settings) error {
	c, err := NewServerCert(nil, "vpnhub", []string{s.PublicHost, s.Panel.Domain}, 10)
	if err != nil {
		return err
	}
	k.PanelCertPEM, k.PanelKeyPEM = c.CertPEM, c.KeyPEM
	k.PanelPinSHA256, k.PanelCertSHA256, err = CertFingerprints(c.CertPEM)
	return err
}
