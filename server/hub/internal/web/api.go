package web

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"time"

	qrcode "github.com/skip2/go-qrcode"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
	"github.com/icebays/vpn-hub/server/hub/internal/update"
)

// ---- status ----

type protoStatus struct {
	Proto       core.Proto       `json:"proto"`
	Name        string           `json:"name"`
	Enabled     bool             `json:"enabled"`
	Internal    int              `json:"internal_port"`
	L4          []string         `json:"l4"`
	Hop         bool             `json:"hop"`
	Current     []core.PortRange `json:"current"`
	Retired     []core.PortRange `json:"retired"`
	LastRotated time.Time        `json:"last_rotated"`
}

func (s *Server) handleStatus(w http.ResponseWriter, r *http.Request) {
	var out struct {
		Version       string                `json:"version"`
		Name          string                `json:"name"`
		PublicHost    string                `json:"public_host"`
		BaseURL       string                `json:"base_url"`
		PanelURL      string                `json:"panel_url"`
		Firewall      string                `json:"firewall"`
		FirewallError string                `json:"firewall_error,omitempty"`
		DirectMode    bool                  `json:"direct_mode"`
		SingBox       any                   `json:"sing_box"`
		Rotation      core.RotationSettings `json:"rotation"`
		NextRotation  time.Time             `json:"next_rotation"`
		Users         int                   `json:"users"`
		ActiveUsers   int                   `json:"active_users"`
		Protocols     []protoStatus         `json:"protocols"`
		Health        core.Health           `json:"health"`
		CertExpires   *time.Time            `json:"cert_expires,omitempty"` // the admin's own certificate
		CertError     string                `json:"cert_error,omitempty"`
		ServerTime    time.Time             `json:"server_time"`
	}
	now := time.Now()
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		out.Name, out.PublicHost, out.BaseURL = set.Name, set.PublicHost, BaseURL(*set)
		out.PanelURL = out.BaseURL + strings.TrimRight(set.Panel.Path, "/") + "/"
		out.DirectMode = set.DirectMode()
		out.Rotation, out.NextRotation = set.Rotation, st.NextRotation
		out.Users, out.ActiveUsers = len(st.Users), len(core.ActiveUsers(st, now))
		for _, pi := range set.Protos() {
			ps := protoStatus{Proto: pi.Proto, Name: pi.Proto.DisplayName(), Enabled: pi.Enabled, Internal: pi.Internal, L4: pi.L4, Hop: pi.Hop}
			if p := st.Ports[pi.Proto]; p != nil {
				ps.Current, ps.Retired, ps.LastRotated = p.Current, p.Retired, p.LastRotated
			}
			out.Protocols = append(out.Protocols, ps)
		}
		out.Health = core.ComputeHealth(st, now)
	})
	if set := s.settings(); set.Panel.TLS == "file" {
		if c, err := loadOwnCert(set); err != nil {
			out.CertError = err.Error()
		} else {
			out.CertExpires = &c.leaf.NotAfter
		}
	}
	out.Version = s.Version
	out.Firewall = s.Hub.FW.Name()
	out.FirewallError = s.Hub.FirewallError()
	out.SingBox = s.Hub.Runner.Status()
	out.ServerTime = now
	writeJSON(w, http.StatusOK, out)
}

// ---- users ----

type userView struct {
	*core.User
	Active  bool     `json:"active"`
	SubURL  string   `json:"sub_url"`
	AppLink string   `json:"app_link"`
	OpenURL string   `json:"open_url"` // https link to send: opens the app
	Live    hub.Live `json:"live"`
}

func (s *Server) view(set core.Settings, st *core.State, u *core.User) userView {
	sub := BaseURL(set) + "/s/" + u.Token
	return userView{User: u, Active: u.Active(time.Now()), SubURL: sub, AppLink: AppImportLink(set, st, sub), OpenURL: ShareURL(set, u.Token), Live: s.Hub.Stats.Snapshot(u)}
}

