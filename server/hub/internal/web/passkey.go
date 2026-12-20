package web

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/go-webauthn/webauthn/protocol"
	"github.com/go-webauthn/webauthn/webauthn"
	qrcode "github.com/skip2/go-qrcode"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// Admin passkeys (WebAuthn) as a second sign-in step, and one-time codes
// that move a sign-in into the app.
//
// Browsers only offer passkeys on a secure origin with a domain name, so
// the feature needs the panel on a domain with a real certificate
// (panel.tls acme or file, or an https public_url such as a CDN).
//
// The apps cannot use passkeys of an arbitrary self-hosted domain
// natively, so they open passkey.html in the system browser, which
// returns to vpnhub://admin-auth?code=… once the passkey is checked.

const (
	ticketTTL   = 5 * time.Minute  // password accepted, passkey pending
	pairTTL     = 10 * time.Minute // "add to app" link
	authCodeTTL = 2 * time.Minute  // passkey checked in the browser, for the app
	browserTTL  = 10 * time.Minute // the app's browser page managing passkeys
)

// pending is an in-memory sign-in step. Lost on restart, which only means
// starting over.
type pending struct {
	kind string // "ticket", "pair", "auth" or "reg"
	user string
	app  bool
	exp  time.Time
	sess *webauthn.SessionData
	done bool   // ticket: passkey checked, waiting for the app
	ref  string // ticket <-> its "auth" code, so either ends both
}

type pendingStore struct {
	mu sync.Mutex
	m  map[string]*pending
}

func (p *pendingStore) put(kind, user string, app bool, ttl time.Duration) string {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.m == nil {
		p.m = map[string]*pending{}
	}
	now := time.Now()
	for k, v := range p.m {
		if now.After(v.exp) {
			delete(p.m, k)
		}
	}
	id := core.RandomString(32)
	p.m[id] = &pending{kind: kind, user: user, app: app, exp: now.Add(ttl)}
	return id
}

// get returns a live entry of one of kinds.
func (p *pendingStore) get(id string, kinds ...string) *pending {
	p.mu.Lock()
	defer p.mu.Unlock()
	v := p.m[id]
	if v == nil || time.Now().After(v.exp) {
		return nil
	}
	for _, k := range kinds {
		if v.kind == k {
			return v
		}
	}
	return nil
}

// take removes and returns a live entry of one of kinds.
func (p *pendingStore) take(id string, kinds ...string) *pending {
	v := p.get(id, kinds...)
	if v != nil {
		p.mu.Lock()
		delete(p.m, id)
		p.mu.Unlock()
	}
	return v
}

func (s *Server) newTicket(user string, app bool) string {
	return s.pend.put("ticket", user, app, ticketTTL)
}

// ---- relying party ----

// rp is where passkeys work for the current settings.
type rp struct {
	ID      string   // the domain
	Origins []string // the panel's origins on it
	Reason  string   // why not, when ID is empty
}

func isDomain(h string) bool {
	return h != "" && net.ParseIP(h) == nil && strings.Contains(h, ".")
}

func origin(scheme, host, port string) string {
	if port == "" || (scheme == "https" && port == "443") || (scheme == "http" && port == "80") {
		return scheme + "://" + host
	}
	return scheme + "://" + net.JoinHostPort(host, port)
}

// relyingParty decides whether passkeys can be used, and for which domain.
func relyingParty(set core.Settings) rp {
	var out rp
	add := func(o string) {
		for _, x := range out.Origins {
			if x == o {
				return
			}
		}
		out.Origins = append(out.Origins, o)
	}
	_, listenPort, _ := net.SplitHostPort(set.Panel.Listen)
	if d := strings.ToLower(set.Panel.Domain); isDomain(d) && (set.Panel.TLS == "acme" || set.Panel.TLS == "file") {
		out.ID = d
		add(origin("https", d, listenPort))
	}
	if u, err := url.Parse(set.Panel.PublicURL); err == nil && set.Panel.PublicURL != "" {
		h := strings.ToLower(u.Hostname())
		switch {
		case u.Scheme == "https" && isDomain(h) && (out.ID == "" || out.ID == h):
			out.ID = h
			add(origin("https", h, u.Port()))
		case h == "localhost" && out.ID == "":
			// Browsers treat http://localhost as secure (development, tests).
			out.ID = h
			add(origin(u.Scheme, h, u.Port()))
		}
	}
	if out.ID == "" {
		out.Reason = "需要網域和有效憑證：先在 DDNS 設定網域，再把面板 TLS 設為 Let's Encrypt（acme）或自己的憑證"
	}
	return out
}

