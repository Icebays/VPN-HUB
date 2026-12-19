// Package web serves the admin panel, its JSON API and the per-user
// subscription endpoints.
package web

import (
	"context"
	"crypto/tls"
	"embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/acme/autocert"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
	"github.com/icebays/vpn-hub/server/hub/internal/update"
)

//go:embed static
var staticFS embed.FS

// Server is the HTTP front end.
type Server struct {
	Hub     *hub.Hub
	Version string
	Updater *update.Updater
	DDNS    *ddns.Updater
	Geo     *geo.Detector

	limMu sync.Mutex
	fails map[string]*failure
}

type failure struct {
	n     int
	until time.Time
}

func (s *Server) settings() core.Settings {
	var out core.Settings
	s.Hub.Store.Read(func(set *core.Settings, _ *core.State) { out = *set })
	return out
}

// Handler builds the HTTP handler.
func (s *Server) Handler() http.Handler {
	set := s.settings()
	base := strings.TrimRight(set.Panel.Path, "/")
	mux := http.NewServeMux()

	// Subscription endpoints (token authenticated).
	// no-store everywhere: a CDN must never cache per-user secrets.
	mux.Handle("GET /s/{token}", noCache(http.HandlerFunc(s.handleSub)))
	mux.Handle("GET /s/{token}/info", noCache(http.HandlerFunc(s.handleSubInfo)))
	mux.Handle("GET /s/{token}/wireguard.conf", noCache(http.HandlerFunc(s.handleSubWG)))
	mux.Handle("GET /s/{token}/openvpn.ovpn", noCache(http.HandlerFunc(s.handleSubOVPN)))
	mux.Handle("POST /s/{token}/report", noCache(http.HandlerFunc(s.handleSubReport)))

	// Admin API.
	api := http.NewServeMux()
	api.HandleFunc("POST /api/login", s.handleLogin)
	api.HandleFunc("POST /api/logout", s.handleLogout)
	s.registerAPI(api, s.auth)

	sub, _ := fs.Sub(staticFS, "static")
	files := http.FileServer(http.FS(sub))
	mux.Handle(base+"/api/", http.StripPrefix(base, noCache(api)))
	mux.Handle(base+"/", http.StripPrefix(base, noCache(files)))
	mux.HandleFunc("GET "+base, func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, base+"/", http.StatusFound)
	})
	// Anything else looks like an ordinary web server's 404.
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Server", "nginx")
		http.Error(w, "404 Not Found", http.StatusNotFound)
	})
	return securityHeaders(mux)
}

// registerAPI adds the authenticated admin routes, wrapped by wrap.
func (s *Server) registerAPI(api *http.ServeMux, wrap func(http.HandlerFunc) http.HandlerFunc) {
	api.HandleFunc("GET /api/status", wrap(s.handleStatus))
	api.HandleFunc("GET /api/users", wrap(s.handleUsers))
	api.HandleFunc("POST /api/users", wrap(s.handleUserAdd))
	api.HandleFunc("PATCH /api/users/{id}", wrap(s.handleUserPatch))
	api.HandleFunc("DELETE /api/users/{id}", wrap(s.handleUserDelete))
	api.HandleFunc("POST /api/users/{id}/reset", wrap(s.handleUserReset))
	api.HandleFunc("GET /api/users/{id}/links", wrap(s.handleUserLinks))
	api.HandleFunc("GET /api/users/{id}/qr", wrap(s.handleUserQR))
	api.HandleFunc("POST /api/rotate", wrap(s.handleRotate))
	api.HandleFunc("GET /api/settings", wrap(s.handleSettingsGet))
	api.HandleFunc("PUT /api/settings", wrap(s.handleSettingsPut))
	api.HandleFunc("POST /api/password", wrap(s.handlePassword))
	api.HandleFunc("POST /api/admin-password", wrap(s.handleAdminPasswordReset))
	api.HandleFunc("GET /api/reports", wrap(s.handleReports))
	api.HandleFunc("GET /api/update", wrap(s.handleUpdateGet))
	api.HandleFunc("POST /api/update/check", wrap(s.handleUpdateCheck))
	api.HandleFunc("POST /api/update/apply", wrap(s.handleUpdateApply))
	api.HandleFunc("GET /api/ddns", wrap(s.handleDDNSGet))
	api.HandleFunc("GET /api/location", wrap(s.handleLocationGet))
	api.HandleFunc("POST /api/ddns/update", wrap(s.handleDDNSUpdate))
}

// ControlSocketPath is where the local CLI reaches a running server.
func ControlSocketPath(dir string) string { return filepath.Join(dir, "control.sock") }

