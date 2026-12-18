package core

import (
	"testing"
	"time"
)

func testSetup(t *testing.T) (*Settings, *State) {
	t.Helper()
	s := DefaultSettings()
	s.PublicHost = "203.0.113.1"
	st := &State{Ports: map[Proto]*PortState{}, Burned: map[string]time.Time{}}
	if _, err := EnsurePorts(s, st, time.Now()); err != nil {
		t.Fatal(err)
	}
	return s, st
}

func TestEnsurePortsShapes(t *testing.T) {
	s, st := testSetup(t)
	for _, pi := range s.Protos() {
		ps := st.Ports[pi.Proto]
		if pi.Hop {
			if len(ps.Current) != 1 || ps.Current[0].End-ps.Current[0].Start+1 != s.Rotation.HopRangeSize {
				t.Errorf("%s: bad hop range %+v", pi.Proto, ps.Current)
			}
			continue
		}
		if len(ps.Current) != s.Rotation.PortsPerProtocol {
			t.Errorf("%s: want %d ports, got %d", pi.Proto, s.Rotation.PortsPerProtocol, len(ps.Current))
		}
	}
}

func TestNoOverlapAndRotation(t *testing.T) {
	s, st := testSetup(t)
	now := time.Now()
	for i := 0; i < 20; i++ {
		for _, p := range AllProtos {
			if err := Rotate(s, st, p, now, false); err != nil {
				t.Fatal(err)
			}
		}
		seen := map[int]Proto{}
		for p, ps := range st.Ports {
			for _, list := range [][]PortRange{ps.Current, ps.Retired} {
				for _, r := range list {
					if r.Start < s.Rotation.PortMin || r.End > s.Rotation.PortMax {
						t.Fatalf("%s: %v out of range", p, r)
					}
					for x := r.Start; x <= r.End; x++ {
						if o, ok := seen[x]; ok {
							t.Fatalf("port %d used by %s and %s", x, o, p)
						}
						seen[x] = p
					}
				}
			}
		}
		now = now.Add(s.Rotation.Grace.D() / 2)
		PruneExpired(st, now)
	}
}

func TestPruneAndBurn(t *testing.T) {
	s, st := testSetup(t)
	now := time.Now()
	old := st.Ports[ProtoVLESS].Current[0].Start
	Burn(s, st, ProtoVLESS, old, now)
	if err := Rotate(s, st, ProtoVLESS, now, true); err != nil {
		t.Fatal(err)
	}
	if len(st.Ports[ProtoVLESS].Retired) != 2 {
		t.Fatalf("want 2 retired, got %d", len(st.Ports[ProtoVLESS].Retired))
	}
	// Other clients keep the old ports until they have fetched new ones.
	PruneExpired(st, now.Add(time.Hour))
	if len(st.Ports[ProtoVLESS].Retired) != 2 {
		t.Fatalf("report rotation must keep the old ports for a while")
	}
	PruneExpired(st, now.Add(ReportGrace+time.Minute))
	if len(st.Ports[ProtoVLESS].Retired) != 0 {
		t.Fatalf("report rotation should expire after ReportGrace")
	}
	a := newAllocator(s, st, now)
	if a.free(old, []string{"tcp"}) {
		t.Fatalf("burned port %d must not be reused", old)
	}
}

func TestPasswordHash(t *testing.T) {
	h := HashPassword("secret-pw")
	if !CheckPassword(h, "secret-pw") || CheckPassword(h, "nope") {
		t.Fatal("password check broken")
	}
}

func TestWGAddresses(t *testing.T) {
	s, st := testSetup(t)
	seen := map[string]bool{}
	for i := 0; i < 50; i++ {
		u, err := AddUser(s, st, "u"+RandomString(6), "", nil)
		if err != nil {
			t.Fatal(err)
		}
		if seen[u.WGAddress] || u.WGAddress == "10.66.0.1/32" {
			t.Fatalf("bad/duplicate wg address %s", u.WGAddress)
		}
		seen[u.WGAddress] = true
	}
}