// AppImportLink is the deep link understood by the VPN-HUB client. It
// carries the panel certificate fingerprint so a self-signed panel can
// be pinned instead of trusted blindly.
func AppImportLink(set core.Settings, st *core.State, subURL string) string {
	q := url.Values{}
	q.Set("url", subURL)
	q.Set("name", set.Name)
	if fp, pin := linkPin(set, st); fp != "" {
		q.Set("fp", fp)
		q.Set("pin", pin)
	}
	return "vpnhub://import?" + q.Encode()
}

func (s *Server) handleUsers(w http.ResponseWriter, r *http.Request) {
	var out []userView
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		for _, u := range st.Users {
			cp := *u
			out = append(out, s.view(*set, st, &cp))
		}
	})
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	if out == nil {
		out = []userView{}
	}
	writeJSON(w, http.StatusOK, out)
}

type userReq struct {
	Name      *string `json:"name"`
	Note      *string `json:"note"`
	Enabled   *bool   `json:"enabled"`
	ExpiresAt *string `json:"expires_at"` // RFC3339 or "" to clear
	Days      *int    `json:"days"`       // alternative to expires_at
	MultiHop  *bool   `json:"multi_hop"`
	HopExit   *string `json:"hop_exit"`
}

func (q userReq) expiry() (*time.Time, bool, error) {
	if q.Days != nil {
		if *q.Days <= 0 {
			return nil, true, nil
		}
		t := time.Now().UTC().Add(time.Duration(*q.Days) * 24 * time.Hour)
		return &t, true, nil
	}
	if q.ExpiresAt != nil {
		if *q.ExpiresAt == "" {
			return nil, true, nil
		}
		t, err := time.Parse(time.RFC3339, *q.ExpiresAt)
		if err != nil {
			return nil, false, err
		}
		return &t, true, nil
	}
	return nil, false, nil
}

func decode(w http.ResponseWriter, r *http.Request, v any) bool {
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1<<20)).Decode(v); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return false
	}
	return true
}

