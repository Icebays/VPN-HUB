// Package update installs new vpnhub releases from GitHub.
//
// A hotfix (same major.minor, higher patch) is installed as soon as it is
// found; a larger update waits for the night window, when nobody notices
// the few seconds of downtime a restart costs. Every download is checked
// against the release's SHA256SUMS before it replaces the running binary.
package update

import (
	"archive/tar"
	"bufio"
	"compress/gzip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// Kinds of update.
const (
	None   = "none"
	Hotfix = "hotfix"
	Major  = "major"
)

// Status is what the panel shows.
type Status struct {
	Current     string     `json:"current"`
	Latest      string     `json:"latest,omitempty"`
	Kind        string     `json:"kind"`
	Notes       string     `json:"notes,omitempty"`
	URL         string     `json:"url,omitempty"`
	Published   time.Time  `json:"published_at,omitempty"`
	CheckedAt   time.Time  `json:"checked_at,omitempty"`
	ScheduledAt *time.Time `json:"scheduled_at,omitempty"`
	// Target is the version being installed or scheduled.
	Target string `json:"target,omitempty"`
	// Versions are all the releases newer than this one, newest first.
	Versions []Version `json:"versions,omitempty"`
	// Skip: see core.UpdateSettings; empty once a newer release is out.
	Skip string `json:"skip,omitempty"`
	// State: idle, checking, installing, restarting.
	State    string `json:"state"`
	Error    string `json:"error,omitempty"`
	CanApply bool   `json:"can_apply"`
	// Reason explains why this install cannot update itself.
	Reason     string `json:"reason,omitempty"`
	AutoHotfix bool   `json:"auto_hotfix"`
	AutoMajor  bool   `json:"auto_major"`
	Window     string `json:"window"`
}

// Version is a release this server can move to.
type Version struct {
	Tag       string    `json:"tag"`
	Kind      string    `json:"kind"`
	Notes     string    `json:"notes,omitempty"`
	URL       string    `json:"url,omitempty"`
	Published time.Time `json:"published_at"`
}

type release struct {
	Tag        string    `json:"tag_name"`
	Name       string    `json:"name"`
	Body       string    `json:"body"`
	HTMLURL    string    `json:"html_url"`
	Draft      bool      `json:"draft"`
	Prerelease bool      `json:"prerelease"`
	Published  time.Time `json:"published_at"`
	Assets     []struct {
		Name string `json:"name"`
		URL  string `json:"browser_download_url"`
		Size int64  `json:"size"`
	} `json:"assets"`
}

// Updater checks for and installs releases.
type Updater struct {
	Current  string
	Settings func() core.UpdateSettings
	// Restart is called once the new binary is in place; it must shut the
	// server down cleanly and exec the new binary.
	Restart func()
	Client  *http.Client
	// API is the GitHub API base, overridable for tests.
	API string
	// Releases is where release files are, overridable for tests.
	Releases string

	mu sync.Mutex
	st Status
	// found are the releases newer than this one, newest first.
	found []release
}

// New returns an updater for the running version.
func New(current string, settings func() core.UpdateSettings, restart func()) *Updater {
	u := &Updater{
		Current: current, Settings: settings, Restart: restart,
		Client: &http.Client{Timeout: 2 * time.Minute},
		API:    "https://api.github.com",

		Releases: "https://github.com/icebays/vpn-hub/releases",
	}
	if v := os.Getenv("VPNHUB_RELEASES"); v != "" {
		u.Releases = strings.TrimRight(v, "/")
	}
	if v := os.Getenv("VPNHUB_UPDATE_API"); v != "" { // tests, GitHub mirrors
		u.API = strings.TrimRight(v, "/")
	}
	u.st = Status{Current: current, Kind: None, State: "idle"}
	u.st.CanApply, u.st.Reason = canSelfUpdate()
	return u
}

// Status returns a snapshot.
func (u *Updater) Status() Status {
	u.mu.Lock()
	defer u.mu.Unlock()
	st := u.st
	set := u.Settings()
	st.AutoHotfix, st.AutoMajor, st.Window = set.AutoHotfix, set.AutoMajor, windowOrDefault(set.Window)
	if st.Kind != None && skipped(set.Skip, st.Latest) {
		st.Skip = set.Skip
	}
	return st
}

func (u *Updater) set(f func(*Status)) {
	u.mu.Lock()
	f(&u.st)
	u.mu.Unlock()
}

// Check asks GitHub for the newest release.
func (u *Updater) Check(ctx context.Context) (Status, error) {
	u.set(func(s *Status) { s.State, s.Error = "checking", "" })
	rels, err := u.fetch(ctx)
	u.mu.Lock()
	u.st.State = "idle"
	u.st.CheckedAt = time.Now()
	if err != nil {
		u.st.Error = err.Error()
		u.mu.Unlock()
		return u.Status(), err
	}
	u.found, u.st.Versions = nil, nil
	u.st.Kind = None
	u.st.Latest, u.st.Notes, u.st.URL, u.st.Published = "", "", "", time.Time{}
	if len(rels) > 0 {
		rel := rels[0]
		u.st.Latest, u.st.Notes, u.st.URL, u.st.Published = rel.Tag, rel.Body, rel.HTMLURL, rel.Published
		u.st.Kind = Classify(u.Current, rel.Tag)
	}
	for _, r := range rels {
		if kind := Classify(u.Current, r.Tag); kind != None {
			u.found = append(u.found, r)
			u.st.Versions = append(u.st.Versions, Version{Tag: r.Tag, Kind: kind, Notes: r.Body, URL: r.HTMLURL, Published: r.Published})
		}
	}
	if u.st.Kind == None {
		u.st.ScheduledAt, u.st.Target = nil, ""
	}
	u.mu.Unlock()
	return u.Status(), nil
}

// fetch lists the releases, newest version first.
func (u *Updater) fetch(ctx context.Context) ([]release, error) {
	repo := u.Settings().Repo
	if repo == "" {
		repo = "icebays/vpn-hub"
	}
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, u.API+"/repos/"+repo+"/releases?per_page=60", nil)
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "vpnhub-updater")
	resp, err := u.Client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("無法連接 GitHub：%w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("GitHub 回應 %s", resp.Status)
	}
	var rels []release
	if err := json.NewDecoder(io.LimitReader(resp.Body, 8<<20)).Decode(&rels); err != nil {
		return nil, err
	}
	var out []release
	for i := range rels {
		r := &rels[i]
		if r.Draft || r.Prerelease {
			continue
		}
		if _, ok := parse(r.Tag); !ok {
			continue
		}
		// The release itself only carries the apps people download; the
		// server archives and SHA256SUMS are in its "files-<tag>" companion.
		for j := range rels {
			if rels[j].Tag == FilesTag(r.Tag) && !rels[j].Draft {
				r.Assets = append(r.Assets, rels[j].Assets...)
			}
		}
		out = append(out, *r)
	}
	sort.SliceStable(out, func(i, j int) bool { return compare(out[i].Tag, out[j].Tag) > 0 })
	return out, nil
}

