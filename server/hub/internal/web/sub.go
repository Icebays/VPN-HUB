package web

import (
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/update"
)

// userByToken resolves an active user. Unknown tokens get a plain 404 so
// the endpoint does not reveal anything.
func (s *Server) userByToken(w http.ResponseWriter, r *http.Request) (*core.User, bool) {
	tok := r.PathValue("token")
	var u *core.User
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		for _, x := range st.Users {
			if x.Token == tok {
				cp := *x
				u = &cp
			}
		}
	})
	if u == nil || len(tok) < 16 || !u.Active(time.Now()) {
		w.Header().Set("Server", "nginx")
		http.Error(w, "404 Not Found", http.StatusNotFound)
		return nil, false
	}
	go s.Hub.Touch(u.ID)
	return u, true
}

func subHeaders(w http.ResponseWriter, set core.Settings, u *core.User, filename string) {
	exp := int64(0)
	if u.ExpiresAt != nil {
		exp = u.ExpiresAt.Unix()
	}
	w.Header().Set("Subscription-Userinfo", fmt.Sprintf("upload=0; download=0; total=0; expire=%d", exp))
	w.Header().Set("Profile-Update-Interval", fmt.Sprintf("%d", max(1, set.Client.UpdateIntervalHours)))
	w.Header().Set("Profile-Title", "base64:"+base64.StdEncoding.EncodeToString([]byte(set.Name)))
	w.Header().Set("Content-Disposition", "attachment; filename*=UTF-8''"+url.PathEscape(filename))
	w.Header().Set("Cache-Control", "no-store")
}

// detectFormat picks a subscription format from ?format= or the User-Agent.
func detectFormat(r *http.Request) string {
	if f := r.URL.Query().Get("format"); f != "" {
		return f
	}
	ua := strings.ToLower(r.UserAgent())
	switch {
	case strings.Contains(ua, "clash"), strings.Contains(ua, "mihomo"), strings.Contains(ua, "stash"):
		return "clash"
	case strings.Contains(ua, "sing-box"), strings.Contains(ua, "sfa"), strings.Contains(ua, "sfi"),
		strings.Contains(ua, "sfm"), strings.Contains(ua, "hiddify"), strings.Contains(ua, "vpnhub"):
		return "singbox"
	}
	return "v2ray"
}

func (s *Server) handleSub(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	q := r.URL.Query()
	set := s.settings()
	if text := s.tooOld(r, set, u); text != "" {
		writeErr(w, http.StatusForbidden, errors.New(text))
		return
	}
	var body []byte
	var ctype, fname string
	var err error
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		switch detectFormat(r) {
		case "clash":
			body, err = gen.ClashConfig(set, st, u)
			ctype, fname = "text/yaml; charset=utf-8", set.Name+".yaml"
		case "singbox", "sing-box", "json":
			o := gen.ClientOptions{
				Mode:           q.Get("mode"),
				Platform:       q.Get("platform"),
				ClashAPI:       q.Get("clash_api") == "1",
				ClashAPISecret: q.Get("secret"),
				NoIPv6:         q.Get("ipv6") == "0",
			}
			if v := q.Get("bypass"); v != "" {
				b := v == "1" || v == "true"
				o.BypassCN = &b
			}
			if p := q.Get("port"); p != "" {
				fmt.Sscanf(p, "%d", &o.MixedPort)
			}
			body, err = gen.ClientConfig(set, st, u, o)
			ctype, fname = "application/json; charset=utf-8", set.Name+".json"
		case "uri", "plain":
			body = []byte(mustDecode(gen.V2RaySubscription(set, st, u)))
			ctype, fname = "text/plain; charset=utf-8", set.Name+".txt"
		default:
			body = []byte(gen.V2RaySubscription(set, st, u))
			ctype, fname = "text/plain; charset=utf-8", set.Name+".txt"
		}
	})
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err)
		return
	}
	subHeaders(w, set, u, fname)
	w.Header().Set("Content-Type", ctype)
	_, _ = w.Write(body)
}

func mustDecode(b64 string) string {
	b, _ := base64.StdEncoding.DecodeString(b64)
	return string(b)
}

// appInfo tells the app about its own updates: the newest version, the
// oldest that may connect, and where to get it. IOS is empty until the
// admin set the App Store address.
type appInfo struct {
	Latest  string `json:"latest,omitempty"`
	Min     string `json:"min,omitempty"`
	MinIOS  string `json:"min_ios,omitempty"`
	IOS     string `json:"ios,omitempty"`
	Android string `json:"android,omitempty"`
	Desktop string `json:"desktop,omitempty"`
	// Direct: the hub itself hands on the Android app, at android.apk
	// beside this.
	Direct bool `json:"direct,omitempty"`
}

// oldAppAgent is what the apps up to 3.6.0 call themselves, whatever
// their version. Later ones say theirs and stop by themselves, with time
// left to download the update.
const oldAppAgent = "vpnhub-app/1.0"

// fixedKey is the first Android app signed with the project's own key.
// Each one before had a key of its own, and Android installs no update
// over an app with another key: the old app has to go first.
const fixedKey = "3.6.2"

// replaceURL is the page that explains this, and adds the subscription
// again afterwards.
func replaceURL(set core.Settings, token string) string { return ShareURL(set, token) + "?old=1" }

