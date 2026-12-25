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
			// v1.2.9 keeps its server files in the files-v1.2.9 companion.
			rels := []map[string]any{
				{"tag_name": "files-v1.2.9", "prerelease": true, "assets": []asset{{AssetName(), srv.URL + "/a"}, {"SHA256SUMS", srv.URL + "/s"}}},
				{"tag_name": "v1.3.0-rc1", "prerelease": true},
				{"tag_name": "v1.2.9", "body": "fix", "assets": []asset{{"VPN-HUB-Android.apk", srv.URL + "/apk"}}},
				{"tag_name": "files-v1.2.4", "prerelease": true, "assets": []asset{{AssetName(), srv.URL + "/old"}}},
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
	defer func() { exePath = target }()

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
	if err := u.Apply(context.Background(), ""); err != nil {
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
	if err := u.Apply(context.Background(), ""); err == nil {
		t.Fatal("tampered archive accepted")
	}
	if b, _ := os.ReadFile(exe); string(b) != "old" {
		t.Fatal("binary replaced despite bad checksum")
	}

	// A container's first update goes to the data volume, where no
	// binary (and no bin directory) exists yet.
	sums = hex.EncodeToString(sum[:]) + "  " + AssetName() + "\n"
	saved := filepath.Join(dir, "data", "bin", "vpnhub")
	exePath = func() (string, error) { return saved, nil }
	u.st.State = "idle"
	if err := u.Apply(context.Background(), ""); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(saved); !bytes.Equal(b, bin) {
		t.Fatalf("saved binary: %q", b)
	}
	if _, err := os.Stat(saved + ".old"); !os.IsNotExist(err) {
		t.Fatalf("unexpected rollback copy: %v", err)
	}
}

func TestPersistedPath(t *testing.T) {
	t.Setenv("VPNHUB_DIR", "/data/vh")
	if got := PersistedPath(); got != "/data/vh/bin/vpnhub" {
		t.Fatal(got)
	}
	t.Setenv("VPNHUB_DIR", "")
	if got := PersistedPath(); got != "/etc/vpnhub/bin/vpnhub" {
		t.Fatal(got)
	}
}

func TestHandoff(t *testing.T) {
	dir := t.TempDir()
	fake := func(name, out string) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte("#!/bin/sh\necho '"+out+"'\n"), 0o755); err != nil {
			t.Fatal(err)
		}
		return p
	}
	newer := fake("newer", "vpnhub v1.3.0")
	bad := fake("bad", "hello")
	var ran string
	var env []string
	execve := func(p string, _ []string, e []string) error { ran, env = p, e; return nil }
	cases := []struct {
		cur, saved string
		run, err   bool
	}{
		{"v1.2.3", newer, true, false},
		{"dev", newer, true, false},
		{"v1.3.0", newer, false, false}, // same version: keep the image
		{"v1.4.0", newer, false, false}, // newer image pulled
		{"v1.2.3", filepath.Join(dir, "missing"), false, false},
		{"v1.2.3", bad, false, true},
	}
	for _, c := range cases {
		ran, env = "", nil
		err := handoff(c.cur, c.saved, execve)
		if (err != nil) != c.err || (ran != "") != c.run {
			t.Errorf("%s -> %s: ran %q err %v", c.cur, c.saved, ran, err)
		}
		if c.run && (ran != c.saved || env[len(env)-1] != handoffEnv+"=1") {
			t.Errorf("exec %q env %v", ran, env[len(env)-1:])
		}
	}
}

// Releases before v3.0.1 carried vpnhub-linux-<arch>.tar.gz in the release itself.
func TestInstallLegacyName(t *testing.T) {
	var tgz bytes.Buffer
	gz := gzip.NewWriter(&tgz)
	tw := tar.NewWriter(gz)
	bin := []byte("legacy")
	_ = tw.WriteHeader(&tar.Header{Name: "vpnhub", Mode: 0o755, Size: int64(len(bin)), Typeflag: tar.TypeReg})
	_, _ = tw.Write(bin)
	_ = tw.Close()
	_ = gz.Close()
	sum := sha256.Sum256(tgz.Bytes())
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/s" {
			_, _ = w.Write([]byte(hex.EncodeToString(sum[:]) + "  " + LegacyAssetName() + "\n"))
			return
		}
		_, _ = w.Write(tgz.Bytes())
	}))
	defer srv.Close()
	exe := filepath.Join(t.TempDir(), "vpnhub")
	exePath = func() (string, error) { return exe, nil }
	defer func() { exePath = target }()
	rel := &release{Tag: "v2.0.2"}
	rel.Assets = append(rel.Assets,
		struct {
			Name string `json:"name"`
			URL  string `json:"browser_download_url"`
			Size int64  `json:"size"`
		}{Name: LegacyAssetName(), URL: srv.URL + "/a"},
		struct {
			Name string `json:"name"`
			URL  string `json:"browser_download_url"`
			Size int64  `json:"size"`
		}{Name: "SHA256SUMS", URL: srv.URL + "/s"})
	u := New("v2.0.1", func() core.UpdateSettings { return core.UpdateSettings{} }, nil)
	if err := u.install(context.Background(), rel); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(exe); !bytes.Equal(b, bin) {
		t.Fatalf("got %q", b)
	}
}

// Any newer release can be picked, never the same or an older one.
func TestPickVersion(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = json.NewEncoder(w).Encode([]map[string]any{
			{"tag_name": "v1.2.4", "body": "four"}, {"tag_name": "v1.3.0"}, {"tag_name": "files-v1.3.0", "prerelease": true},
			{"tag_name": "v1.4.0-rc1", "prerelease": true}, {"tag_name": "v1.2.3"}, {"tag_name": "v1.2.10"}, {"tag_name": "v1.1.0"}, {"tag_name": "v9.0.0", "draft": true},
		})
	}))
	defer srv.Close()
	set := core.UpdateSettings{Repo: "o/r"}
	u := New("v1.2.3", func() core.UpdateSettings { return set }, nil)
	u.API = srv.URL
	st, err := u.Check(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	got := ""
	for _, v := range st.Versions {
		got += v.Tag + " " + v.Kind + ","
	}
	if got != "v1.3.0 major,v1.2.10 hotfix,v1.2.4 hotfix," || st.Versions[2].Notes != "four" {
		t.Fatalf("versions %s", got)
	}
	for _, c := range []struct{ in, tag, skip string }{
		{"", "v1.3.0", ""}, {"v1.3.0", "v1.3.0", ""}, {"v1.2.10", "v1.2.10", "v1.3.0"}, {"1.2.4", "v1.2.4", "v1.3.0"},
	} {
		if tag, skip, err := u.Pick(c.in); err != nil || tag != c.tag || skip != c.skip {
			t.Errorf("Pick(%q) = %s, %s, %v", c.in, tag, skip, err)
		}
	}
	for _, bad := range []string{"v1.2.3", "v1.2.2", "v1.1.0", "v0.9.0", "v1.4.0-rc1", "v9.0.0", "files-v1.3.0", "../x"} {
		if tag, _, err := u.Pick(bad); err == nil {
			t.Errorf("Pick(%q) = %s", bad, tag)
		}
		u.st.CanApply = true
		if err := u.Apply(context.Background(), bad); err == nil {
			t.Errorf("Apply(%q) accepted", bad)
		}
	}
	// A release passed over stays so until a newer one is out.
	for skip, want := range map[string]string{"": "", "v1.2.10": "", "v1.3.0": "v1.3.0"} {
		set.Skip = skip
		if st := u.Status(); st.Skip != want {
			t.Errorf("skip %q: %q", skip, st.Skip)
		}
	}
}