// skipped says whether latest is one the admin passed over.
func skipped(skip, latest string) bool {
	_, ok := parse(skip)
	return ok && compare(latest, skip) <= 0
}

// pick finds a release to move to: the newest, or the one named. There is
// no way back to an older one, whose data may not fit.
func (u *Updater) pick(version string) (*release, error) {
	if version == "" {
		if len(u.found) == 0 {
			return nil, errors.New("已經是最新版本")
		}
		return &u.found[0], nil
	}
	if _, ok := parse(version); !ok {
		return nil, fmt.Errorf("版本不正確：%s", version)
	}
	if Classify(u.Current, version) == None {
		return nil, fmt.Errorf("只可以更新到比 %s 新的版本", u.Current)
	}
	for i := range u.found {
		if compare(u.found[i].Tag, version) == 0 {
			return &u.found[i], nil
		}
	}
	return nil, fmt.Errorf("沒有 %s 這個版本", version)
}

// Pick checks that version (empty: the newest) can be installed, after a
// Check, and returns its tag and whether a newer one is passed over.
func (u *Updater) Pick(version string) (tag, skip string, err error) {
	u.mu.Lock()
	defer u.mu.Unlock()
	rel, err := u.pick(version)
	if err != nil {
		return "", "", err
	}
	if rel != &u.found[0] {
		skip = u.found[0].Tag
	}
	return rel.Tag, skip, nil
}

