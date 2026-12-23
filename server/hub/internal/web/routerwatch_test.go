package web

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
)

func TestRouterWatch(t *testing.T) {
	set := core.DefaultSettings()
	set.PublicHost, set.Firewall.Backend, set.Rotation.Enabled = "203.0.113.9", "none", false
	// Not t.TempDir: seeing the user is noted in the background, and may
	// still be writing when the test ends.
	dir, err := os.MkdirTemp("", "vpnhub-test")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir)
	st, _, err := core.Init(dir, set, "admin", "password1")
	if err != nil {
		t.Fatal(err)
	}
	h, err := hub.New(st)
	if err != nil {
		t.Fatal(err)
	}
	var token string
	if err := st.Update(func(s *core.Settings, x *core.State) error {
		u, err := core.AddUser(s, x, "home", "", nil)
		if err == nil {
			token = u.Token
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
	s := &Server{Hub: h}
	sent := make(chan string, 8)
	s.routers.silence = 150 * time.Millisecond
	s.routers.send = func(p routerPush, title, text string) { sent <- p.Service + "|" + title + "|" + text }
	srv := httptest.NewServer(s.Handler())
	defer srv.Close()
	post := func(tok, body string) int {
		t.Helper()
		r, err := http.Post(srv.URL+"/s/"+tok+"/router", "application/json", strings.NewReader(body))
		if err != nil {
			t.Fatal(err)
		}
		_ = r.Body.Close()
		return r.StatusCode
	}
	const alive = `{"id":"abcd1234","name":"屋企","push":{"service":"ntfy","target":"my-topic"}}`
	if c := post("wrong", alive); c != 404 && c != 403 && c != 401 {
		t.Fatalf("wrong token: %d", c)
	}
	for _, bad := range []string{
		`{"id":"abcd1234","push":{"service":"http","target":"x"}}`,
		`{"id":"abcd1234","push":{"service":"bark","target":"../evil?x=1"}}`,
		`{"id":"abcd1234","push":{"service":"telegram","target":"1:short/../","chat":"1"}}`,
		`{"id":"../","push":null}`,
	} {
		if c := post(token, bad); c != 400 {
			t.Fatalf("%s: %d", bad, c)
		}
	}
	// Alive: nothing is sent while it keeps saying so.
	for range 4 {
		if c := post(token, alive); c != 200 {
			t.Fatal(c)
		}
		time.Sleep(60 * time.Millisecond)
	}
	select {
	case m := <-sent:
		t.Fatalf("sent while alive: %s", m)
	default:
	}
	want := func(part string) {
		t.Helper()
		select {
		case m := <-sent:
			if !strings.HasPrefix(m, "ntfy|路由器「屋企」"+part) {
				t.Fatalf("got %s", m)
			}
		case <-time.After(3 * time.Second):
			t.Fatal("nothing sent: " + part)
		}
	}
	want("離線")
	post(token, alive)
	want("已恢復連線")
	// Switched off: silence means nothing any more.
	post(token, `{"id":"abcd1234","name":"屋企","push":null}`)
	time.Sleep(300 * time.Millisecond)
	if len(sent) != 0 {
		t.Fatal("sent after it was switched off: " + <-sent)
	}
	for i := range routersPerUser + 1 {
		c := post(token, `{"id":"many`+string(rune('a'+i))+`","push":{"service":"ntfy","target":"my-topic"}}`)
		if want := 200; i == routersPerUser {
			if c != 429 {
				t.Fatalf("no limit: %d", c)
			}
		} else if c != want {
			t.Fatal(c)
		}
	}
}

func TestRouterPushRequests(t *testing.T) {
	for _, c := range []struct {
		p         routerPush
		url, key  string
		wantValue string
	}{
		{routerPush{Service: "bark", Target: "Key123", Chat: ""}, "https://api.day.app/push", "device_key", "Key123"},
		{routerPush{Service: "ntfy", Target: "topic", Chat: ""}, "https://ntfy.sh/", "topic", "topic"},
		{routerPush{Service: "telegram", Target: "123456:abcdefghijk", Chat: "-100"}, "https://api.telegram.org/bot123456:abcdefghijk/sendMessage", "chat_id", "-100"},
	} {
		if !c.p.valid() {
			t.Fatalf("%v refused", c.p)
		}
		r, err := c.p.request(context.Background(), "標題", "內容")
		if err != nil {
			t.Fatal(err)
		}
		b, _ := io.ReadAll(r.Body)
		var j map[string]string
		if err := json.Unmarshal(b, &j); err != nil || r.URL.String() != c.url || j[c.key] != c.wantValue {
			t.Fatalf("%s %s %v", r.URL, b, err)
		}
	}
}