func (s *Server) handleUserAdd(w http.ResponseWriter, r *http.Request) {
	var req userReq
	if !decode(w, r, &req) {
		return
	}
	if req.Name == nil {
		writeErr(w, http.StatusBadRequest, errors.New("name is required"))
		return
	}
	exp, _, err := req.expiry()
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	note := ""
	if req.Note != nil {
		note = *req.Note
	}
	var view userView
	err = s.Hub.Store.Update(func(set *core.Settings, st *core.State) error {
		u, err := core.AddUser(set, st, *req.Name, note, exp)
		if err != nil {
			return err
		}
		cp := *u
		view = s.view(*set, st, &cp)
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	s.applyOrWarn(w)
	writeJSON(w, http.StatusCreated, view)
}

func (s *Server) applyOrWarn(w http.ResponseWriter) {
	if err := s.Hub.Apply(); err != nil {
		w.Header().Set("X-Apply-Error", strings.ReplaceAll(err.Error(), "\n", " "))
	}
}

func (s *Server) handleUserPatch(w http.ResponseWriter, r *http.Request) {
	var req userReq
	if !decode(w, r, &req) {
		return
	}
	exp, setExp, err := req.expiry()
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	err = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		u := st.FindUser(r.PathValue("id"))
		if u == nil {
			return core.ErrNotFound
		}
		if req.Name != nil && *req.Name != u.Name {
			for _, o := range st.Users {
				if o != u && strings.EqualFold(o.Name, *req.Name) {
					return fmt.Errorf("user %q already exists", *req.Name)
				}
			}
			u.Name = strings.TrimSpace(*req.Name)
		}
		if req.Note != nil {
			u.Note = *req.Note
		}
		if req.Enabled != nil {
			u.Enabled = *req.Enabled
		}
		if setExp {
			u.ExpiresAt = exp
		}
		if req.MultiHop != nil {
			u.MultiHop = *req.MultiHop
		}
		if req.HopExit != nil {
			if *req.HopExit != "" {
				if _, ok := st.Hop.Location(*req.HopExit); !ok {
					return errors.New("沒有這個出口")
				}
			}
			u.HopExit = *req.HopExit
		}
		return nil
	})
	if errors.Is(err, core.ErrNotFound) {
		writeErr(w, http.StatusNotFound, err)
		return
	} else if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	if req.MultiHop != nil || req.HopExit != nil {
		ctx, cancel := context.WithTimeout(r.Context(), 40*time.Second)
		defer cancel()
		if err := s.refreshHop(ctx, false); err != nil {
			w.Header().Set("X-Apply-Error", strings.ReplaceAll(err.Error(), "\n", " "))
		}
	} else {
		s.applyOrWarn(w)
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *Server) handleUserDelete(w http.ResponseWriter, r *http.Request) {
	err := s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		return core.DeleteUser(st, r.PathValue("id"))
	})
	if err != nil {
		writeErr(w, http.StatusNotFound, err)
		return
	}
	s.applyOrWarn(w)
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *Server) handleUserReset(w http.ResponseWriter, r *http.Request) {
	err := s.Hub.Store.Update(func(set *core.Settings, st *core.State) error {
		u := st.FindUser(r.PathValue("id"))
		if u == nil {
			return core.ErrNotFound
		}
		return core.ResetCredentials(set, st, u)
	})
	if err != nil {
		writeErr(w, http.StatusNotFound, err)
		return
	}
	s.applyOrWarn(w)
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

type linkView struct {
	Tag   string `json:"tag"`
	Proto string `json:"proto"`
	Link  string `json:"link"`
}

func (s *Server) handleUserLinks(w http.ResponseWriter, r *http.Request) {
	var out struct {
		SubURL  string `json:"sub_url"`
		AppLink string `json:"app_link"`
		OpenURL string `json:"open_url"`
		// Router installs VPN-HUB on an OpenWrt router, through this hub.
		Router string     `json:"router,omitempty"`
		Links  []linkView `json:"links"`
	}
	found := false
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		u := st.FindUser(r.PathValue("id"))
		if u == nil {
			return
		}
		found = true
		v := s.view(*set, st, u)
		out.SubURL, out.AppLink, out.OpenURL = v.SubURL, v.AppLink, v.OpenURL
		if s.Updater != nil {
			out.Router = routerCommand(*set, st, u)
		}
		for _, n := range gen.Nodes(set, st) {
			if l := gen.ShareLink(set, st, u, n); l != "" {
				out.Links = append(out.Links, linkView{n.Tag, string(n.Proto), l})
			}
		}
	})
	if !found {
		writeErr(w, http.StatusNotFound, core.ErrNotFound)
		return
	}
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) handleUserQR(w http.ResponseWriter, r *http.Request) {
	var text string
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) {
		u := st.FindUser(r.PathValue("id"))
		if u == nil {
			return
		}
		v := s.view(*set, st, u)
		switch r.URL.Query().Get("kind") {
		case "app":
			text = v.AppLink
		case "share":
			text = v.OpenURL
		case "wireguard":
			text, _ = gen.WireGuardConf(set, st, u)
		case "link":
			tag := r.URL.Query().Get("tag")
			for _, n := range gen.Nodes(set, st) {
				if n.Tag == tag {
					text = gen.ShareLink(set, st, u, n)
				}
			}
		default:
			text = v.SubURL
		}
	})
	if text == "" {
		writeErr(w, http.StatusNotFound, core.ErrNotFound)
		return
	}
	png, err := qrcode.Encode(text, qrcode.Medium, 360)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err)
		return
	}
	w.Header().Set("Content-Type", "image/png")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(png)
}

// ---- rotation / reports ----

func (s *Server) handleRotate(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Proto core.Proto `json:"proto"`
	}
	if !decode(w, r, &req) {
		return
	}
	if err := s.Hub.RotateNow(req.Proto); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