func (s *Server) webAuthn(set core.Settings) (*webauthn.WebAuthn, rp, error) {
	p := relyingParty(set)
	if p.ID == "" {
		return nil, p, errors.New(p.Reason)
	}
	name := set.Name
	if name == "" {
		name = "VPN-HUB"
	}
	wa, err := webauthn.New(&webauthn.Config{RPID: p.ID, RPDisplayName: name, RPOrigins: p.Origins})
	return wa, p, err
}

// adminUser is the admin account as the WebAuthn library sees it, with
// the passkeys made for rpID.
type adminUser struct {
	id    []byte
	name  string
	creds []webauthn.Credential
}

func (u *adminUser) WebAuthnID() []byte                         { return u.id }
func (u *adminUser) WebAuthnName() string                       { return u.name }
func (u *adminUser) WebAuthnDisplayName() string                { return u.name }
func (u *adminUser) WebAuthnCredentials() []webauthn.Credential { return u.creds }

func usablePasskeys(st *core.State, rpID string) []*core.Passkey {
	var out []*core.Passkey
	for _, p := range st.Passkeys {
		if p.RPID == rpID {
			out = append(out, p)
		}
	}
	return out
}

func (s *Server) loadAdmin(rpID string) *adminUser {
	var u adminUser
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		u.id, _ = base64.RawURLEncoding.DecodeString(st.AdminWebAuthnID)
		u.name = st.AdminUser
		for _, p := range usablePasskeys(st, rpID) {
			var c webauthn.Credential
			if json.Unmarshal(p.Credential, &c) == nil {
				u.creds = append(u.creds, c)
			}
		}
	})
	return &u
}

// passkeyNeeded: required, and a passkey exists for the current domain.
// Moving the panel to another domain (or off one) leaves only the
// password, since the old passkeys cannot work there; the panel warns.
func (s *Server) passkeyNeeded() bool {
	set := s.settings()
	p := relyingParty(set)
	var need bool
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		need = st.PasskeyRequired && p.ID != "" && len(usablePasskeys(st, p.ID)) > 0
	})
	return need
}

// ---- sign-in, second step (no session yet) ----

func (s *Server) handlePasskeyLoginBegin(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Ticket string `json:"ticket"`
	}
	if !decode(w, r, &req) {
		return
	}
	t := s.pend.get(req.Ticket, "ticket")
	if t == nil {
		writeErr(w, http.StatusUnauthorized, errors.New("sign-in expired, enter the password again"))
		return
	}
	wa, p, err := s.webAuthn(s.settings())
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	opts, sess, err := wa.BeginLogin(s.loadAdmin(p.ID), webauthn.WithUserVerification(protocol.VerificationPreferred))
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	s.pend.mu.Lock()
	t.sess = sess
	s.pend.mu.Unlock()
	writeJSON(w, http.StatusOK, opts)
}

