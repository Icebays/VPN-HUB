package web

import (
	"context"
	"encoding/hex"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/hop"
)

// Multi Hop: the admin connects NordVPN / Surfshark or uploads WireGuard
// files; users the admin allows pick an exit in the app.

// Where the admin gets the credentials (shown in the panel and apps).
const (
	NordTokenPage     = "https://my.nordaccount.com/dashboard/nordvpn/access-tokens/authorize/"
	SurfsharkKeysPage = "https://my.surfshark.com/vpn/manual-setup/main/wireguard"
)

type hopExitView struct {
	core.HopLocation
	Ready  bool   `json:"ready"`
	Server string `json:"server,omitempty"` // the provider server in use
	Error  string `json:"error,omitempty"`
	Users  int    `json:"users,omitempty"`
}

func exitView(hs *core.HopState, id string) *hopExitView {
	if id == "" {
		return nil
	}
	l, ok := hs.Location(id)
	if !ok {
		l = core.HopLocation{ID: id, Provider: core.ProviderOf(id)}
	}
	v := &hopExitView{HopLocation: l}
	_, v.Ready = hs.ExitConf(id)
	if hs != nil {
		if p := hs.Peers[id]; p != nil {
			v.Server, v.Error = p.Name, p.Error
		}
	}
	if !ok {
		v.Ready, v.Error = false, "這個出口已不在清單上，請重新選擇"
	}
	// Only public parts go to users.
	v.Host, v.PublicKey = "", ""
	return v
}

func (s *Server) refreshHop(ctx context.Context, force bool) error {
	if s.Hop == nil {
		return s.Hub.Apply()
	}
	return s.Hop.Refresh(ctx, force)
}

func (s *Server) handleHopGet(w http.ResponseWriter, r *http.Request) {
	type custom struct {
		ID       string    `json:"id"`
		Name     string    `json:"name"`
		Country  string    `json:"country,omitempty"`
		City     string    `json:"city,omitempty"`
		Endpoint string    `json:"endpoint"`
		Added    time.Time `json:"added"`
	}
	var out struct {
		Nord          *time.Time    `json:"nord,omitempty"` // connected since
		Surfshark     *time.Time    `json:"surfshark,omitempty"`
		SurfsharkAddr string        `json:"surfshark_address,omitempty"`
		Custom        []custom      `json:"custom"`
		CatalogAt     time.Time     `json:"catalog_at,omitzero"`
		CatalogError  string        `json:"catalog_error,omitempty"`
		Exits         []hopExitView `json:"exits"`
		InUse         []hopExitView `json:"in_use"`
		NordPage      string        `json:"nord_page"`
		SurfsharkPage string        `json:"surfshark_page"`
	}
	out.NordPage, out.SurfsharkPage = NordTokenPage, SurfsharkKeysPage
	out.Custom, out.Exits, out.InUse = []custom{}, []hopExitView{}, []hopExitView{}
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		hs := st.Hop
		if hs == nil {
			return
		}
		if hs.Nord != nil {
			t := hs.Nord.Added
			out.Nord = &t
		}
		if hs.Surfshark != nil {
			t := hs.Surfshark.Added
			out.Surfshark, out.SurfsharkAddr = &t, hs.Surfshark.Address
		}
		for _, c := range hs.Custom {
			out.Custom = append(out.Custom, custom{c.ID, c.Name, c.Country, c.City, c.Conf.Endpoint, c.Added})
		}
		out.CatalogAt, out.CatalogError = hs.CatalogAt, hs.CatalogError
		for _, l := range hs.Catalog {
			l.Host, l.PublicKey = "", ""
			out.Exits = append(out.Exits, hopExitView{HopLocation: l})
		}
		count := map[string]int{}
		for _, u := range st.Users {
			if u.MultiHop && u.HopExit != "" {
				count[u.HopExit]++
			}
		}
		for _, id := range core.ExitsInUse(st, time.Now()) {
			if v := exitView(hs, id); v != nil {
				v.Users = count[id]
				out.InUse = append(out.InUse, *v)
			}
		}
	})
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) hopClient() *hop.Client {
	if s.Hop != nil && s.Hop.C != nil {
		return s.Hop.C
	}
	return hop.New()
}

func hopState(st *core.State) *core.HopState {
	if st.Hop == nil {
		st.Hop = &core.HopState{}
	}
	return st.Hop
}

// pruneHop drops an empty HopState so the config stays as before.
func pruneHop(st *core.State) {
	if st.Hop != nil && !st.Hop.HopAccounts() {
		st.Hop = nil
	}
}

func (s *Server) hopDone(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 60*time.Second)
	defer cancel()
	if err := s.refreshHop(ctx, true); err != nil {
		w.Header().Set("X-Apply-Error", strings.ReplaceAll(err.Error(), "\n", " "))
	}
	s.handleHopGet(w, r)
}

func (s *Server) handleHopNord(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Token string `json:"token"`
	}
	if !decode(w, r, &req) {
		return
	}
	tok := strings.TrimSpace(req.Token)
	if len(tok) < 20 || strings.ContainsAny(tok, " \t\r\n") {
		writeErr(w, http.StatusBadRequest, errors.New("請貼上完整的 NordVPN 存取權杖（Access token）"))
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
	defer cancel()
	key, err := s.hopClient().NordKey(ctx, tok)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		hopState(st).Nord = &core.NordAccount{Token: tok, PrivateKey: key, Added: time.Now()}
		return nil
	})
	s.hopDone(w, r)
}