func (s *Server) handleReports(w http.ResponseWriter, r *http.Request) {
	var out []map[string]any
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		for i := len(st.Reports) - 1; i >= 0 && len(out) < 100; i-- {
			rp := st.Reports[i]
			name := rp.UserID
			if u := st.FindUser(rp.UserID); u != nil {
				name = u.Name
			}
			out = append(out, map[string]any{"time": rp.Time, "user": name, "kind": rp.KindOrPort(), "proto": rp.Proto,
				"port": rp.Port, "ip": rp.IP, "network": rp.Network, "detail": rp.Detail})
		}
	})
	if out == nil {
		out = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, out)
}

// ---- settings ----

func (s *Server) handleSettingsGet(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, s.settings())
}

func (s *Server) handleSettingsPut(w http.ResponseWriter, r *http.Request) {
	var next core.Settings
	if !decode(w, r, &next) {
		return
	}
	next.DDNS.Domain = strings.TrimSuffix(strings.TrimSpace(next.DDNS.Domain), ".")
	next.Location = strings.ToUpper(strings.TrimSpace(next.Location))
	if err := geo.ValidManual(next.Location); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	for _, v := range []*string{&next.Client.MinAppVersion, &next.Client.MinIOSVersion} {
		min, err := update.MinVersion(*v, s.newestApp())
		if err != nil {
			writeErr(w, http.StatusBadRequest, err)
			return
		}
		*v = min
	}
	if err := ddns.Validate(next.DDNS); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	// With DDNS the name follows the server's IP: subscriptions use it.
	if next.DDNS.Enabled && next.DDNS.UseAsPublicHost && next.DDNS.Domain != "" {
		next.PublicHost = next.DDNS.Domain
	}
	if next.Panel.TLS == "file" {
		if _, err := loadOwnCert(next); err != nil {
			writeErr(w, http.StatusBadRequest, err)
			return
		}
	}
	restartNeeded := false
	err := s.Hub.Store.Update(func(set *core.Settings, st *core.State) error {
		old := *set
		restartNeeded = s.needsRestart(old.Panel, next.Panel)
		*set = next
		if set.Protocols.SS.Method != old.Protocols.SS.Method {
			st.Keys.SSServerKey = core.SSKey(set.Protocols.SS.Method)
			for _, u := range st.Users {
				u.SSKey = core.SSKey(set.Protocols.SS.Method)
			}
		}
		if set.Protocols.Hysteria2.ServerName != old.Protocols.Hysteria2.ServerName {
			if err := st.Keys.RegenerateHy2Cert(set); err != nil {
				return err
			}
		}
		if set.Protocols.WireGuard.Subnet != old.Protocols.WireGuard.Subnet {
			for _, u := range st.Users {
				u.WGAddress = ""
			}
			for _, u := range st.Users {
				if err := core.AssignWGAddress(set, st, u); err != nil {
					return err
				}
			}
		}
		if set.Rotation.Interval != old.Rotation.Interval {
			st.NextRotation = time.Now().Add(set.Rotation.Interval.D())
		}
		_, err := core.EnsurePorts(set, st, time.Now())
		return err
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	s.applyOrWarn(w)
	if s.DDNS != nil {
		s.DDNS.Kick()
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true, "restart_needed": restartNeeded})
}

func (s *Server) handlePassword(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Old string `json:"old"`
		New string `json:"new"`
	}
	if !decode(w, r, &req) {
		return
	}
	if len(req.New) < 8 {
		writeErr(w, http.StatusBadRequest, errors.New("new password must be at least 8 characters"))
		return
	}
	err := s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if !core.CheckPassword(st.AdminPassHash, req.Old) {
			return errors.New("current password is wrong")
		}
		st.AdminPassHash = core.HashPassword(req.New)
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

// handleAdminPasswordReset sets the admin password without the old one.
// Only reachable through the local control socket (and authenticated API).
func (s *Server) handleAdminPasswordReset(w http.ResponseWriter, r *http.Request) {
	var req struct {
		New string `json:"new"`
	}
	if !decode(w, r, &req) {
		return
	}
	if len(req.New) < 8 {
		writeErr(w, http.StatusBadRequest, errors.New("new password must be at least 8 characters"))
		return
	}
	err := s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		st.AdminPassHash = core.HashPassword(req.New)
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}