func (s *Server) handlePasskeyLoginFinish(w http.ResponseWriter, r *http.Request) {
	ip := s.clientIP(r)
	if s.limited(ip) {
		writeErr(w, http.StatusTooManyRequests, errors.New("too many attempts, try later"))
		return
	}
	var req struct {
		Ticket     string          `json:"ticket"`
		Credential json.RawMessage `json:"credential"`
	}
	if !decode(w, r, &req) {
		return
	}
	t := s.pend.get(req.Ticket, "ticket")
	if t == nil || t.sess == nil || t.done {
		writeErr(w, http.StatusUnauthorized, errors.New("sign-in expired, enter the password again"))
		return
	}
	wa, p, err := s.webAuthn(s.settings())
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	parsed, err := protocol.ParseCredentialRequestResponseBytes(req.Credential)
	if err != nil {
		s.recordFail(ip)
		writeErr(w, http.StatusBadRequest, errors.New("passkey response not understood"))
		return
	}
	cred, err := wa.ValidateLogin(s.loadAdmin(p.ID), *t.sess, parsed)
	if err != nil {
		s.recordFail(ip)
		writeErr(w, http.StatusUnauthorized, errors.New("passkey not accepted"))
		return
	}
	s.savePasskeyUse(cred)
	if t.app {
		// The app gets the sign-in either way: the page returns this code
		// through vpnhub://admin-auth, and the app, which holds the
		// ticket, also asks /api/login/poll.
		code := s.pend.put("auth", t.user, true, authCodeTTL)
		s.pend.mu.Lock()
		t.done, t.ref, t.exp = true, code, time.Now().Add(authCodeTTL)
		s.pend.m[code].ref = req.Ticket
		s.pend.mu.Unlock()
		writeJSON(w, http.StatusOK, map[string]string{"code": code})
		return
	}
	s.pend.take(req.Ticket, "ticket")
	s.signIn(w, r, t.user, false)
}

func (s *Server) savePasskeyUse(cred *webauthn.Credential) {
	id := base64.RawURLEncoding.EncodeToString(cred.ID)
	raw, _ := json.Marshal(cred)
	now := time.Now().UTC()
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		for _, p := range st.Passkeys {
			if p.ID == id {
				p.Credential = raw // sign counter, flags
				p.LastUsed = &now
			}
		}
		return nil
	})
}

// handleCodeLogin turns a one-time code into an app sign-in: an "add to
// app" code from the panel (then the passkey, if required) or the code
// the browser page returns after the passkey.
func (s *Server) handleCodeLogin(w http.ResponseWriter, r *http.Request) {
	ip := s.clientIP(r)
	if s.limited(ip) {
		writeErr(w, http.StatusTooManyRequests, errors.New("too many attempts, try later"))
		return
	}
	var req struct {
		Code string `json:"code"`
	}
	if !decode(w, r, &req) {
		return
	}
	c := s.pend.take(req.Code, "pair", "auth")
	if c != nil && c.ref != "" {
		s.pend.take(c.ref, "ticket")
	}
	if c == nil {
		s.recordFail(ip)
		writeErr(w, http.StatusUnauthorized, errors.New("link expired, make a new one in the panel"))
		return
	}
	if c.kind == "pair" && s.passkeyNeeded() {
		s.secondStep(w, c.user, true)
		return
	}
	s.signIn(w, r, c.user, true)
}

// handlePasskeyPoll: the app waiting on its ticket while the browser does
// the passkey step. {"pending": true} until then.
func (s *Server) handlePasskeyPoll(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Ticket string `json:"ticket"`
	}
	if !decode(w, r, &req) {
		return
	}
	t := s.pend.get(req.Ticket, "ticket")
	if t == nil || !t.app {
		writeErr(w, http.StatusUnauthorized, errors.New("sign-in expired, enter the password again"))
		return
	}
	if !t.done {
		writeJSON(w, http.StatusOK, map[string]bool{"pending": true})
		return
	}
	s.pend.take(req.Ticket, "ticket")
	s.pend.take(t.ref, "auth")
	s.signIn(w, r, t.user, true)
}

// ---- managing passkeys (signed in) ----

type passkeyView struct {
	ID       string     `json:"id"`
	Name     string     `json:"name"`
	RPID     string     `json:"rp_id"`
	Created  time.Time  `json:"created"`
	LastUsed *time.Time `json:"last_used,omitempty"`
	Usable   bool       `json:"usable"`
}

