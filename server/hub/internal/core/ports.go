package core

import (
	"crypto/rand"
	"fmt"
	"math/big"
	"sort"
	"time"
)

// portKey is "tcp/12345".
func portKey(l4 string, port int) string { return fmt.Sprintf("%s/%d", l4, port) }

// usedPorts collects every public port (current and retired, including the
// protocol being rotated so new ports never equal old ones) and the internal
// ports. Ports are reserved on both transports to keep things simple.
func usedPorts(s *Settings, st *State) map[string]bool {
	used := map[string]bool{}
	for _, pi := range s.Protos() {
		used[portKey("tcp", pi.Internal)] = true
		used[portKey("udp", pi.Internal)] = true
	}
	for _, ps := range st.Ports {
		for _, list := range [][]PortRange{ps.Current, ps.Retired} {
			for _, r := range list {
				for p := r.Start; p <= r.End; p++ {
					used[portKey("tcp", p)] = true
					used[portKey("udp", p)] = true
				}
			}
		}
	}
	return used
}

func randInt(min, max int) int {
	n, err := rand.Int(rand.Reader, big.NewInt(int64(max-min+1)))
	if err != nil {
		panic(err)
	}
	return min + int(n.Int64())
}

type allocator struct {
	s       *Settings
	used    map[string]bool
	burned  map[string]time.Time
	exclude map[int]bool
	now     time.Time
}

func newAllocator(s *Settings, st *State, now time.Time) *allocator {
	a := &allocator{s: s, used: usedPorts(s, st), burned: st.Burned, exclude: map[int]bool{}, now: now}
	for _, p := range s.Rotation.ExcludePorts {
		a.exclude[p] = true
	}
	if _, port, err := splitHostPortLoose(s.Panel.Listen); err == nil {
		a.exclude[port] = true
	}
	return a
}

func (a *allocator) free(p int, l4 []string) bool {
	if a.exclude[p] {
		return false
	}
	for _, t := range l4 {
		k := portKey(t, p)
		if a.used[k] {
			return false
		}
		if until, ok := a.burned[k]; ok && a.now.Before(until) {
			return false
		}
	}
	return true
}

func (a *allocator) take(start, end int) {
	for p := start; p <= end; p++ {
		a.used[portKey("tcp", p)] = true
		a.used[portKey("udp", p)] = true
	}
}

func (a *allocator) single(l4 []string) (int, error) {
	r := a.s.Rotation
	for i := 0; i < 5000; i++ {
		p := randInt(r.PortMin, r.PortMax)
		if a.free(p, l4) {
			a.take(p, p)
			return p, nil
		}
	}
	return 0, fmt.Errorf("no free port in %d-%d", r.PortMin, r.PortMax)
}

func (a *allocator) hopRange(l4 []string, size int) (int, int, error) {
	r := a.s.Rotation
	for i := 0; i < 2000; i++ {
		start := randInt(r.PortMin, r.PortMax-size+1)
		end := start + size - 1
		ok := true
		for p := start; p <= end && ok; p++ {
			ok = a.free(p, l4)
		}
		if ok {
			a.take(start, end)
			return start, end, nil
		}
	}
	return 0, 0, fmt.Errorf("no free hopping range of %d ports", size)
}

// Rotate assigns new public ports to proto. The previous ports are kept as
// retired until now+grace (or now+0 when immediate is true, e.g. the port is
// known to be blocked; it still stays one minute to avoid cutting sessions
// mid-refresh).
// ReportGrace is how long the old ports stay open after a rotation
// triggered by a block report (clients refresh at least hourly).
const ReportGrace = 3 * time.Hour

func Rotate(s *Settings, st *State, proto Proto, now time.Time, immediate bool) error {
	pi, ok := s.ProtoInfoOf(proto)
	if !ok {
		return fmt.Errorf("unknown protocol %q", proto)
	}
	if st.Ports == nil {
		st.Ports = map[Proto]*PortState{}
	}
	ps := st.Ports[proto]
	if ps == nil {
		ps = &PortState{}
		st.Ports[proto] = ps
	}
	a := newAllocator(s, st, now)
	var next []PortRange
	if pi.Hop {
		start, end, err := a.hopRange(pi.L4, s.Rotation.HopRangeSize)
		if err != nil {
			return err
		}
		next = append(next, PortRange{Start: start, End: end, Since: now})
	} else {
		for i := 0; i < s.Rotation.PortsPerProtocol; i++ {
			p, err := a.single(pi.L4)
			if err != nil {
				return err
			}
			next = append(next, PortRange{Start: p, End: p, Since: now})
		}
	}
	grace := s.Rotation.Grace.D()
	if immediate && grace > ReportGrace {
		// After a block report: shorter, but long enough for every other
		// client to fetch the new ports first. The port may be blocked only
		// on the reporter's network, so closing it at once would cut off
		// everyone else who is still using it.
		grace = ReportGrace
	}
	exp := now.Add(grace)
	for _, r := range ps.Current {
		r.ExpiresAt = &exp
		ps.Retired = append(ps.Retired, r)
	}
	ps.Current = next
	ps.LastRotated = now
	return nil
}

