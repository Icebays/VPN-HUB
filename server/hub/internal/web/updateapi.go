package web

import (
	"errors"
	"net/http"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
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

// handleUpdateApply: {"when": "now" | "tonight" | "cancel", "version": a
// newer release; the newest without it}. It never goes back to an older one.
func (s *Server) handleUpdateApply(w http.ResponseWriter, r *http.Request) {
	if s.Updater == nil {
		writeErr(w, http.StatusNotImplemented, errors.New("updates are not available"))
		return
	}
	var req struct{ When, Version string }
	if !decode(w, r, &req) {
		return
	}
	u := s.Updater
	switch req.When {
	case "cancel":
		u.Schedule(time.Time{}, "")
		// Or the next check would schedule it again.
		if _, err := s.setSkip(u.Status().Latest); err != nil {
			writeErr(w, http.StatusInternalServerError, err)
			return
		}
	case "now", "tonight", "":
		if _, err := u.Check(r.Context()); err != nil {
			writeErr(w, http.StatusBadGateway, err)
			return
		}
		tag, skip, err := u.Pick(req.Version)
		if err != nil {
			writeErr(w, http.StatusConflict, err)
			return
		}
		// The one passed over is not installed by itself later on.
		old, err := s.setSkip(skip)
		if err != nil {
			writeErr(w, http.StatusInternalServerError, err)
			return
		}
		if req.When == "tonight" {
			// Without a version: the newest by then.
			if skip == "" {
				tag = ""
			}
			u.Schedule(u.Tonight(time.Now()), tag)
		} else if err := u.Apply(r.Context(), tag); err != nil {
			_, _ = s.setSkip(old)
			writeErr(w, http.StatusConflict, err)
			return
		}
	default:
		writeErr(w, http.StatusBadRequest, errors.New("when must be now, tonight or cancel"))
		return
	}
	writeJSON(w, http.StatusOK, u.Status())
}

// setSkip changes which release is passed over, and returns the last one.
func (s *Server) setSkip(tag string) (old string, err error) {
	err = s.Hub.Store.Update(func(set *core.Settings, _ *core.State) error {
		old, set.Update.Skip = set.Update.Skip, tag
		return nil
	})
	return old, err
}