func (s *Server) handleHopSurfshark(w http.ResponseWriter, r *http.Request) {
	var req struct {
		PrivateKey string `json:"private_key"`
		Address    string `json:"address"`
	}
	if !decode(w, r, &req) {
		return
	}
	key := strings.TrimSpace(req.PrivateKey)
	// A whole Surfshark .conf works too.
	if strings.Contains(key, "[Interface]") {
		if c, err := core.ParseWGConf(key); err == nil {
			key = c.PrivateKey
			if req.Address == "" && len(c.Address) > 0 {
				req.Address = c.Address[0]
			}
		}
	}
	if !core.ValidWGKey(key) {
		writeErr(w, http.StatusBadRequest, errors.New("私鑰（Private key）格式不對：應該是 44 個字元、以 = 結尾"))
		return
	}
	addr := strings.TrimSpace(req.Address)
	if addr == "10.14.0.2/16" {
		addr = ""
	}
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		hopState(st).Surfshark = &core.SurfsharkAccount{PrivateKey: key, Address: addr, Added: time.Now()}
		return nil
	})
	s.hopDone(w, r)
}

func (s *Server) handleHopProviderDelete(w http.ResponseWriter, r *http.Request) {
	prov := r.PathValue("provider")
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if st.Hop == nil {
			return nil
		}
		switch prov {
		case core.HopNord:
			st.Hop.Nord = nil
		case core.HopSurfshark:
			st.Hop.Surfshark = nil
		}
		pruneHop(st)
		return nil
	})
	s.hopDone(w, r)
}

func (s *Server) handleHopWGAdd(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Name    string `json:"name"`
		Country string `json:"country"`
		City    string `json:"city"`
		Conf    string `json:"conf"`
	}
	if !decode(w, r, &req) {
		return
	}
	conf, err := core.ParseWGConf(req.Conf)
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	name := strings.TrimSpace(req.Name)
	if name == "" {
		writeErr(w, http.StatusBadRequest, errors.New("請為這個出口改個名字"))
		return
	}
	cc := strings.ToUpper(strings.TrimSpace(req.Country))
	if cc != "" && (len(cc) != 2 || strings.Trim(cc, "ABCDEFGHIJKLMNOPQRSTUVWXYZ") != "") {
		writeErr(w, http.StatusBadRequest, errors.New("國家請填兩個字母的代碼，例如 JP"))
		return
	}
	err = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		hs := hopState(st)
		if len(hs.Custom) >= 50 {
			return errors.New("最多 50 個 WireGuard 出口")
		}
		hs.Custom = append(hs.Custom, &core.CustomExit{ID: hex.EncodeToString(core.RandomBytes(6)), Name: name, Country: cc, City: strings.TrimSpace(req.City), Conf: conf, Added: time.Now()})
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	s.hopDone(w, r)
}

func (s *Server) handleHopWGDelete(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	_ = s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		if st.Hop == nil {
			return nil
		}
		var keep []*core.CustomExit
		for _, c := range st.Hop.Custom {
			if c.ID != id {
				keep = append(keep, c)
			}
		}
		st.Hop.Custom = keep
		pruneHop(st)
		return nil
	})
	s.hopDone(w, r)
}

func (s *Server) handleHopRefresh(w http.ResponseWriter, r *http.Request) { s.hopDone(w, r) }

// ---- users (subscription token) ----

type userHop struct {
	Enabled bool          `json:"enabled"`
	Exit    *hopExitView  `json:"exit,omitempty"`
	Exits   []hopExitView `json:"exits,omitempty"`
}

func (s *Server) userHop(u *core.User, list bool) userHop {
	var out userHop
	s.Hub.Store.Read(func(_ *core.Settings, st *core.State) {
		cur := u
		if x := st.FindUser(u.ID); x != nil {
			cur = x
		}
		out.Enabled = cur.MultiHop && st.Hop.HopAccounts()
		if !out.Enabled {
			return
		}
		out.Exit = exitView(st.Hop, cur.HopExit)
		if list {
			out.Exits = []hopExitView{}
			for _, l := range st.Hop.Catalog {
				l.Host, l.PublicKey = "", ""
				out.Exits = append(out.Exits, hopExitView{HopLocation: l})
			}
		}
	})
	return out
}

func (s *Server) handleSubHopGet(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	writeJSON(w, http.StatusOK, s.userHop(u, true))
}

func (s *Server) handleSubHopSet(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var req struct {
		Exit string `json:"exit"`
	}
	if !decode(w, r, &req) {
		return
	}
	err := s.Hub.Store.Update(func(_ *core.Settings, st *core.State) error {
		x := st.FindUser(u.ID)
		if x == nil || !x.MultiHop || !st.Hop.HopAccounts() {
			return errors.New("管理員未為你開啟多跳")
		}
		if req.Exit != "" {
			if _, ok := st.Hop.Location(req.Exit); !ok {
				return errors.New("沒有這個出口")
			}
		}
		x.HopExit = req.Exit
		return nil
	})
	if err != nil {
		writeErr(w, http.StatusForbidden, err)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 40*time.Second)
	defer cancel()
	if err := s.refreshHop(ctx, false); err != nil {
		w.Header().Set("X-Apply-Error", strings.ReplaceAll(err.Error(), "\n", " "))
	}
	writeJSON(w, http.StatusOK, s.userHop(u, false))
}
