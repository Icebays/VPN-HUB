package update

import (
	"archive/tar"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func TestClassify(t *testing.T) {
	cases := []struct{ cur, latest, want string }{
		{"v1.2.3", "v1.2.4", Hotfix},
		{"v1.2.3", "v1.3.0", Major},
		{"v1.2.3", "v2.0.0", Major},
		{"v1.2.3", "v1.2.3", None},
		{"v1.2.3", "v1.2.2", None},
		{"v1.2.3", "v1.2.4-rc1", None},
		{"dev", "v1.0.0", Major},
		{"1.2.3", "v1.2.10", Hotfix},
	}
	for _, c := range cases {
		if got := Classify(c.cur, c.latest); got != c.want {
			t.Errorf("Classify(%s, %s) = %s, want %s", c.cur, c.latest, got, c.want)
		}
	}
}

func TestNextWindow(t *testing.T) {
	loc := time.FixedZone("HKT", 8*3600)
	at := func(h, m int) time.Time { return time.Date(2026, 12, 17, h, m, 0, 0, loc) }
	if got := NextWindow("03:00-05:00", at(22, 0)); !got.Equal(time.Date(2026, 12, 18, 3, 0, 0, 0, loc)) {
		t.Errorf("evening: %v", got)
	}
	if got := NextWindow("03:00-05:00", at(1, 0)); !got.Equal(at(3, 0)) {
		t.Errorf("early morning: %v", got)
	}
	if got := NextWindow("03:00-05:00", at(4, 10)); !got.Equal(at(4, 10)) {
		t.Errorf("inside: %v", got)
	}
	if got := NextWindow("23:00-02:00", at(1, 0)); !got.Equal(at(1, 0)) {
		t.Errorf("midnight span: %v", got)
	}
	if got := NextWindow("bogus", at(12, 0)); !got.Equal(time.Date(2026, 12, 18, 3, 0, 0, 0, loc)) {
		t.Errorf("default window: %v", got)
	}
}

func TestCheckAndInstall(t *testing.T) {
	var tgz bytes.Buffer
	gz := gzip.NewWriter(&tgz)
	tw := tar.NewWriter(gz)
	bin := []byte("#!/bin/sh\necho new\n")
	_ = tw.WriteHeader(&tar.Header{Name: "vpnhub", Mode: 0o755, Size: int64(len(bin)), Typeflag: tar.TypeReg})
	_, _ = tw.Write(bin)
	_ = tw.Close()
	_ = gz.Close()
	sum := sha256.Sum256(tgz.Bytes())
	sums := hex.EncodeToString(sum[:]) + "  " + AssetName() + "\n"

	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/repos/o/r/releases":
			type asset struct {
				Name string `json:"name"`
				URL  string `json:"browser_download_url"`
			}
			rels := []map[string]any{
				{"tag_name": "v1.3.0-rc1", "prerelease": true},
				{"tag_name": "v1.2.9", "body": "fix", "assets": []asset{{AssetName(), srv.URL + "/a"}, {"SHA256SUMS", srv.URL + "/s"}}},
				{"tag_name": "v1.2.4"},
			}
			_ = json.NewEncoder(w).Encode(rels)
		case "/a":
			_, _ = w.Write(tgz.Bytes())
		case "/s":
			_, _ = w.Write([]byte(sums))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	dir := t.TempDir()
	exe := filepath.Join(dir, "vpnhub")
	if err := os.WriteFile(exe, []byte("old"), 0o755); err != nil {
		t.Fatal(err)
	}
	exePath = func() (string, error) { return exe, nil }
	defer func() { exePath = executable }()

	restarted := make(chan struct{}, 1)
	u := New("v1.2.3", func() core.UpdateSettings { return core.UpdateSettings{Repo: "o/r"} }, func() { restarted <- struct{}{} })
	u.API = srv.URL
	u.st.CanApply, u.st.Reason = true, ""
	st, err := u.Check(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if st.Latest != "v1.2.9" || st.Kind != Hotfix || st.Notes != "fix" {
		t.Fatalf("status %+v", st)
	}
	if err := u.Apply(context.Background()); err != nil {
		t.Fatal(err)
	}
	select {
	case <-restarted:
	case <-time.After(2 * time.Second):
		t.Fatal("no restart")
	}
	if b, _ := os.ReadFile(exe); !bytes.Equal(b, bin) {
		t.Fatalf("binary not replaced: %q", b)
	}
	if b, _ := os.ReadFile(exe + ".old"); string(b) != "old" {
		t.Fatalf("no rollback copy: %q", b)
	}

	// A tampered archive must be refused.
	if err := os.WriteFile(exe, []byte("old"), 0o755); err != nil {
		t.Fatal(err)
	}
	sums = "0000  " + AssetName() + "\n"
	u.st.State = "idle"
	if err := u.Apply(context.Background()); err == nil {
		t.Fatal("tampered archive accepted")
	}
	if b, _ := os.ReadFile(exe); string(b) != "old" {
		t.Fatal("binary replaced despite bad checksum")
	}
}