// FilesTag is the tag of the release that holds tag's server and router
// files (vpnhub-linux-*, sing-box-slim-*, OpenWrt bundles, SHA256SUMS).
func FilesTag(tag string) string { return "files-" + tag }

// Apply installs a release found by the last Check now: version, or the
// newest when that is empty.
func (u *Updater) Apply(ctx context.Context, version string) error {
	u.mu.Lock()
	rel, err := u.pick(version)
	busy := u.st.State == "installing" || u.st.State == "restarting"
	ok, reason := u.st.CanApply, u.st.Reason
	u.mu.Unlock()
	switch {
	case !ok:
		return errors.New(reason)
	case busy:
		return errors.New("正在更新")
	case err != nil:
		return err
	}
	u.set(func(s *Status) { s.State, s.Error, s.Target = "installing", "", rel.Tag })
	if err := u.install(ctx, rel); err != nil {
		u.set(func(s *Status) { s.State, s.Error = "idle", err.Error() })
		return err
	}
	u.set(func(s *Status) { s.State, s.ScheduledAt = "restarting", nil })
	log.Printf("update: installed %s, restarting", rel.Tag)
	if u.Restart != nil {
		go u.Restart()
	}
	return nil
}

// Schedule sets (or with zero time clears) the time an update to version
// (empty: the newest by then) runs.
func (u *Updater) Schedule(at time.Time, version string) {
	u.set(func(s *Status) {
		if at.IsZero() {
			s.ScheduledAt, s.Target = nil, ""
		} else {
			s.ScheduledAt, s.Target = &at, version
		}
	})
}

// Tonight is the start of the next update window.
func (u *Updater) Tonight(now time.Time) time.Time {
	return NextWindow(windowOrDefault(u.Settings().Window), now)
}

// Run checks every 6 hours, installs hotfixes right away and runs larger
// updates in the window.
func (u *Updater) Run(ctx context.Context) {
	check := time.NewTimer(2 * time.Minute)
	tick := time.NewTicker(time.Minute)
	defer check.Stop()
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-check.C:
			check.Reset(6 * time.Hour)
			st, err := u.Check(ctx)
			if err != nil || !st.CanApply || strings.HasPrefix(u.Current, "dev") {
				continue
			}
			switch {
			case st.Skip != "":
			case st.Kind == Hotfix && st.AutoHotfix && st.ScheduledAt == nil:
				if err := u.Apply(ctx, ""); err != nil {
					log.Printf("update: %v", err)
				}
			case st.Kind == Major && st.AutoMajor && st.ScheduledAt == nil:
				u.Schedule(u.Tonight(time.Now()), "")
			}
		case now := <-tick.C:
			st := u.Status()
			if st.ScheduledAt == nil || now.Before(*st.ScheduledAt) || st.State != "idle" {
				continue
			}
			if _, err := u.Check(ctx); err == nil {
				if err := u.Apply(ctx, st.Target); err != nil {
					log.Printf("update: %v", err)
					u.Schedule(time.Time{}, "")
				}
			}
		}
	}
}

// ---- install ----

// AssetName is the server archive for this build in a release's
// files-<tag> companion. Releases before v3.0.1 named it LegacyAssetName.
func AssetName() string { return "VPN-HUB-Server-Linux-" + assetArch() + ".tar.gz" }

// LegacyAssetName is the archive name build-release.sh writes, which
// releases before v3.0.1 published as is.
func LegacyAssetName() string { return "vpnhub-linux-" + assetArch() + ".tar.gz" }