// ServeControl serves the admin API without authentication on a unix
// socket (protected by filesystem permissions) for the local CLI.
func (s *Server) ServeControl(ctx context.Context) error {
	path := ControlSocketPath(s.Hub.Store.Dir())
	_ = os.Remove(path)
	ln, err := net.Listen("unix", path)
	if err != nil {
		return err
	}
	_ = os.Chmod(path, 0o600)
	api := http.NewServeMux()
	s.registerAPI(api, func(h http.HandlerFunc) http.HandlerFunc { return h })
	srv := &http.Server{Handler: api, ReadHeaderTimeout: 10 * time.Second}
	go func() {
		<-ctx.Done()
		_ = srv.Close()
		_ = os.Remove(path)
	}()
	if err := srv.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

func noCache(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		h.ServeHTTP(w, r)
	})
}

func securityHeaders(h http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("X-Frame-Options", "DENY")
		h.ServeHTTP(w, r)
	})
}

// ListenAndServe serves until ctx is cancelled.
func (s *Server) ListenAndServe(ctx context.Context) error {
	set := s.settings()
	srv := &http.Server{
		Addr:              set.Panel.Listen,
		Handler:           s.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       2 * time.Minute,
		ErrorLog:          log.New(discard{}, "", 0), // TLS probes are noise
	}
	go func() {
		<-ctx.Done()
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(c)
	}()

	// TLS modes share the port with plain HTTP from trusted proxies
	// (Cloudflare "Flexible", nginx proxy_pass http://...).
	serveTLS := func(certFile, keyFile string) error {
		ln, err := net.Listen("tcp", srv.Addr)
		if err != nil {
			return err
		}
		split := newSplitListener(ln)
		plain := &http.Server{
			Handler:           s.plainHandler(srv.Handler),
			ReadHeaderTimeout: srv.ReadHeaderTimeout,
			IdleTimeout:       srv.IdleTimeout,
			ErrorLog:          srv.ErrorLog,
		}
		go func() { _ = plain.Serve(split.plain) }()
		go func() {
			<-ctx.Done()
			_ = plain.Close()
			_ = split.Close()
		}()
		return srv.ServeTLS(split.tls, certFile, keyFile)
	}

	var err error
	switch set.Panel.TLS {
	case "off", "none", "":
		log.Printf("panel: http://%s%s/", hostForLog(set), set.Panel.Path)
		err = srv.ListenAndServe()
	case "file":
		log.Printf("panel: https://%s%s/", hostForLog(set), set.Panel.Path)
		err = serveTLS(set.Panel.CertFile, set.Panel.KeyFile)
	case "acme":
		if set.Panel.Domain == "" {
			return errors.New("panel.tls=acme requires panel.domain")
		}
		m := &autocert.Manager{
			Prompt:     autocert.AcceptTOS,
			HostPolicy: autocert.HostWhitelist(set.Panel.Domain),
			Cache:      autocert.DirCache(filepath.Join(s.Hub.Store.Dir(), "acme")),
			Email:      set.Panel.ACMEEmail,
		}
		go func() {
			h := &http.Server{Addr: ":80", Handler: m.HTTPHandler(nil), ReadHeaderTimeout: 10 * time.Second}
			if err := h.ListenAndServe(); err != nil {
				log.Printf("acme http-01 listener: %v", err)
			}
		}()
		srv.TLSConfig = m.TLSConfig()
		log.Printf("panel: https://%s%s/", set.Panel.Domain, set.Panel.Path)
		err = serveTLS("", "")
	default: // self-signed
		var keys core.ServerKeys
		s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { keys = st.Keys })
		cert, cerr := tls.X509KeyPair([]byte(keys.PanelCertPEM), []byte(keys.PanelKeyPEM))
		if cerr != nil {
			return cerr
		}
		srv.TLSConfig = &tls.Config{Certificates: []tls.Certificate{cert}, MinVersion: tls.VersionTLS12}
		log.Printf("panel: https://%s%s/ (self-signed, sha256 %s)", hostForLog(set), set.Panel.Path, keys.PanelCertSHA256)
		err = serveTLS("", "")
	}
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}

type discard struct{}

func (discard) Write(p []byte) (int, error) { return len(p), nil }

func hostForLog(set core.Settings) string {
	_, port, _ := net.SplitHostPort(set.Panel.Listen)
	h := set.PublicHost
	if set.Panel.Domain != "" {
		h = set.Panel.Domain
	}
	return net.JoinHostPort(h, port)
}

