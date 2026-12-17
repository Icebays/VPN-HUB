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
	Stats  *Stats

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
		Stats: NewStats(store),
		wake:  make(chan struct{}, 1),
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
	// Run returns only after sing-box has stopped, so a restart (self
	// update) never races the old sing-box for its ports.
	runnerDone := make(chan struct{})
	if set.SingBox.Manage {
		go func() { h.Runner.Run(ctx); close(runnerDone) }()
	} else {
		close(runnerDone)
	}
	statsDone := make(chan struct{})
	go func() { h.Stats.Run(ctx, 2*time.Second); close(statsDone) }()
	t := time.NewTicker(30 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			<-runnerDone
			<-statsDone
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

// ReportResult tells a client what the hub did with its report.
type ReportResult struct {
	Accepted bool `json:"accepted"`
	Rotated  bool `json:"rotated"`
}

// ReportBlocked handles a client report (see core.ReportKind). Port and
// protocol reports rotate the affected public ports once enough distinct
// users agree; server reports are only recorded for the admin.
func (h *Hub) ReportBlocked(u *core.User, rep core.Report) (ReportResult, error) {
	now := time.Now()
	rep.Time, rep.UserID = now, u.ID
	var res ReportResult
	err := h.Store.Update(func(s *core.Settings, st *core.State) error {
		kind := rep.KindOrPort()
		switch kind {
		case core.ReportPort:
			if !core.OwnsPort(st, rep.Proto, rep.Port) {
				return fmt.Errorf("port %d is not a current %s port", rep.Port, rep.Proto)
			}
		case core.ReportProtocol:
			if st.Ports[rep.Proto] == nil {
				return fmt.Errorf("unknown protocol %q", rep.Proto)
			}
		case core.ReportServer:
			rep.Proto, rep.Port = "", 0
		default:
			return fmt.Errorf("unknown report kind %q", rep.Kind)
		}
		if core.RecentDuplicate(st, rep, 5*time.Minute) {
			return nil
		}
		core.AddReport(st, rep)
		res.Accepted = true
		r := s.Rotation
		if kind == core.ReportServer || !r.AutoRotateOnReport || s.DirectMode() {
			return nil
		}
		ps := st.Ports[rep.Proto]
		if now.Sub(ps.LastRotated) < r.MinRotateGap.D() {
			return nil
		}
		port := rep.Port
		if kind == core.ReportProtocol {
			port = 0
		}
		if core.DistinctReportersOf(st, kind, rep.Proto, port, ps.LastRotated) < max(1, r.ReportThreshold) {
			return nil
		}
		if kind == core.ReportPort {
			// A blocked port stays blocked: never hand it out again soon.
			core.Burn(s, st, rep.Proto, rep.Port, now)
		}
		if err := core.Rotate(s, st, rep.Proto, now, true); err != nil {
			return err
		}
		res.Rotated = true
		return nil
	})
	if err != nil {
		return ReportResult{}, err
	}
	if res.Rotated {
		log.Printf("rotation: %s %s reported blocked (port %d), rotated", rep.Proto, rep.KindOrPort(), rep.Port)
		return res, h.Apply()
	}
	return res, nil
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
