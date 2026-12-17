package web

import (
	"bufio"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"sync"
	"time"
)

// Running the panel behind a CDN (Cloudflare) or a reverse proxy (nginx,
// Caddy, a Cloudflare Tunnel) changes three things the panel relies on:
//
//   - every request arrives from the proxy's address, so the login rate
//     limit has to use the forwarded client address instead, or one
//     visitor's typos lock everybody out;
//   - TLS may end at the proxy, so whether the browser is on https (and the
//     session cookie can be Secure) comes from X-Forwarded-Proto;
//   - Cloudflare's "Flexible" mode speaks plain HTTP to the origin, even to
//     a port that serves HTTPS.
//
// Forwarded headers are believed only from trusted proxies: loopback and
// private addresses, Cloudflare's published ranges, and any addresses the
// admin adds in panel.trusted_proxies.

var cloudflareRanges = []string{
	"173.245.48.0/20", "103.21.244.0/22", "103.22.200.0/22", "103.31.4.0/22",
	"141.101.64.0/18", "108.162.192.0/18", "190.93.240.0/20", "188.114.96.0/20",
	"197.234.240.0/22", "198.41.128.0/17", "162.158.0.0/15", "104.16.0.0/13",
	"104.24.0.0/14", "172.64.0.0/13", "131.0.72.0/22",
	"2400:cb00::/32", "2606:4700::/32", "2803:f800::/32", "2405:b500::/32",
	"2405:8100::/32", "2a06:98c0::/29", "2c0f:f248::/32",
}

var (
	cfOnce     sync.Once
	cfPrefixes []netip.Prefix
)

// parsePrefixes reads a comma or space separated list of IPs and CIDRs.
func parsePrefixes(list string) []netip.Prefix {
	var out []netip.Prefix
	for _, f := range strings.FieldsFunc(list, func(r rune) bool { return r == ',' || r == ' ' || r == '\n' }) {
		if p, err := netip.ParsePrefix(f); err == nil {
			out = append(out, p.Masked())
		} else if a, err := netip.ParseAddr(f); err == nil {
			out = append(out, netip.PrefixFrom(a, a.BitLen()))
		}
	}
	return out
}

func (s *Server) trustedProxy(a netip.Addr) bool {
	a = a.Unmap()
	if a.IsLoopback() || a.IsPrivate() {
		return true
	}
	cfOnce.Do(func() { cfPrefixes = parsePrefixes(strings.Join(cloudflareRanges, ",")) })
	for _, p := range cfPrefixes {
		if p.Contains(a) {
			return true
		}
	}
	for _, p := range parsePrefixes(s.settings().Panel.TrustedProxies) {
		if p.Contains(a) {
			return true
		}
	}
	return false
}

func remoteAddr(r *http.Request) netip.Addr {
	if ap, err := netip.ParseAddrPort(r.RemoteAddr); err == nil {
		return ap.Addr().Unmap()
	}
	a, _ := netip.ParseAddr(r.RemoteAddr)
	return a.Unmap()
}

// clientIP is the visitor's address: the TCP peer, or what a trusted proxy
// says it forwarded for.
func (s *Server) clientIP(r *http.Request) string {
	peer := remoteAddr(r)
	if !peer.IsValid() || !s.trustedProxy(peer) {
		return peer.String()
	}
	for _, h := range []string{"CF-Connecting-IP", "True-Client-IP", "X-Real-IP"} {
		if a, err := netip.ParseAddr(strings.TrimSpace(r.Header.Get(h))); err == nil {
			return a.Unmap().String()
		}
	}
	// X-Forwarded-For: walk from the right past our own proxies.
	if xff := r.Header.Values("X-Forwarded-For"); len(xff) > 0 {
		hops := strings.Split(strings.Join(xff, ","), ",")
		for i := len(hops) - 1; i >= 0; i-- {
			a, err := netip.ParseAddr(strings.TrimSpace(hops[i]))
			if err != nil {
				break
			}
			if i == 0 || !s.trustedProxy(a) {
				return a.Unmap().String()
			}
		}
	}
	return peer.String()
}

// secureRequest reports whether the browser reached us over https.
func (s *Server) secureRequest(r *http.Request) bool {
	if r.TLS != nil {
		return true
	}
	peer := remoteAddr(r)
	if !peer.IsValid() || !s.trustedProxy(peer) {
		return false
	}
	if strings.EqualFold(strings.TrimSpace(strings.Split(r.Header.Get("X-Forwarded-Proto"), ",")[0]), "https") {
		return true
	}
	return strings.Contains(r.Header.Get("CF-Visitor"), `"https"`)
}

// ---- one port, both HTTP and HTTPS ----

// splitListener sorts accepted connections by their first byte: TLS
// handshakes go to the TLS server, plain HTTP (Cloudflare Flexible, a
// proxy speaking http to an https port) to a second server.
type splitListener struct {
	ln         net.Listener
	tls, plain *chanListener
	closeOnce  sync.Once
}

type chanListener struct {
	addr net.Addr
	ch   chan net.Conn
	done chan struct{}
}

func (c *chanListener) Accept() (net.Conn, error) {
	select {
	case conn := <-c.ch:
		return conn, nil
	case <-c.done:
		return nil, net.ErrClosed
	}
}
func (c *chanListener) Close() error   { return nil }
func (c *chanListener) Addr() net.Addr { return c.addr }

func newSplitListener(ln net.Listener) *splitListener {
	done := make(chan struct{})
	l := &splitListener{
		ln:    ln,
		tls:   &chanListener{addr: ln.Addr(), ch: make(chan net.Conn), done: done},
		plain: &chanListener{addr: ln.Addr(), ch: make(chan net.Conn), done: done},
	}
	go func() {
		defer l.Close()
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go l.route(c)
		}
	}()
	return l
}

func (l *splitListener) route(c net.Conn) {
	pc, tls, err := sniffTLS(c)
	if err != nil {
		_ = c.Close()
		return
	}
	dst := l.plain
	if tls {
		dst = l.tls
	}
	select {
	case dst.ch <- pc:
	case <-dst.done:
		_ = c.Close()
	}
}

func (l *splitListener) Close() error {
	l.closeOnce.Do(func() { close(l.tls.done) })
	return l.ln.Close()
}

// peekConn is a conn whose first bytes were already read for sniffing.
type peekConn struct {
	net.Conn
	r *bufio.Reader
}

func (c *peekConn) Read(p []byte) (int, error) { return c.r.Read(p) }

// sniffTLS peeks at the first byte: a TLS ClientHello starts with 0x16.
func sniffTLS(c net.Conn) (net.Conn, bool, error) {
	_ = c.SetReadDeadline(time.Now().Add(10 * time.Second))
	br := bufio.NewReader(c)
	b, err := br.Peek(1)
	_ = c.SetReadDeadline(time.Time{})
	if err != nil {
		return nil, false, err
	}
	return &peekConn{Conn: c, r: br}, b[0] == 0x16, nil
}

// plainHandler serves plain-HTTP requests that arrive on the HTTPS port:
// from a trusted proxy they are served normally, anyone else is sent to
// the https URL so passwords never cross the network in the clear.
func (s *Server) plainHandler(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if peer := remoteAddr(r); peer.IsValid() && s.trustedProxy(peer) {
			next.ServeHTTP(w, r)
			return
		}
		http.Redirect(w, r, "https://"+r.Host+r.URL.RequestURI(), http.StatusPermanentRedirect)
	})
}
