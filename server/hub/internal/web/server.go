// Package web serves the admin panel, its JSON API and the per-user
// subscription endpoints.
package web

import (
	"context"
	"crypto/hmac"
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
	"sync/atomic"
	"time"

	"golang.org/x/crypto/acme/autocert"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/hop"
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
	Hop     *hop.Manager

	limMu sync.Mutex
	fails map[string]*failure
	pend  pendingStore

	routers routerWatch
	passing passing

	started  atomic.Pointer[core.PanelSettings] // what the listener started with
	selfMu   sync.Mutex
	selfPEM  string
	selfCert *tls.Certificate
	acme     acmeRun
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
	mux.Handle("GET /s/{token}/android.apk", noCache(http.HandlerFunc(s.handleAndroidApp)))
	mux.Handle("GET /s/{token}/get/{file}", noCache(http.HandlerFunc(s.handleSubFile)))
	mux.Handle("GET /s/{token}/router.sh", noCache(http.HandlerFunc(s.handleRouterScript)))
	mux.Handle("POST /s/{token}/report", noCache(http.HandlerFunc(s.handleSubReport)))
	mux.Handle("POST /s/{token}/router", noCache(http.HandlerFunc(s.handleSubRouter)))
	mux.Handle("GET /s/{token}/hop", noCache(http.HandlerFunc(s.handleSubHopGet)))
	mux.Handle("PUT /s/{token}/hop", noCache(http.HandlerFunc(s.handleSubHopSet)))
	mux.Handle("GET /s/open", noCache(http.HandlerFunc(s.handleOpenPage)))
	mux.Handle("GET /s/{token}/open", noCache(http.HandlerFunc(s.handleSubOpen)))

	// Admin API.
	api := http.NewServeMux()
	api.HandleFunc("POST /api/login", s.handleLogin)
	api.HandleFunc("POST /api/logout", s.handleLogout)
	api.HandleFunc("POST /api/login/passkey/begin", s.handlePasskeyLoginBegin)
	api.HandleFunc("POST /api/login/passkey/finish", s.handlePasskeyLoginFinish)
	api.HandleFunc("POST /api/login/code", s.handleCodeLogin)
	api.HandleFunc("POST /api/login/poll", s.handlePasskeyPoll)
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
	api.HandleFunc("GET /api/tls", wrap(s.handleTLSGet))
	api.HandleFunc("PUT /api/tls", wrap(s.handleTLSPut))
	api.HandleFunc("DELETE /api/tls", wrap(s.handleTLSDelete))
	api.HandleFunc("POST /api/tls/acme", wrap(s.handleACME))
	api.HandleFunc("POST /api/password", wrap(s.handlePassword))
	api.HandleFunc("POST /api/admin-password", wrap(s.handleAdminPasswordReset))
	api.HandleFunc("GET /api/reports", wrap(s.handleReports))
	api.HandleFunc("GET /api/update", wrap(s.handleUpdateGet))
	api.HandleFunc("POST /api/update/check", wrap(s.handleUpdateCheck))
	api.HandleFunc("POST /api/update/apply", wrap(s.handleUpdateApply))
	api.HandleFunc("GET /api/ddns", wrap(s.handleDDNSGet))
	api.HandleFunc("GET /api/location", wrap(s.handleLocationGet))
	api.HandleFunc("POST /api/ddns/update", wrap(s.handleDDNSUpdate))
	api.HandleFunc("GET /api/passkeys", wrap(s.handlePasskeys))
	api.HandleFunc("POST /api/passkeys/begin", wrap(s.handlePasskeyRegisterBegin))
	api.HandleFunc("POST /api/passkeys/finish", wrap(s.handlePasskeyRegisterFinish))
	api.HandleFunc("DELETE /api/passkeys/{id}", wrap(s.handlePasskeyDelete))
	api.HandleFunc("PUT /api/passkeys/required", wrap(s.handlePasskeyRequired))
	api.HandleFunc("POST /api/passkeys/browser", wrap(s.handlePasskeyBrowser))
	api.HandleFunc("POST /api/app-link", wrap(s.handleAppLink))
	api.HandleFunc("GET /api/hop", wrap(s.handleHopGet))
	api.HandleFunc("PUT /api/hop/nordvpn", wrap(s.handleHopNord))
	api.HandleFunc("PUT /api/hop/surfshark", wrap(s.handleHopSurfshark))
	api.HandleFunc("DELETE /api/hop/{provider}", wrap(s.handleHopProviderDelete))
	api.HandleFunc("POST /api/hop/wireguard", wrap(s.handleHopWGAdd))
	api.HandleFunc("DELETE /api/hop/wireguard/{id}", wrap(s.handleHopWGDelete))
	api.HandleFunc("POST /api/hop/refresh", wrap(s.handleHopRefresh))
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
	started := set.Panel
	s.started.Store(&started)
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
	serveTLS := func() error {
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
		return srv.ServeTLS(split.tls, "", "")
	}

	var err error
	switch set.Panel.TLS {
	case "off", "none", "":
		log.Printf("panel: http://%s%s/", hostForLog(set), set.Panel.Path)
		err = srv.ListenAndServe()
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
		srv.TLSConfig.GetCertificate = func(h *tls.ClientHelloInfo) (*tls.Certificate, error) {
			if s.settings().Panel.TLS != "acme" { // changed in the panel since
				return s.panelCertificate(h)
			}
			return m.GetCertificate(h)
		}
		log.Printf("panel: https://%s%s/", set.Panel.Domain, set.Panel.Path)
		err = serveTLS()
	default: // "self-signed" or "file": switched while running
		srv.TLSConfig = &tls.Config{GetCertificate: s.panelCertificate, MinVersion: tls.VersionTLS12}
		var keys core.ServerKeys
		s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { keys = st.Keys })
		log.Printf("panel: https://%s%s/ (self-signed, sha256 %s)", hostForLog(set), set.Panel.Path, keys.PanelCertSHA256)
		if set.Panel.TLS == "file" {
			if c, cerr := loadOwnCert(set); cerr != nil {
				log.Printf("panel: own certificate not used: %v", cerr)
			} else {
				log.Printf("panel: own certificate for %s, valid until %s", strings.Join(certNames(c.leaf), ", "), c.leaf.NotAfter.Format("2006-01-02"))
			}
		}
		err = serveTLS()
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

// sessionToken signs "user|unix expiry|kind": kind "a" is an app token
// (renewed while in use), "w" a browser session.
func (s *Server) sessionToken(user string, exp time.Time, app bool) string {
	var secret string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { secret = st.SessionSecret + st.AdminPassHash })
	kind := "w"
	if app {
		kind = "a"
	}
	payload := user + "|" + strconv.FormatInt(exp.Unix(), 10) + "|" + kind
	return base64.RawURLEncoding.EncodeToString([]byte(payload)) + "." + core.HMACHex(secret, payload)
}

