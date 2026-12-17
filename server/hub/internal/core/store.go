package core

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/netip"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

// Store persists Settings (config.json) and State (state.json) in a directory.
// All access goes through Read/Update which hold the lock.
type Store struct {
	dir      string
	mu       sync.RWMutex
	settings *Settings
	state    *State
}

const stateVersion = 1

// SettingsPath / StatePath return file locations.
func (s *Store) SettingsPath() string { return filepath.Join(s.dir, "config.json") }
func (s *Store) StatePath() string    { return filepath.Join(s.dir, "state.json") }
func (s *Store) Dir() string          { return s.dir }

// Exists reports whether an installation exists in dir.
func Exists(dir string) bool {
	_, err := os.Stat(filepath.Join(dir, "state.json"))
	return err == nil
}

// Init creates a new installation. adminPass may be empty to generate one;
// the plain admin password is returned.
func Init(dir string, s *Settings, adminUser, adminPass string) (*Store, string, error) {
	if Exists(dir) {
		return nil, "", fmt.Errorf("%s already initialised", dir)
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, "", err
	}
	if err := s.Validate(); err != nil {
		return nil, "", err
	}
	keys, err := GenerateServerKeys(s)
	if err != nil {
		return nil, "", err
	}
	if adminPass == "" {
		adminPass = RandomString(16)
	}
	if adminUser == "" {
		adminUser = "admin"
	}
	st := &State{
		Version:       stateVersion,
		AdminUser:     adminUser,
		AdminPassHash: HashPassword(adminPass),
		SessionSecret: RandomString(48),
		Keys:          keys,
		Ports:         map[Proto]*PortState{},
		Burned:        map[string]time.Time{},
	}
	now := time.Now()
	if _, err := EnsurePorts(s, st, now); err != nil {
		return nil, "", err
	}
	st.NextRotation = now.Add(s.Rotation.Interval.D())
	store := &Store{dir: dir, settings: s, state: st}
	if err := store.saveLocked(); err != nil {
		return nil, "", err
	}
	return store, adminPass, nil
}

// Open loads an existing installation.
func Open(dir string) (*Store, error) {
	s := DefaultSettings()
	b, err := os.ReadFile(filepath.Join(dir, "config.json"))
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(b, s); err != nil {
		return nil, fmt.Errorf("config.json: %w", err)
	}
	st := &State{}
	b, err = os.ReadFile(filepath.Join(dir, "state.json"))
	if err != nil {
		return nil, err
	}
	if err := json.Unmarshal(b, st); err != nil {
		return nil, fmt.Errorf("state.json: %w", err)
	}
	if st.Ports == nil {
		st.Ports = map[Proto]*PortState{}
	}
	if st.Burned == nil {
		st.Burned = map[string]time.Time{}
	}
	return &Store{dir: dir, settings: s, state: st}, nil
}

func writeAtomic(path string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, append(b, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func (s *Store) saveLocked() error {
	if err := writeAtomic(s.SettingsPath(), s.settings); err != nil {
		return err
	}
	return writeAtomic(s.StatePath(), s.state)
}

// Read runs f with a consistent read-only view.
func (s *Store) Read(f func(*Settings, *State)) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	f(s.settings, s.state)
}

// Update runs f under the write lock and saves if it returns nil.
// On error the in-memory state is restored.
func (s *Store) Update(f func(*Settings, *State) error) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	setBak, stBak, err := s.snapshot()
	if err != nil {
		return err
	}
	if err := f(s.settings, s.state); err != nil {
		s.settings, s.state = setBak, stBak
		return err
	}
	if err := s.settings.Validate(); err != nil {
		s.settings, s.state = setBak, stBak
		return err
	}
	return s.saveLocked()
}

func (s *Store) snapshot() (*Settings, *State, error) {
	a, err := json.Marshal(s.settings)
	if err != nil {
		return nil, nil, err
	}
	b, err := json.Marshal(s.state)
	if err != nil {
		return nil, nil, err
	}
	set := DefaultSettings()
	st := &State{}
	if err := json.Unmarshal(a, set); err != nil {
		return nil, nil, err
	}
	if err := json.Unmarshal(b, st); err != nil {
		return nil, nil, err
	}
	return set, st, nil
}

// ---- users ----

var ErrNotFound = errors.New("not found")

// FindUser returns a user by id, name or token.
func (st *State) FindUser(key string) *User {
	for _, u := range st.Users {
		if u.ID == key || u.Name == key || u.Token == key {
			return u
		}
	}
	return nil
}

