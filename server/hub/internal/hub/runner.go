package hub

import (
	"context"
	"fmt"
	"log"
	"os"
	"os/exec"
	"sync"
	"syscall"
	"time"
)

// Runner supervises a sing-box process.
type Runner struct {
	Bin     string
	Config  string
	WorkDir string

	mu      sync.Mutex
	cmd     *exec.Cmd
	started time.Time
	exits   int
	lastErr string
}

// RunnerStatus is reported by the panel.
type RunnerStatus struct {
	Running  bool      `json:"running"`
	PID      int       `json:"pid"`
	Since    time.Time `json:"since"`
	Restarts int       `json:"restarts"`
	LastErr  string    `json:"last_error,omitempty"`
}

// Check validates a config file with `sing-box check`.
func (r *Runner) Check(path string) error {
	out, err := exec.Command(r.Bin, "check", "-c", path, "-D", r.WorkDir).CombinedOutput()
	if err != nil {
		return fmt.Errorf("sing-box check: %v: %s", err, out)
	}
	return nil
}

// Run keeps sing-box running until ctx is cancelled.
func (r *Runner) Run(ctx context.Context) {
	backoff := time.Second
	for ctx.Err() == nil {
		cmd := exec.Command(r.Bin, "run", "-c", r.Config, "-D", r.WorkDir)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		cmd.SysProcAttr = sysProcAttr()
		if err := cmd.Start(); err != nil {
			r.setErr(err.Error())
			log.Printf("sing-box start: %v", err)
		} else {
			r.mu.Lock()
			r.cmd, r.started = cmd, time.Now()
			r.mu.Unlock()
			done := make(chan error, 1)
			go func() { done <- cmd.Wait() }()
			select {
			case <-ctx.Done():
				_ = cmd.Process.Signal(syscall.SIGTERM)
				select {
				case <-done:
				case <-time.After(5 * time.Second):
					_ = cmd.Process.Kill()
				}
				return
			case err := <-done:
				r.mu.Lock()
				r.cmd = nil
				r.exits++
				r.mu.Unlock()
				msg := fmt.Sprintf("sing-box exited: %v", err)
				r.setErr(msg)
				log.Print(msg)
				if time.Since(r.started) > time.Minute {
					backoff = time.Second
				}
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(backoff):
		}
		if backoff < 30*time.Second {
			backoff *= 2
		}
	}
}

func (r *Runner) setErr(s string) {
	r.mu.Lock()
	r.lastErr = s
	r.mu.Unlock()
}

// Reload asks sing-box to reload its configuration (SIGHUP).
func (r *Runner) Reload() error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.cmd == nil || r.cmd.Process == nil {
		return nil // will pick the new config up when (re)started
	}
	return r.cmd.Process.Signal(syscall.SIGHUP)
}

// Status returns the process state.
func (r *Runner) Status() RunnerStatus {
	r.mu.Lock()
	defer r.mu.Unlock()
	st := RunnerStatus{Restarts: r.exits, LastErr: r.lastErr}
	if r.cmd != nil && r.cmd.Process != nil {
		st.Running, st.PID, st.Since = true, r.cmd.Process.Pid, r.started
	}
	return st
}
