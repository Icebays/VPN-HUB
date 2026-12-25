package web

import (
	"context"
	"errors"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
)

func (s *Server) handleDDNSGet(w http.ResponseWriter, r *http.Request) {
	if s.DDNS == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("DDNS is not available"))
		return
	}
	writeJSON(w, http.StatusOK, s.DDNS.Status())
}

// handleDDNSUpdate checks the public IP and updates the record now.
func (s *Server) handleDDNSUpdate(w http.ResponseWriter, r *http.Request) {
	if s.DDNS == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("DDNS is not available"))
		return
	}
	st, err := s.DDNS.Update(r.Context(), true)
	if err != nil {
		writeErr(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, st)
}

// handleLocationGet shows where the app's map puts this server.
func (s *Server) handleLocationGet(w http.ResponseWriter, r *http.Request) {
	set := s.settings()
	writeJSON(w, http.StatusOK, map[string]any{
		"detected": s.Geo.Current(),
		"resolved": geo.Resolve(set.Location, s.Geo.Current()),
	})
}

// domainIsHost: subscriptions use the DDNS name, which follows the IP.
func domainIsHost(d core.DDNSSettings) bool { return d.Enabled && d.UseAsPublicHost && d.Domain != "" }

// settlePublicHost puts the DDNS name in place of the public address, and
// an address back once the name is no longer kept up to date. An empty
// address asks for this server's own IP. Whatever else the admin types stays.
func (s *Server) settlePublicHost(ctx context.Context, old core.Settings, next *core.Settings) error {
	next.PublicHost = strings.TrimSpace(next.PublicHost)
	next.DDNS.PreviousHost = old.DDNS.PreviousHost
	left := domainIsHost(old.DDNS) && next.PublicHost == old.DDNS.Domain
	if domainIsHost(next.DDNS) {
		if h := next.PublicHost; h != "" && h != next.DDNS.Domain && !left {
			next.DDNS.PreviousHost = h
		}
		next.PublicHost = next.DDNS.Domain
		return nil
	}
	before := next.DDNS.PreviousHost
	next.DDNS.PreviousHost = ""
	if next.PublicHost != "" && !left {
		return nil
	}
	// Another name comes back as it was. An IP may have changed since: that
	// is what DDNS is for.
	if left && before != "" && net.ParseIP(before) == nil {
		next.PublicHost = before
		return nil
	}
	next.PublicHost = ""
	if s.DDNS != nil {
		ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
		defer cancel()
		if ip, err := s.DDNS.LookupIP(ctx, "tcp4"); err == nil {
			next.PublicHost = ip
		} else if left {
			next.PublicHost = s.DDNS.Status().IPv4 // the last one seen
		}
	}
	if next.PublicHost == "" && left {
		next.PublicHost = before
	}
	if next.PublicHost == "" {
		return errors.New("找不到這部主機的公網 IP，請在「公開 IP 或域名」填上再儲存")
	}
	return nil
}
