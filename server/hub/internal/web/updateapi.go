package web

import (
	"errors"
	"net/http"
	"time"
)

func (s *Server) handleUpdateGet(w http.ResponseWriter, r *http.Request) {
	if s.Updater == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("updates are not available"))
		return
	}
	writeJSON(w, http.StatusOK, s.Updater.Status())
}

func (s *Server) handleUpdateCheck(w http.ResponseWriter, r *http.Request) {
	if s.Updater == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("updates are not available"))
		return
	}
	st, err := s.Updater.Check(r.Context())
	if err != nil {
		writeErr(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, st)
}

// handleUpdateApply: {"when": "now" | "tonight" | "cancel"}.
func (s *Server) handleUpdateApply(w http.ResponseWriter, r *http.Request) {
	if s.Updater == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("updates are not available"))
		return
	}
	var req struct{ When string }
	if !decode(w, r, &req) {
		return
	}
	u := s.Updater
	switch req.When {
	case "cancel":
		u.Schedule(time.Time{})
	case "tonight":
		if u.Status().Latest == "" {
			if _, err := u.Check(r.Context()); err != nil {
				writeErr(w, http.StatusBadGateway, err)
				return
			}
		}
		u.Schedule(u.Tonight(time.Now()))
	case "now", "":
		if _, err := u.Check(r.Context()); err != nil {
			writeErr(w, http.StatusBadGateway, err)
			return
		}
		if err := u.Apply(r.Context()); err != nil {
			writeErr(w, http.StatusConflict, err)
			return
		}
	default:
		writeErr(w, http.StatusBadRequest, errors.New("when must be now, tonight or cancel"))
		return
	}
	writeJSON(w, http.StatusOK, u.Status())
}
