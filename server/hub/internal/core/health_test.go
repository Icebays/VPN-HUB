package core

import (
	"testing"
	"time"
)

func TestComputeHealth(t *testing.T) {
	now := time.Now()
	st := &State{Burned: map[string]time.Time{"tcp/1": now.Add(time.Hour), "tcp/2": now.Add(-time.Hour)}}
	st.Reports = []Report{
		{Time: now.Add(-48 * time.Hour), UserID: "a", Kind: ReportServer},     // too old
		{Time: now.Add(-time.Hour), UserID: "a", Proto: ProtoSS, Port: 30000}, // legacy = port
		{Time: now.Add(-50 * time.Minute), UserID: "b", Proto: ProtoSS, Port: 30000},
		{Time: now.Add(-10 * time.Minute), UserID: "a", Kind: ReportProtocol, Proto: ProtoVMess},
		{Time: now.Add(-5 * time.Minute), UserID: "c", Kind: ReportServer},
	}
	h := ComputeHealth(st, now)
	if h.Reports24h != 4 || h.BurnedPorts != 1 {
		t.Fatalf("reports=%d burned=%d", h.Reports24h, h.BurnedPorts)
	}
	if len(h.Burned) != 1 || h.Burned[0].Port != 1 || h.Burned[0].L4 != "tcp" {
		t.Fatalf("burned = %+v", h.Burned)
	}
	if got := h.Protocols[ProtoSS].PortReports; got != 2 {
		t.Fatalf("ss port reporters = %d", got)
	}
	if got := h.Protocols[ProtoVMess].ProtocolReports; got != 1 {
		t.Fatalf("vmess protocol reporters = %d", got)
	}
	if len(h.Alerts) != 3 || h.Alerts[0].Kind != ReportServer || h.Alerts[1].Kind != ReportProtocol {
		t.Fatalf("alerts = %+v", h.Alerts)
	}
}

func TestRecentDuplicate(t *testing.T) {
	now := time.Now()
	st := &State{Reports: []Report{{Time: now.Add(-time.Minute), UserID: "a", Proto: ProtoSS, Port: 1}}}
	if !RecentDuplicate(st, Report{Time: now, UserID: "a", Kind: ReportPort, Proto: ProtoSS, Port: 1}, 5*time.Minute) {
		t.Fatal("expected duplicate")
	}
	if RecentDuplicate(st, Report{Time: now, UserID: "b", Proto: ProtoSS, Port: 1}, 5*time.Minute) {
		t.Fatal("other user is not a duplicate")
	}
}