func (s *Server) handlePasskeys(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	p := relyingParty(set)
	out := map[string]any{"eligible": p.ID != "", "reason": p.Reason, "rp_id": p.ID}
	list := []passkeyView{}
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		out["required"] = st.PasskeyRequired
		for _, k := range st.Passkeys {
			list = append(list, passkeyView{ID: k.ID, Name: k.Name, RPID: k.RPID, Created: k.Created, LastUsed: k.LastUsed, Usable: p.ID != "" && k.RPID == p.ID})
		}
	})
	out["passkeys"] = list
	out["active"] = s.passkeyNeeded()
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) handlePasskeyRegisterBegin(w http.ResponseWriter, r *http.Request) {
	wa, p, err := s.webAuthn(s.settings())
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	// A stable random user handle, so a phone keeps one passkey per panel.
	var user string
	err = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if st.AdminWebAuthnID == "" {
			st.AdminWebAuthnID = base64.RawURLEncoding.EncodeToString(core.RandomBytes(32))
		}
		user = st.AdminUser
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err)
		return
	}
	u := s.loadAdmin(p.ID)
	var exclude []protocol.CredentialDescriptor
	for _, c := range u.creds {
		exclude = append(exclude, c.Descriptor())
	}
	opts, sess, err := wa.BeginRegistration(u,
		webauthn.WithResidentKeyRequirement(protocol.ResidentKeyRequirementPreferred),
		webauthn.WithExclusions(exclude),
		webauthn.WithAuthenticatorSelection(protocol.AuthenticatorSelection{
			ResidentKey:      protocol.ResidentKeyRequirementPreferred,
			UserVerification: protocol.VerificationPreferred,
		}),
	)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	id := s.pend.put("reg", user, false, ticketTTL)
	s.pend.mu.Lock()
	s.pend.m[id].sess = sess
	s.pend.mu.Unlock()
	writeJSON(w, http.StatusOK, map[string]any{"session": id, "options": opts})
}

func (s *Server) handlePasskeyRegisterFinish(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Session    string          `json:"session"`
		Name       string          `json:"name"`
		Credential json.RawMessage `json:"credential"`
	}
	if !decode(w, r, &req) {
		return
	}
	reg := s.pend.take(req.Session, "reg")
	if reg == nil || reg.sess == nil {
		writeErr(w, http.StatusBadRequest, errors.New("passkey setup expired, try again"))
		return
	}
	wa, p, err := s.webAuthn(s.settings())
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	parsed, err := protocol.ParseCredentialCreationResponseBytes(req.Credential)
	if err != nil {
		writeErr(w, http.StatusBadRequest, errors.New("passkey response not understood"))
		return
	}
	cred, err := wa.CreateCredential(s.loadAdmin(p.ID), *reg.sess, parsed)
	if err != nil {
		writeErr(w, http.StatusBadRequest, errors.New("passkey not accepted: "+err.Error()))
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		name = "通行密鑰"
	}
	if len([]rune(name)) > 40 {
		name = string([]rune(name)[:40])
	}
	raw, _ := json.Marshal(cred)
	k := &core.Passkey{ID: base64.RawURLEncoding.EncodeToString(cred.ID), Name: name, RPID: p.ID, Created: time.Now().UTC(), Credential: raw}
	err = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if len(st.Passkeys) >= 20 {
			return errors.New("too many passkeys, delete one first")
		}
		st.Passkeys = append(st.Passkeys, k)
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, passkeyView{ID: k.ID, Name: k.Name, RPID: k.RPID, Created: k.Created, Usable: true})
}

func (s *Server) handlePasskeyDelete(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	found := false
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		keep := st.Passkeys[:0]
		for _, p := range st.Passkeys {
			if p.ID == id {
				found = true
				continue
			}
			keep = append(keep, p)
		}
		st.Passkeys = keep
		if len(keep) == 0 {
			st.PasskeyRequired = false
		}
		return nil
	})
	if !found {
		writeErr(w, http.StatusNotFound, errors.New("passkey not found"))
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

// handlePasskeyRequired turns the passkey step on or off. Turning it on
// ends every other sign-in (they were made with the password alone); the
// caller gets a new token.
func (s *Server) handlePasskeyRequired(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Required bool `json:"required"`
	}
	if !decode(w, r, &req) {
		return
	}
	p := relyingParty(s.settings())
	tok, _ := requestToken(r)
	caller, signedIn := s.validSession(tok) // before the secret changes
	err := s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if req.Required {
			if p.ID == "" {
				return errors.New(p.Reason)
			}
			if len(usablePasskeys(st, p.ID)) == 0 {
				return errors.New("add a passkey first")
			}
			if !st.PasskeyRequired {
				st.SessionSecret = core.RandomString(48)
			}
		}
		st.PasskeyRequired = req.Required
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	out := map[string]any{"ok": true, "required": req.Required}
	if req.Required && signedIn {
		// Keep this caller signed in: its token was signed with the old secret.
		var user string
		s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { user = st.AdminUser })
		app := caller.app
		exp := time.Now().Add(12 * time.Hour)
		if app {
			exp = time.Now().Add(appSessionDays * 24 * time.Hour)
		}
		t := s.sessionToken(user, exp, app)
		if app {
			w.Header().Set("X-VH-Token", t)
			w.Header().Set("X-VH-Expires", exp.UTC().Format(time.RFC3339))
		} else {
			set := s.settings()
			http.SetCookie(w, &http.Cookie{
				Name: cookieName, Value: t, Path: set.Panel.Path, Expires: exp,
				HttpOnly: true, SameSite: http.SameSiteStrictMode, Secure: s.secureRequest(r),
			})
		}
		out["token"], out["expires"] = t, exp
	}
	writeJSON(w, http.StatusOK, out)
}