// tooOld is what such an old app gets to show instead of a profile, when
// the admin asks for a newer one. Empty: go on.
func (s *Server) tooOld(r *http.Request, set core.Settings, u *core.User) string {
	if r.UserAgent() != oldAppAgent {
		return ""
	}
	min, where := set.Client.MinAppVersion, releasesURL
	switch r.URL.Query().Get("platform") {
	case "ios":
		min, where = set.Client.MinIOSVersion, set.Panel.IOSAppURL
	case "android":
		if where = set.Panel.AndroidAppURL; where == "" {
			where = replaceURL(set, u.Token) // GitHub may be out of reach, too
		}
	}
	if !update.Older("3.6.0", min) {
		return ""
	}
	return strings.TrimSpace(fmt.Sprintf("這個 App 版本太舊，不能連接。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。請更新到 %s 或以上。 %s", min, where))
}

func (s *Server) newestApp() string {
	if s.Updater == nil {
		return ""
	}
	return s.Updater.Newest()
}

// handleSubInfo returns machine-readable state for the VPN-HUB app.
func (s *Server) handleSubInfo(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	type nodeView struct {
		gen.Node
		Name string `json:"name"`
	}
	var out struct {
		Name         string     `json:"name"`
		User         string     `json:"user"`
		ExpiresAt    *time.Time `json:"expires_at,omitempty"`
		NextRotation time.Time  `json:"next_rotation"`
		ServerTime   time.Time  `json:"server_time"`
		UpdateHours  int        `json:"update_interval_hours"`
		Nodes        []nodeView `json:"nodes"`
		WireGuard    bool       `json:"wireguard"`
		OpenVPN      bool       `json:"openvpn"`
		// Location puts the server on the app's map.
		Location *geo.Location `json:"location,omitempty"`
		// Hop is the user's Multi Hop state, when the admin allows it.
		Hop *userHop `json:"hop,omitempty"`
		App appInfo  `json:"app"`
	}
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		out.Name, out.User, out.ExpiresAt = set.Name, u.Name, u.ExpiresAt
		out.NextRotation, out.ServerTime = st.NextRotation, time.Now()
		out.UpdateHours = set.Client.UpdateIntervalHours
		out.App = appInfo{
			Min: set.Client.MinAppVersion, MinIOS: set.Client.MinIOSVersion,
			IOS: set.Panel.IOSAppURL, Android: set.Panel.AndroidAppURL, Desktop: releasesURL,
		}
		out.App.Direct = s.passesApp(*set)
		if update.Older(strings.TrimPrefix(r.UserAgent(), "vpnhub-app/"), fixedKey) {
			out.App.Direct = false
			if out.App.Android == "" {
				out.App.Android = replaceURL(*set, u.Token)
			}
		}
		if out.App.Android == "" {
			out.App.Android = releasesURL
		}
		// The page there hands on the desktop apps; a browser would warn
		// of a certificate of our own making, though.
		if fp, _ := linkPin(*set, st); s.Updater != nil && fp == "" && strings.HasPrefix(BaseURL(*set), "https:") {
			out.App.Desktop = ShareURL(*set, u.Token)
		}
		out.WireGuard, out.OpenVPN = set.Protocols.WireGuard.Enabled, set.Protocols.OpenVPN.Enabled
		for _, n := range gen.Nodes(set, st) {
			out.Nodes = append(out.Nodes, nodeView{n, n.Tag})
		}
		if l := geo.Resolve(set.Location, s.Geo.Current()); l.Known() {
			out.Location = &geo.Location{Country: l.Country, Colo: l.Colo, Source: l.Source}
		}
	})
	out.App.Latest = s.newestApp()
	if h := s.userHop(u, false); h.Enabled {
		out.Hop = &h
	}
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) handleSubWG(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var body string
	var err error
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) { body, err = gen.WireGuardConf(set, st, u) })
	if err != nil {
		writeErr(w, http.StatusNotFound, err)
		return
	}
	subHeaders(w, s.settings(), u, "vpnhub-"+u.Name+".conf")
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	_, _ = w.Write([]byte(body))
}

func (s *Server) handleSubOVPN(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var body string
	var err error
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) { body, err = gen.OpenVPNConf(set, st, u) })
	if err != nil {
		writeErr(w, http.StatusNotFound, err)
		return
	}
	subHeaders(w, s.settings(), u, "vpnhub-"+u.Name+".ovpn")
	w.Header().Set("Content-Type", "application/x-openvpn-profile")
	_, _ = w.Write([]byte(body))
}

// handleSubReport lets a client report that a node's port seems blocked.
func (s *Server) handleSubReport(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var req struct {
		Kind    core.ReportKind `json:"kind"`
		Proto   core.Proto      `json:"proto"`
		Port    int             `json:"port"`
		Network string          `json:"network"`
		Detail  string          `json:"detail"`
	}
	if !decode(w, r, &req) {
		return
	}
	rep := core.Report{Kind: req.Kind, Proto: req.Proto, Port: req.Port, IP: s.clientIP(r),
		Network: clip(req.Network, 32), Detail: clip(req.Detail, 120)}
	switch rep.KindOrPort() {
	case core.ReportPort:
		if req.Proto == "" || req.Port <= 0 {
			writeErr(w, http.StatusBadRequest, errors.New("proto and port are required"))
			return
		}
	case core.ReportProtocol:
		if req.Proto == "" {
			writeErr(w, http.StatusBadRequest, errors.New("proto is required"))
			return
		}
	}
	res, err := s.Hub.ReportBlocked(u, rep)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true, "accepted": res.Accepted, "rotated": res.Rotated})
}

func clip(s string, n int) string {
	if len(s) > n {
		return s[:n]
	}
	return s
}
