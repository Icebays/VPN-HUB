package web

import (
	"errors"
	"net/http"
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