func assetArch() string {
	arch := runtime.GOARCH
	variant := ""
	if bi, ok := debug.ReadBuildInfo(); ok {
		for _, s := range bi.Settings {
			if s.Key == "GOARM" || s.Key == "GOMIPS" {
				variant = s.Value
			}
		}
	}
	switch arch {
	case "arm":
		if variant == "" {
			variant = "7"
		}
		arch = "armv" + strings.Split(variant, ",")[0]
	case "mips", "mipsle":
		if variant == "" {
			variant = "hardfloat"
		}
		arch += "-" + variant
	}
	return arch
}

func (u *Updater) install(ctx context.Context, rel *release) error {
	want := AssetName()
	var assetURL, legacyURL, sumsURL string
	for _, a := range rel.Assets {
		switch a.Name {
		case want:
			assetURL = a.URL
		case LegacyAssetName():
			legacyURL = a.URL
		case "SHA256SUMS":
			sumsURL = a.URL
		}
	}
	if assetURL == "" && legacyURL != "" {
		want, assetURL = LegacyAssetName(), legacyURL
	}
	if assetURL == "" {
		return fmt.Errorf("%s 沒有 %s", rel.Tag, want)
	}
	if sumsURL == "" {
		return fmt.Errorf("%s 沒有 SHA256SUMS，為安全起見不更新", rel.Tag)
	}
	sums, err := u.download(ctx, sumsURL, 1<<20)
	if err != nil {
		return err
	}
	wantSum := ""
	sc := bufio.NewScanner(strings.NewReader(string(sums)))
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) == 2 && strings.TrimPrefix(f[1], "*") == want {
			wantSum = strings.ToLower(f[0])
		}
	}
	if wantSum == "" {
		return fmt.Errorf("SHA256SUMS 沒有 %s", want)
	}
	archive, err := u.download(ctx, assetURL, 128<<20)
	if err != nil {
		return err
	}
	got := sha256.Sum256(archive)
	if hex.EncodeToString(got[:]) != wantSum {
		return errors.New("下載檔案的 SHA256 不符，已放棄更新")
	}
	bin, err := extract(archive, "vpnhub")
	if err != nil {
		return err
	}
	exe, err := exePath()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(exe), 0o755); err != nil {
		return err
	}
	tmp := exe + ".new"
	if err := os.WriteFile(tmp, bin, 0o755); err != nil {
		return err
	}
	// Keep the old binary for a manual rollback. A container's first
	// update has none: the image's own binary stays as the fallback.
	if _, err := os.Stat(exe); err == nil {
		_ = os.Remove(exe + ".old")
		if err := os.Link(exe, exe+".old"); err != nil {
			_ = copyFile(exe, exe+".old")
		}
	}
	if err := os.Rename(tmp, exe); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func (u *Updater) download(ctx context.Context, url string, limit int64) ([]byte, error) {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	req.Header.Set("User-Agent", "vpnhub-updater")
	resp, err := u.Client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("下載失敗：%w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("下載失敗：%s", resp.Status)
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if err != nil {
		return nil, err
	}
	if int64(len(b)) > limit {
		return nil, errors.New("下載檔案過大")
	}
	return b, nil
}

func extract(archive []byte, name string) ([]byte, error) {
	gz, err := gzip.NewReader(strings.NewReader(string(archive)))
	if err != nil {
		return nil, err
	}
	tr := tar.NewReader(gz)
	for {
		h, err := tr.Next()
		if err == io.EOF {
			return nil, fmt.Errorf("壓縮檔內沒有 %s", name)
		}
		if err != nil {
			return nil, err
		}
		if filepath.Base(h.Name) == name && h.Typeflag == tar.TypeReg {
			return io.ReadAll(io.LimitReader(tr, 256<<20))
		}
	}
}

// exePath is the binary install replaces; tests point it elsewhere.
var exePath = target

// Target is the binary an update is installed to, and the one to exec
// after it: the running binary, or in a container the copy kept on the
// data volume (the image itself is read-only and replaced on every pull).
func Target() (string, error) { return exePath() }

func target() (string, error) {
	if InContainer() {
		return PersistedPath(), nil
	}
	return executable()
}

// InContainer reports whether vpnhub runs in Docker or Podman.
func InContainer() bool {
	for _, f := range []string{"/.dockerenv", "/run/.containerenv"} {
		if _, err := os.Stat(f); err == nil {
			return true
		}
	}
	return false
}

// PersistedPath is where a container keeps updated binaries: bin/vpnhub
// in the data volume, so an update survives restarts and re-creating the
// container.
func PersistedPath() string {
	dir := os.Getenv("VPNHUB_DIR")
	if dir == "" {
		dir = "/etc/vpnhub"
	}
	return filepath.Join(dir, "bin", "vpnhub")
}

// Handoff runs the updated binary the panel saved on the data volume
// when it is newer than the image's own, so a container keeps its update
// after a restart. A newer image (docker compose pull) wins over an older
// saved binary. It only returns when nothing needs to change.
func Handoff(current string) {
	if !InContainer() || os.Getenv(handoffEnv) != "" {
		return
	}
	if err := handoff(current, PersistedPath(), syscall.Exec); err != nil {
		log.Printf("update: %v", err)
	}
}

const handoffEnv = "VPNHUB_HANDOFF"

func handoff(current, saved string, execve func(string, []string, []string) error) error {
	st, err := os.Stat(saved)
	if err != nil || !st.Mode().IsRegular() {
		return nil
	}
	if self, err := executable(); err == nil {
		if ss, err := os.Stat(self); err == nil && os.SameFile(ss, st) {
			return nil
		}
	}
	v, err := binaryVersion(saved)
	if err != nil {
		return fmt.Errorf("%s: %w", saved, err)
	}
	if _, ok := parse(current); ok && compare(v, current) <= 0 {
		return nil // the image is as new or newer
	}
	if _, ok := parse(v); !ok {
		return nil
	}
	env := append(os.Environ(), handoffEnv+"=1")
	return execve(saved, append([]string{saved}, os.Args[1:]...), env)
}

// binaryVersion runs "<bin> version", which prints "vpnhub v1.2.3".
func binaryVersion(bin string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, bin, "version")
	cmd.Env = append(os.Environ(), handoffEnv+"=1")
	out, err := cmd.Output()
	if err != nil {
		return "", err
	}
	f := strings.Fields(string(out))
	if len(f) != 2 || f[0] != "vpnhub" {
		return "", fmt.Errorf("unexpected version output %q", out)
	}
	return f[1], nil
}