// BaseURL is the externally reachable base URL of the panel/subscriptions.
func BaseURL(set core.Settings) string {
	if set.Panel.PublicURL != "" {
		return strings.TrimRight(set.Panel.PublicURL, "/")
	}
	scheme := "https"
	if set.Panel.TLS == "off" || set.Panel.TLS == "none" {
		scheme = "http"
	}
	return scheme + "://" + hostForLog(set)
}

// ---- helpers ----

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, code int, err error) {
	writeJSON(w, code, map[string]string{"error": err.Error()})
}

// ---- auth ----

const cookieName = "vh_session"

// appSessionDays is how long an app sign-in lasts.
const appSessionDays = 90

func (s *Server) sessionToken(user string, exp time.Time) string {
	var secret string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { secret = st.SessionSecret + st.AdminPassHash })
	payload := user + "|" + strconv.FormatInt(exp.Unix(), 10)
	return base64.RawURLEncoding.EncodeToString([]byte(payload)) + "." + core.HMACHex(secret, payload)
}

func (s *Server) validSession(tok string) bool {
	parts := strings.SplitN(tok, ".", 2)
	if len(parts) != 2 {
		return false
	}
	raw, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return false
	}
	f := strings.SplitN(string(raw), "|", 2)
	if len(f) != 2 {
		return false
	}
	exp, err := strconv.ParseInt(f[1], 10, 64)
	if err != nil || time.Now().Unix() > exp {
		return false
	}
	var secret, admin string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		secret, admin = st.SessionSecret+st.AdminPassHash, st.AdminUser
	})
	if f[0] != admin {
		return false
	}
	return core.HMACHex(secret, string(raw)) == parts[1]
}

func (s *Server) auth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		tok := ""
		if c, err := r.Cookie(cookieName); err == nil {
			tok = c.Value
		}
		if h := r.Header.Get("Authorization"); strings.HasPrefix(h, "Bearer ") {
			tok = strings.TrimPrefix(h, "Bearer ")
		}
		if !s.validSession(tok) {
			writeErr(w, http.StatusUnauthorized, errors.New("unauthorized"))
			return
		}
		// CSRF: state-changing cookie requests must be same-origin JSON.
		if r.Method != http.MethodGet && r.Header.Get("Authorization") == "" &&
			!strings.HasPrefix(r.Header.Get("Content-Type"), "application/json") {
			writeErr(w, http.StatusBadRequest, errors.New("content-type must be application/json"))
			return
		}
		next(w, r)
	}
}

func (s *Server) limited(ip string) bool {
	s.limMu.Lock()
	defer s.limMu.Unlock()
	f := s.fails[ip]
	return f != nil && time.Now().Before(f.until)
}

func (s *Server) recordFail(ip string) {
	s.limMu.Lock()
	defer s.limMu.Unlock()
	if s.fails == nil {
		s.fails = map[string]*failure{}
	}
	f := s.fails[ip]
	if f == nil {
		f = &failure{}
		s.fails[ip] = f
	}
	f.n++
	if f.n >= 5 {
		f.until = time.Now().Add(time.Duration(f.n-4) * time.Minute)
	}
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	ip := s.clientIP(r)
	if s.limited(ip) {
		writeErr(w, http.StatusTooManyRequests, errors.New("too many attempts, try later"))
		return
	}
	var req struct {
		Username, Password string
		// App: a sign-in from the VPN-HUB app, which keeps the token
		// (never the password) and so gets a longer one. Changing the
		// admin password ends it, like any session.
		App bool
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	var user, hash string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { user, hash = st.AdminUser, st.AdminPassHash })
	if req.Username != user || !core.CheckPassword(hash, req.Password) {
		s.recordFail(ip)
		writeErr(w, http.StatusUnauthorized, errors.New("wrong username or password"))
		return
	}
	s.limMu.Lock()
	delete(s.fails, ip)
	s.limMu.Unlock()
	exp := time.Now().Add(12 * time.Hour)
	if req.App {
		exp = time.Now().Add(appSessionDays * 24 * time.Hour)
	}
	tok := s.sessionToken(user, exp)
	set := s.settings()
	http.SetCookie(w, &http.Cookie{
		Name: cookieName, Value: tok, Path: set.Panel.Path, Expires: exp,
		HttpOnly: true, SameSite: http.SameSiteStrictMode, Secure: s.secureRequest(r),
	})
	writeJSON(w, http.StatusOK, map[string]any{"token": tok, "expires": exp})
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	http.SetCookie(w, &http.Cookie{Name: cookieName, Value: "", Path: set.Panel.Path, MaxAge: -1})
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}
