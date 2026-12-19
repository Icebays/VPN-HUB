package web

import (
	"errors"
	"net/http"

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