// nextWGAddress returns the next free /32 inside the WireGuard subnet.
func nextWGAddress(s *Settings, st *State) (string, error) {
	pfx, err := netip.ParsePrefix(s.Protocols.WireGuard.Subnet)
	if err != nil {
		return "", err
	}
	used := map[netip.Addr]bool{}
	for _, u := range st.Users {
		if p, err := netip.ParsePrefix(u.WGAddress); err == nil {
			used[p.Addr()] = true
		}
	}
	a := pfx.Masked().Addr().Next().Next() // .1 is the server
	for ; pfx.Contains(a); a = a.Next() {
		if !used[a] && a.Next().IsValid() && pfx.Contains(a.Next()) { // skip broadcast
			return netip.PrefixFrom(a, 32).String(), nil
		}
	}
	return "", fmt.Errorf("wireguard subnet %s is full", pfx)
}

func validName(n string) error {
	if n == "" || len(n) > 32 {
		return fmt.Errorf("user name must be 1-32 characters")
	}
	for _, r := range n {
		if !(r == '-' || r == '_' || r == '.' || r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r > 127) {
			return fmt.Errorf("user name may only contain letters, digits, - _ .")
		}
	}
	return nil
}

// AddUser creates a user with fresh credentials.
func AddUser(s *Settings, st *State, name, note string, expires *time.Time) (*User, error) {
	name = strings.TrimSpace(name)
	if err := validName(name); err != nil {
		return nil, err
	}
	for _, u := range st.Users {
		if strings.EqualFold(u.Name, name) {
			return nil, fmt.Errorf("user %q already exists", name)
		}
	}
	u := &User{
		ID:        RandomString(8),
		Name:      name,
		Note:      note,
		Enabled:   true,
		CreatedAt: time.Now().UTC(),
		ExpiresAt: expires,
	}
	if err := ResetCredentials(s, st, u); err != nil {
		return nil, err
	}
	st.Users = append(st.Users, u)
	return u, nil
}

// ResetCredentials regenerates every secret of u (keeps the WG address).
func ResetCredentials(s *Settings, st *State, u *User) error {
	u.Token = RandomString(32)
	u.UUID = NewUUID()
	u.SSKey = SSKey(s.Protocols.SS.Method)
	u.Password = RandomString(20)
	u.WGPrivateKey, u.WGPublicKey = WireGuardKeyPair()
	u.WGPresharedKey = WireGuardPSK()
	if u.WGAddress == "" {
		addr, err := nextWGAddress(s, st)
		if err != nil {
			return err
		}
		u.WGAddress = addr
	}
	return nil
}

// AssignWGAddress gives u a fresh address inside the WireGuard subnet.
func AssignWGAddress(s *Settings, st *State, u *User) error {
	u.WGAddress = ""
	addr, err := nextWGAddress(s, st)
	if err != nil {
		return err
	}
	u.WGAddress = addr
	return nil
}

// WireGuardPSK returns a random base64 preshared key.
func WireGuardPSK() string {
	k, _ := WireGuardKeyPair()
	return k
}

// DeleteUser removes a user.
func DeleteUser(st *State, key string) error {
	for i, u := range st.Users {
		if u.ID == key || u.Name == key {
			st.Users = append(st.Users[:i], st.Users[i+1:]...)
			return nil
		}
	}
	return ErrNotFound
}

// ActiveUsers returns enabled, non-expired users sorted by name.
func ActiveUsers(st *State, now time.Time) []*User {
	var out []*User
	for _, u := range st.Users {
		if u.Active(now) {
			out = append(out, u)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// AddReport records a blocked-port report (bounded history).
func AddReport(st *State, r Report) {
	st.Reports = append(st.Reports, r)
	if len(st.Reports) > 500 {
		st.Reports = st.Reports[len(st.Reports)-500:]
	}
}

// DistinctReporters counts users reporting proto/port since t.
func DistinctReporters(st *State, proto Proto, port int, since time.Time) int {
	return DistinctReportersOf(st, ReportPort, proto, port, since)
}

// DistinctReportersOf counts users who sent a report of kind for proto
// (and port, when port > 0) since t.
func DistinctReportersOf(st *State, kind ReportKind, proto Proto, port int, since time.Time) int {
	seen := map[string]bool{}
	for _, r := range st.Reports {
		if r.KindOrPort() != kind || r.Proto != proto || !r.Time.After(since) {
			continue
		}
		if port > 0 && r.Port != port {
			continue
		}
		seen[r.UserID] = true
	}
	return len(seen)
}

// RecentDuplicate reports whether the same user already sent the same
// report within d (clients retry; one report per incident is enough).
func RecentDuplicate(st *State, r Report, d time.Duration) bool {
	for i := len(st.Reports) - 1; i >= 0; i-- {
		o := st.Reports[i]
		if r.Time.Sub(o.Time) > d {
			break
		}
		if o.UserID == r.UserID && o.KindOrPort() == r.KindOrPort() && o.Proto == r.Proto && o.Port == r.Port {
			return true
		}
	}
	return false
}
