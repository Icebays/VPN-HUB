package web

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"sync"
	"time"
)

// A home router cannot say that it has lost its power or its broadband, so
// it tells the hub every few minutes that it is alive, with where its
// owner wants to be told otherwise. Kept in memory only: the push key is
// the owner's, and a hub that restarts hears from the router again soon.

const (
	routerSilence    = 10 * time.Minute
	routersPerUser   = 8
	routerNameLength = 60
)

type routerPush struct {
	Service string `json:"service"`
	Target  string `json:"target"`
	Chat    string `json:"chat"`
}

type watchedRouter struct {
	name  string
	push  routerPush
	timer *time.Timer
	since time.Time // when it went silent; zero while it is alive
}

type routerWatch struct {
	mu   sync.Mutex
	seen map[string]map[string]*watchedRouter // user id -> router id

	// For tests.
	silence time.Duration
	send    func(p routerPush, title, text string)
}

var (
	routerIDRe   = regexp.MustCompile(`^[A-Za-z0-9_-]{4,64}$`)
	pushTopicRe  = regexp.MustCompile(`^[A-Za-z0-9_-]{3,80}$`)
	telegramRe   = regexp.MustCompile(`^[0-9]{3,20}:[A-Za-z0-9_-]{10,80}$`)
	telegramChat = regexp.MustCompile(`^-?[0-9]{1,20}$`)
)

func (p routerPush) valid() bool {
	switch p.Service {
	case "bark", "ntfy":
		return pushTopicRe.MatchString(p.Target)
	case "telegram":
		return telegramRe.MatchString(p.Target) && telegramChat.MatchString(p.Chat)
	}
	return false
}

// request builds the message for one of the three services. The host is
// never the caller's choice.
func (p routerPush) request(ctx context.Context, title, text string) (*http.Request, error) {
	var url string
	var body map[string]string
	switch p.Service {
	case "bark":
		url, body = "https://api.day.app/push", map[string]string{"device_key": p.Target, "title": title, "body": text, "group": "VPN-HUB"}
	case "ntfy":
		url, body = "https://ntfy.sh/", map[string]string{"topic": p.Target, "title": title, "message": text}
	case "telegram":
		url, body = "https://api.telegram.org/bot"+p.Target+"/sendMessage", map[string]string{"chat_id": p.Chat, "text": title + "\n" + text}
	default:
		return nil, errors.New("unknown push service")
	}
	b, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(b))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	return req, nil
}

func sendPush(p routerPush, title, text string) {
	for try := range 3 {
		if try > 0 {
			time.Sleep(20 * time.Second)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		req, err := p.request(ctx, title, text)
		if err != nil {
			cancel()
			return
		}
		resp, err := http.DefaultClient.Do(req)
		if err == nil {
			_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 1<<16))
			_ = resp.Body.Close()
		}
		cancel()
		if err == nil && resp.StatusCode < 500 {
			return
		}
	}
}

func (w *routerWatch) defaults() {
	if w.seen == nil {
		w.seen = map[string]map[string]*watchedRouter{}
	}
	if w.silence == 0 {
		w.silence = routerSilence
	}
	if w.send == nil {
		w.send = sendPush
	}
}

func minutesText(d time.Duration) string {
	m := int(d.Round(time.Minute).Minutes())
	if m < 60 {
		return fmt.Sprintf("%d 分鐘", max(m, 1))
	}
	if m%60 == 0 {
		return fmt.Sprintf("%d 小時", m/60)
	}
	return fmt.Sprintf("%d 小時 %d 分鐘", m/60, m%60)
}

// beat notes that a router is alive. A nil push stops watching it.
func (w *routerWatch) beat(user, id, name string, push *routerPush) error {
	w.mu.Lock()
	defer w.mu.Unlock()
	w.defaults()
	all := w.seen[user]
	r := all[id]
	if push == nil {
		if r != nil {
			r.timer.Stop()
			delete(all, id)
		}
		return nil
	}
	if r == nil {
		if len(all) >= routersPerUser {
			return errors.New("too many routers")
		}
		if all == nil {
			all = map[string]*watchedRouter{}
			w.seen[user] = all
		}
		r = &watchedRouter{}
		r.timer = time.AfterFunc(w.silence, func() { w.lost(r) })
		all[id] = r
	} else {
		r.timer.Reset(w.silence)
	}
	r.name, r.push = name, *push
	if !r.since.IsZero() {
		away := time.Since(r.since)
		r.since = time.Time{}
		go w.send(r.push, "路由器「"+name+"」已恢復連線", "離線了約 "+minutesText(away))
	}
	return nil
}

func (w *routerWatch) lost(r *watchedRouter) {
	w.mu.Lock()
	defer w.mu.Unlock()
	if !r.since.IsZero() {
		return
	}
	r.since = time.Now().Add(-w.silence)
	go w.send(r.push, "路由器「"+r.name+"」離線", "已經 "+minutesText(w.silence)+"沒有回應，可能斷電或者寬頻中斷")
}

// handleSubRouter is a router's "I am alive".
func (s *Server) handleSubRouter(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var req struct {
		ID   string      `json:"id"`
		Name string      `json:"name"`
		Push *routerPush `json:"push"`
	}
	if !decode(w, r, &req) {
		return
	}
	if !routerIDRe.MatchString(req.ID) || (req.Push != nil && !req.Push.valid()) {
		writeErr(w, http.StatusBadRequest, errors.New("invalid router or push settings"))
		return
	}
	if err := s.routers.beat(u.ID, req.ID, clipText(req.Name, routerNameLength), req.Push); err != nil {
		writeErr(w, http.StatusTooManyRequests, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}

// clipText keeps at most n characters.
func clipText(s string, n int) string {
	if r := []rune(s); len(r) > n {
		return string(r[:n])
	}
	return s
}