// session is a valid sign-in token's contents.
type session struct {
	exp time.Time
	app bool
}

func (s *Server) validSession(tok string) (session, bool) {
	parts := strings.SplitN(tok, ".", 2)
	if len(parts) != 2 {
		return session{}, false
	}
	raw, err := base64.RawURLEncoding.DecodeString(parts[0])
	if err != nil {
		return session{}, false
	}
	f := strings.Split(string(raw), "|")
	if len(f) != 2 && len(f) != 3 {
		return session{}, false
	}
	exp, err := strconv.ParseInt(f[1], 10, 64)
	if err != nil || time.Now().Unix() > exp {
		return session{}, false
	}
	var secret, admin string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		secret, admin = st.SessionSecret+st.AdminPassHash, st.AdminUser
	})
	if f[0] != admin || !hmac.Equal([]byte(core.HMACHex(secret, string(raw))), []byte(parts[1])) {
		return session{}, false
	}
	se := session{exp: time.Unix(exp, 0)}
	if len(f) == 3 {
		se.app = f[2] == "a"
	} else {
		// Tokens from before the kind field: only app ones lasted longer.
		se.app = time.Until(se.exp) > 13*time.Hour
	}
	return se, true
}

// requestToken is the token a request carries: the app's bearer token,
// else the panel's cookie.
func requestToken(r *http.Request) (tok string, bearer bool) {
	if h := r.Header.Get("Authorization"); strings.HasPrefix(h, "Bearer ") {
		return strings.TrimPrefix(h, "Bearer "), true
	}
	if c, err := r.Cookie(cookieName); err == nil {
		return c.Value, false
	}
	return "", false
}

// renewAfter: an app token older than this is replaced, so an app in use
// stays signed in.
const renewAfter = 24 * time.Hour

func (s *Server) auth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		tok, bearer := requestToken(r)
		se, ok := s.validSession(tok)
		if !ok {
			writeErr(w, http.StatusUnauthorized, errors.New("unauthorized"))
			return
		}
		// CSRF: state-changing cookie requests must be same-origin JSON.
		if r.Method != http.MethodGet && !bearer &&
			!strings.HasPrefix(r.Header.Get("Content-Type"), "application/json") {
			writeErr(w, http.StatusBadRequest, errors.New("content-type must be application/json"))
			return
		}
		if bearer && se.app && time.Until(se.exp) < appSessionDays*24*time.Hour-renewAfter {
			s.renewHeaders(w)
		}
		next(w, r)
	}
}

// renewHeaders hands the app a fresh token; it keeps the newest it sees.
func (s *Server) renewHeaders(w http.ResponseWriter) {
	var user string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { user = st.AdminUser })
	exp := time.Now().Add(appSessionDays * 24 * time.Hour)
	w.Header().Set("X-VH-Token", s.sessionToken(user, exp, true))
	w.Header().Set("X-VH-Expires", exp.UTC().Format(time.RFC3339))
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
	if s.passkeyNeeded() {
		// Second step: the page (or the app, through the browser) signs
		// with a passkey against this ticket.
		s.secondStep(w, user, req.App)
		return
	}
	s.signIn(w, r, user, req.App)
}

// signIn sets the panel cookie and returns the token.
func (s *Server) signIn(w http.ResponseWriter, r *http.Request, user string, app bool) {
	exp := time.Now().Add(12 * time.Hour)
	if app {
		exp = time.Now().Add(appSessionDays * 24 * time.Hour)
	}
	tok := s.sessionToken(user, exp, app)
	set := s.settings()
	if !app {
		http.SetCookie(w, &http.Cookie{
			Name: cookieName, Value: tok, Path: set.Panel.Path, Expires: exp,
			HttpOnly: true, SameSite: http.SameSiteStrictMode, Secure: s.secureRequest(r),
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{"token": tok, "expires": exp, "user": user})
}

func (s *Server) handleLogout(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	http.SetCookie(w, &http.Cookie{Name: cookieName, Value: "", Path: set.Panel.Path, MaxAge: -1})
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}