func executable() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(exe)
}

func copyFile(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	return os.WriteFile(dst, b, 0o755)
}

// canSelfUpdate reports whether the running binary can be replaced.
func canSelfUpdate() (bool, string) {
	if runtime.GOOS != "linux" {
		return false, "只有 Linux 版可以自動更新"
	}
	exe, err := exePath()
	if err != nil {
		return false, err.Error()
	}
	dir := filepath.Dir(exe)
	if InContainer() {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return false, "沒有權限寫入 " + dir + "（請把資料目錄掛載為可寫的 volume，或執行 docker compose pull && docker compose up -d 更新）"
		}
	}
	f, err := os.CreateTemp(dir, ".vpnhub-update-*")
	if err != nil {
		return false, "沒有權限寫入 " + dir
	}
	f.Close()
	_ = os.Remove(f.Name())
	return true, ""
}

// ---- versions ----

func parse(v string) ([3]int, bool) {
	var out [3]int
	v = strings.TrimPrefix(strings.TrimSpace(v), "v")
	if i := strings.IndexAny(v, "-+"); i >= 0 {
		return out, false // pre-releases and builds are never offered
	}
	parts := strings.Split(v, ".")
	if len(parts) != 3 {
		return out, false
	}
	for i, p := range parts {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return out, false
		}
		out[i] = n
	}
	return out, true
}

// Newest is the newest version known: the last release seen, or this
// server's own. Empty for a development build that has seen none.
func (u *Updater) Newest() string {
	latest := u.Status().Latest
	if _, ok := parse(latest); !ok || compare(u.Current, latest) > 0 {
		latest = u.Current
	}
	if _, ok := parse(latest); !ok {
		return ""
	}
	return strings.TrimPrefix(latest, "v")
}