// PanelURL is the panel's own address, e.g. https://example.com:8443/x7Kp2q.
func PanelURL(set core.Settings) string {
	return BaseURL(set) + strings.TrimRight(set.Panel.Path, "/")
}

// handleAppLink makes a one-time "add this panel to the app" link.
func (s *Server) handleAppLink(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	var user, fp, pin string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		user = st.AdminUser
		if set.Panel.TLS == "self-signed" || set.Panel.TLS == "" {
			fp, pin = st.Keys.PanelCertSHA256, st.Keys.PanelPinSHA256
		}
	})
	code := s.pend.put("pair", user, true, pairTTL)
	q := url.Values{}
	q.Set("u", PanelURL(set))
	q.Set("c", code)
	q.Set("n", set.Name)
	if fp != "" {
		q.Set("fp", fp)
		q.Set("pin", pin)
	}
	link := "vpnhub://admin?" + q.Encode()
	open := OpenURL(set, link)
	// A self-signed panel's page would show a certificate warning first,
	// so its code holds the app link (the app's scanner, or the camera
	// with the app installed).
	qr := open
	if fp != "" {
		qr = link
	}
	png, _ := qrcode.Encode(qr, qrcode.Medium, 360)
	writeJSON(w, http.StatusOK, map[string]any{
		"link":     link,
		"open_url": open,
		"qr":       "data:image/png;base64," + base64.StdEncoding.EncodeToString(png),
		"expires":  time.Now().Add(pairTTL),
	})
}

// handlePasskeyBrowser gives the app a page to add a passkey in the
// system browser, signed in for a few minutes.
func (s *Server) handlePasskeyBrowser(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	if p := relyingParty(set); p.ID == "" {
		writeErr(w, http.StatusBadRequest, errors.New(p.Reason))
		return
	}
	var user string
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) { user = st.AdminUser })
	tok := s.sessionToken(user, time.Now().Add(browserTTL), false)
	writeJSON(w, http.StatusOK, map[string]string{
		"url": passkeyPage(set) + "#do=register&t=" + url.QueryEscape(tok) + "&cb=" + url.QueryEscape("vpnhub://admin-auth"),
	})
}

// passkeyPage is passkey.html on the passkey domain: the panel may have
// been opened by IP, where the browser offers no passkey.
func passkeyPage(set core.Settings) string {
	p := relyingParty(set)
	if len(p.Origins) == 0 {
		return PanelURL(set) + "/passkey.html"
	}
	return p.Origins[0] + strings.TrimRight(set.Panel.Path, "/") + "/passkey.html"
}

// secondStep answers a correct password (or pairing code) when a passkey
// is required: the ticket and the page that finishes the sign-in.
func (s *Server) secondStep(w http.ResponseWriter, user string, app bool) {
	t := s.newTicket(user, app)
	u := passkeyPage(s.settings()) + "#do=login&ticket=" + url.QueryEscape(t)
	if app {
		u += "&cb=" + url.QueryEscape("vpnhub://admin-auth")
	}
	writeJSON(w, http.StatusOK, map[string]any{"passkey_required": true, "ticket": t, "passkey_url": u})
}
