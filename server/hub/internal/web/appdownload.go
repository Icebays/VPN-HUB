package web

import (
	"errors"
	"net/http"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// The Android app for people who cannot reach GitHub: the hub fetches it
// and hands it on as it comes in. Nothing is kept, on disk or in memory,
// so a small router can do it too. Android itself checks that an update is
// signed by the same key as the app it replaces.

const (
	androidFile  = "VPN-HUB-Client-Android.apk"
	perUserPass  = 2
	totalPass    = 6
	passIdleTime = time.Minute
)

// passing counts the downloads going on.
type passing struct {
	mu    sync.Mutex
	total int
	by    map[string]int
}

func (p *passing) start(user string) bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.total >= totalPass || p.by[user] >= perUserPass {
		return false
	}
	if p.by == nil {
		p.by = map[string]int{}
	}
	p.total++
	p.by[user]++
	return true
}

func (p *passing) end(user string) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.total--
	if p.by[user]--; p.by[user] <= 0 {
		delete(p.by, user)
	}
}

// passesApp: the app comes from GitHub, so the hub can hand it on. An
// address the admin gave is used as it is.
func (s *Server) passesApp(set core.Settings) bool {
	return s.Updater != nil && set.Panel.AndroidAppURL == ""
}

func (s *Server) handleAndroidApp(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	if set := s.settings(); !s.passesApp(set) {
		http.Redirect(w, r, set.Panel.AndroidAppURL, http.StatusFound)
		return
	}
	if !s.passing.start(u.ID) {
		w.Header().Set("Retry-After", "60")
		writeErr(w, http.StatusTooManyRequests, errors.New("太多人正在下載，請稍後再試"))
		return
	}
	defer s.passing.end(u.ID)
	resp, err := s.Updater.Asset(r.Context(), r.URL.Query().Get("v"), androidFile, r.Header.Get("Range"))
	if err != nil {
		writeErr(w, http.StatusBadGateway, errors.New("主機連不上 GitHub，請稍後再試"))
		return
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case http.StatusOK, http.StatusPartialContent, http.StatusRequestedRangeNotSatisfiable:
	case http.StatusNotFound:
		writeErr(w, http.StatusGone, errors.New("GitHub 上還沒有這個版本，請稍後再試"))
		return
	default:
		writeErr(w, http.StatusBadGateway, errors.New("主機連不上 GitHub，請稍後再試"))
		return
	}
	for _, k := range []string{"Content-Length", "Content-Range", "Accept-Ranges", "ETag", "Last-Modified"} {
		if v := resp.Header.Get(k); v != "" {
			w.Header().Set(k, v)
		}
	}
	w.Header().Set("Content-Type", "application/vnd.android.package-archive")
	w.Header().Set("Content-Disposition", `attachment; filename="`+androidFile+`"`)
	w.WriteHeader(resp.StatusCode)
	// A phone that went away must not keep its place for ever.
	c := http.NewResponseController(w)
	buf := make([]byte, 32<<10)
	for {
		n, err := resp.Body.Read(buf)
		if n > 0 {
			_ = c.SetWriteDeadline(time.Now().Add(passIdleTime))
			if _, err := w.Write(buf[:n]); err != nil {
				return
			}
		}
		if err != nil {
			_ = c.SetWriteDeadline(time.Time{})
			return
		}
	}
}