// EnsurePorts makes sure every enabled protocol has current public ports
// (or fixes the shape after settings changes). It returns true if changed.
func EnsurePorts(s *Settings, st *State, now time.Time) (bool, error) {
	changed := false
	for _, pi := range s.Protos() {
		if !pi.Enabled {
			continue
		}
		ps := st.Ports[pi.Proto]
		need := ps == nil || len(ps.Current) == 0
		if !need {
			if pi.Hop {
				need = len(ps.Current) != 1 || ps.Current[0].End-ps.Current[0].Start+1 != s.Rotation.HopRangeSize
			} else {
				need = len(ps.Current) != s.Rotation.PortsPerProtocol || !ps.Current[0].Single()
			}
		}
		if need {
			if err := Rotate(s, st, pi.Proto, now, false); err != nil {
				return changed, err
			}
			changed = true
		}
	}
	return changed, nil
}

// PruneExpired removes retired ports past their expiry and stale burns.
func PruneExpired(st *State, now time.Time) bool {
	changed := false
	for _, ps := range st.Ports {
		keep := ps.Retired[:0]
		for _, r := range ps.Retired {
			if r.ExpiresAt != nil && now.After(*r.ExpiresAt) {
				changed = true
				continue
			}
			keep = append(keep, r)
		}
		ps.Retired = keep
	}
	for k, until := range st.Burned {
		if now.After(until) {
			delete(st.Burned, k)
			changed = true
		}
	}
	return changed
}

// NextExpiry returns the earliest retired-port expiry, or zero.
func NextExpiry(st *State) time.Time {
	var t time.Time
	for _, ps := range st.Ports {
		for _, r := range ps.Retired {
			if r.ExpiresAt != nil && (t.IsZero() || r.ExpiresAt.Before(t)) {
				t = *r.ExpiresAt
			}
		}
	}
	return t
}

// Burn marks a port as blocked so the allocator avoids it.
func Burn(s *Settings, st *State, proto Proto, port int, now time.Time) {
	pi, ok := s.ProtoInfoOf(proto)
	if !ok {
		return
	}
	if st.Burned == nil {
		st.Burned = map[string]time.Time{}
	}
	for _, l4 := range pi.L4 {
		st.Burned[portKey(l4, port)] = now.Add(s.Rotation.BurnFor.D())
	}
}

// OwnsPort reports whether port is currently a public port of proto.
func OwnsPort(st *State, proto Proto, port int) bool {
	ps := st.Ports[proto]
	if ps == nil {
		return false
	}
	for _, r := range ps.Current {
		if port >= r.Start && port <= r.End {
			return true
		}
	}
	return false
}

// Redirect maps a public port (range) to an internal port.
type Redirect struct {
	L4       string
	Start    int
	End      int
	Internal int
	Proto    Proto
}

// Redirects computes the firewall redirect table for all enabled protocols.
func Redirects(s *Settings, st *State) []Redirect {
	var out []Redirect
	for _, pi := range s.Protos() {
		ps := st.Ports[pi.Proto]
		if !pi.Enabled || ps == nil {
			continue
		}
		for _, list := range [][]PortRange{ps.Current, ps.Retired} {
			for _, r := range list {
				for _, l4 := range pi.L4 {
					out = append(out, Redirect{L4: l4, Start: r.Start, End: r.End, Internal: pi.Internal, Proto: pi.Proto})
				}
			}
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].L4 != out[j].L4 {
			return out[i].L4 < out[j].L4
		}
		return out[i].Start < out[j].Start
	})
	return out
}

func splitHostPortLoose(addr string) (string, int, error) {
	var host string
	var port int
	for i := len(addr) - 1; i >= 0; i-- {
		if addr[i] == ':' {
			host = addr[:i]
			_, err := fmt.Sscanf(addr[i+1:], "%d", &port)
			return host, port, err
		}
	}
	return "", 0, fmt.Errorf("no port in %q", addr)
}
