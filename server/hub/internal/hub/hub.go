// Package hub ties the store, sing-box process, firewall and the rotation
// scheduler together.
package hub

import (
	"bytes"
	"context"
	"crypto/sha256"
	"fmt"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/firewall"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
)

// Hub is the running control plane.
type Hub struct {
	Store  *core.Store
	Runner *Runner
	FW     firewall.Backend

	applyMu    sync.Mutex
	lastConfig [32]byte
	lastPlan   string
	lastFWErr  string
	wake       chan struct{}
}

// New builds a hub for an opened store.
func New(store *core.Store) (*Hub, error) {
	var set core.Settings
	store.Read(func(s *core.Settings, _ *core.State) { set = *s })
	fw, err := firewall.New(set.Firewall.Backend)
	if err != nil {
		return nil, err
	}
	bin := set.SingBox.Path
	if bin == "" {
		bin = "sing-box"
	}
	return &Hub{
		Store: store,
		FW:    fw,
		Runner: &Runner{
			Bin:     bin,
			Config:  filepath.Join(store.Dir(), "sing-box.json"),
			WorkDir: store.Dir(),
		},
		wake: make(chan struct{}, 1),
	}, nil
}

// Apply renders the sing-box config and firewall rules and activates them
// when they changed.
func (h *Hub) Apply() error {
	h.applyMu.Lock()
	defer h.applyMu.Unlock()
	var cfg []byte
	var plan firewall.Plan
	var set core.Settings
	var err error
	h.Store.Read(func(s *core.Settings, st *core.State) {
		set = *s
		cfg, err = gen.ServerConfig(s, st, time.Now())
		plan = firewall.BuildPlan(s, st)
	})
	if err != nil {
		return err
	}

	// Firewall first: new public ports must work before clients learn them.
	planKey := fmt.Sprintf("%v", plan)
	if planKey != h.lastPlan {
		if err := h.FW.Apply(plan); err != nil {
			h.lastFWErr = err.Error()
			log.Printf("firewall (%s): %v", h.FW.Name(), err)
		} else {
			h.lastPlan, h.lastFWErr = planKey, ""
			log.Printf("firewall (%s): %d redirects applied", h.FW.Name(), len(plan.Redirects))
		}
	}

	sum := sha256.Sum256(cfg)
	if sum == h.lastConfig {
		return nil
	}
	tmp := h.Runner.Config + ".new"
	if err := os.WriteFile(tmp, cfg, 0o600); err != nil {
		return err
	}
	if _, lookErr := exec.LookPath(h.Runner.Bin); lookErr == nil {
		if err := h.Runner.Check(tmp); err != nil {
			return err
		}
	}
	if old, err := os.ReadFile(h.Runner.Config); err == nil && bytes.Equal(old, cfg) {
		_ = os.Remove(tmp)
		h.lastConfig = sum
		return nil
	}
	if err := os.Rename(tmp, h.Runner.Config); err != nil {
		return err
	}
	h.lastConfig = sum
	if set.SingBox.Manage {
		return h.Runner.Reload()
	}
	if set.SingBox.ReloadCommand != "" {
		out, err := exec.Command("/bin/sh", "-c", set.SingBox.ReloadCommand).CombinedOutput()
		if err != nil {
			return fmt.Errorf("reload command: %v: %s", err, out)
		}
	}
	return nil
}

// Kick asks the scheduler loop to run soon.
func (h *Hub) Kick() {
	select {
	case h.wake <- struct{}{}:
	default:
	}
}

// Run starts sing-box (when managed) and the scheduler until ctx ends.
func (h *Hub) Run(ctx context.Context) error {
	if err := h.tick(time.Now()); err != nil {
		return err
	}
	var set core.Settings
	h.Store.Read(func(s *core.Settings, _ *core.State) { set = *s })
	if set.SingBox.Manage {
		go h.Runner.Run(ctx)
	}
	t := time.NewTicker(30 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-t.C:
		case <-h.wake:
		}
		if err := h.tick(time.Now()); err != nil {
			log.Printf("scheduler: %v", err)
		}
	}
}

// tick performs scheduled rotation, prunes expired ports and applies.
func (h *Hub) tick(now time.Time) error {
	err := h.Store.Update(func(s *core.Settings, st *core.State) error {
		if _, err := core.EnsurePorts(s, st, now); err != nil {
			return err
		}
		if s.Rotation.Enabled && !s.DirectMode() && !st.NextRotation.IsZero() && !now.Before(st.NextRotation) {
			if err := rotateAll(s, st, now); err != nil {
				return err
			}
			log.Printf("rotation: scheduled rotation done")
		}
		if st.NextRotation.IsZero() || !s.Rotation.Enabled {
			st.NextRotation = now.Add(s.Rotation.Interval.D())
		}
		core.PruneExpired(st, now)
		return nil
	})
	if err != nil {
		return err
	}
	return h.Apply()
}

func rotateAll(s *core.Settings, st *core.State, now time.Time) error {
	for _, pi := range s.Protos() {
		if !pi.Enabled {
			continue
		}
		if err := core.Rotate(s, st, pi.Proto, now, false); err != nil {
			return err
		}
	}
	st.NextRotation = now.Add(s.Rotation.Interval.D())
	return nil
}

// RotateNow rotates one protocol (or all when proto is empty).
func (h *Hub) RotateNow(proto core.Proto) error {
	now := time.Now()
	err := h.Store.Update(func(s *core.Settings, st *core.State) error {
		if proto == "" {
			return rotateAll(s, st, now)
		}
		return core.Rotate(s, st, proto, now, false)
	})
	if err != nil {
		return err
	}
	log.Printf("rotation: manual rotation of %q", proto)
	return h.Apply()
}

// ReportBlocked records a client report and rotates if warranted.
// It returns true when a rotation happened.
func (h *Hub) ReportBlocked(u *core.User, proto core.Proto, port int, ip string) (bool, error) {
	now := time.Now()
	rotated := false
	err := h.Store.Update(func(s *core.Settings, st *core.State) error {
		if !core.OwnsPort(st, proto, port) {
			return fmt.Errorf("port %d is not a current %s port", port, proto)
		}
		core.AddReport(st, core.Report{Time: now, UserID: u.ID, Proto: proto, Port: port, IP: ip})
		r := s.Rotation
		if !r.AutoRotateOnReport {
			return nil
		}
		ps := st.Ports[proto]
		if now.Sub(ps.LastRotated) < r.MinRotateGap.D() {
			return nil
		}
		if core.DistinctReporters(st, proto, port, ps.LastRotated) < max(1, r.ReportThreshold) {
			return nil
		}
		core.Burn(s, st, proto, port, now)
		if err := core.Rotate(s, st, proto, now, true); err != nil {
			return err
		}
		rotated = true
		return nil
	})
	if err != nil {
		return false, err
	}
	if rotated {
		log.Printf("rotation: %s port %d reported blocked, rotated", proto, port)
		return true, h.Apply()
	}
	return false, nil
}

// FirewallError returns the last firewall error, if any.
func (h *Hub) FirewallError() string {
	h.applyMu.Lock()
	defer h.applyMu.Unlock()
	return h.lastFWErr
}

// Touch updates a user's last-seen time without forcing a config reload.
func (h *Hub) Touch(userID string) {
	now := time.Now().UTC().Truncate(time.Minute)
	_ = h.Store.Update(func(_ *core.Settings, st *core.State) error {
		if u := st.FindUser(userID); u != nil {
			if u.LastSeen != nil && u.LastSeen.Equal(now) {
				return nil
			}
			u.LastSeen = &now
		}
		return nil
	})
}