// passClient has no limit on the whole download, only on waiting for it to
// start: a phone on a slow line may take long.
var passClient = &http.Client{Transport: &http.Transport{
	Proxy: http.ProxyFromEnvironment, ForceAttemptHTTP2: true,
	TLSHandshakeTimeout: 15 * time.Second, ResponseHeaderTimeout: 30 * time.Second, IdleConnTimeout: time.Minute,
}}

// Asset opens a file of a release (version "3.6.1"; empty: the newest) for
// passing on. rng is the Range header of a download that goes on.
func (u *Updater) Asset(ctx context.Context, version, name, rng string) (*http.Response, error) {
	where := u.Releases + "/latest/download/"
	if version != "" {
		if _, ok := parse(version); !ok {
			return nil, fmt.Errorf("版本不正確：%s", version)
		}
		where = u.Releases + "/download/v" + strings.TrimPrefix(version, "v") + "/"
	}
	if !strings.HasPrefix(name, "VPN-HUB-Client-") { // in the files-<tag> release
		if version == "" {
			return nil, errors.New("要指明版本")
		}
		where = u.Releases + "/download/files-v" + strings.TrimPrefix(version, "v") + "/"
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, where+url.PathEscape(name), nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "vpnhub-updater")
	req.Header.Set("Accept-Encoding", "identity")
	if rng != "" {
		req.Header.Set("Range", rng)
	}
	return passClient.Do(req)
}

// Older says whether version a comes before b; false if either is none.
func Older(a, b string) bool {
	_, x := parse(a)
	_, y := parse(b)
	return x && y && compare(a, b) < 0
}

// MinVersion checks the oldest app version an admin allows, and returns it
// without the "v". One that is not out yet would lock everyone out.
func MinVersion(v, newest string) (string, error) {
	v = strings.TrimPrefix(strings.TrimSpace(v), "v")
	if v == "" {
		return "", nil
	}
	if _, ok := parse(v); !ok {
		return "", fmt.Errorf("App 最低版本要寫成 3.6.1 這樣")
	}
	if newest != "" && compare(v, newest) > 0 {
		return "", fmt.Errorf("App 最低版本 %s 還未推出，最新是 %s", v, newest)
	}
	return v, nil
}

func compare(a, b string) int {
	x, _ := parse(a)
	y, _ := parse(b)
	for i := range x {
		if x[i] != y[i] {
			if x[i] < y[i] {
				return -1
			}
			return 1
		}
	}
	return 0
}

// Classify says what moving from current to latest is. A development
// build (no version) treats any release as a major update.
func Classify(current, latest string) string {
	l, ok := parse(latest)
	if !ok {
		return None
	}
	c, ok := parse(current)
	if !ok {
		return Major
	}
	if compare(latest, current) <= 0 {
		return None
	}
	if l[0] == c[0] && l[1] == c[1] {
		return Hotfix
	}
	return Major
}

// ---- window ----

func windowOrDefault(w string) string {
	if _, _, ok := parseWindow(w); ok {
		return w
	}
	return "03:00-05:00"
}

func parseWindow(w string) (start, end time.Duration, ok bool) {
	a, b, found := strings.Cut(strings.TrimSpace(w), "-")
	if !found {
		return 0, 0, false
	}
	p := func(s string) (time.Duration, bool) {
		t, err := time.Parse("15:04", strings.TrimSpace(s))
		if err != nil {
			return 0, false
		}
		return time.Duration(t.Hour())*time.Hour + time.Duration(t.Minute())*time.Minute, true
	}
	start, ok1 := p(a)
	end, ok2 := p(b)
	return start, end, ok1 && ok2
}

// NextWindow is now if now is inside the window, else the window's next
// start, in now's location.
func NextWindow(w string, now time.Time) time.Time {
	start, end, ok := parseWindow(w)
	if !ok {
		start, end, _ = parseWindow("03:00-05:00")
	}
	day := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, now.Location())
	since := now.Sub(day)
	inside := since >= start && since < end
	if end <= start { // window spans midnight, e.g. 23:00-02:00
		inside = since >= start || since < end
	}
	if inside {
		return now
	}
	s := day.Add(start)
	if !s.After(now) {
		s = s.AddDate(0, 0, 1)
	}
	return s
}
