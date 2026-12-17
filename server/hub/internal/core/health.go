package core

import (
	"fmt"
	"sort"
	"strings"
	"time"
)

// HealthWindow is how far back client reports count towards Health.
const HealthWindow = 24 * time.Hour

// ProtoHealth counts distinct reporting users per protocol in the window.
type ProtoHealth struct {
	PortReports     int       `json:"port_reports"`
	ProtocolReports int       `json:"protocol_reports"`
	LastReport      time.Time `json:"last_report,omitzero"`
}

// Alert is something the admin should look at.
type Alert struct {
	Level string     `json:"level"` // "danger" | "warn" | "info"
	Kind  ReportKind `json:"kind"`
	Proto Proto      `json:"proto,omitempty"`
	Users int        `json:"users"`
	Last  time.Time  `json:"last"`
}

// BurnedPort is a port withheld from rotation after being reported blocked.
type BurnedPort struct {
	L4    string    `json:"l4"`
	Port  int       `json:"port"`
	Until time.Time `json:"until"`
}

// Health summarises client reports and blocked ports.
type Health struct {
	Protocols   map[Proto]*ProtoHealth `json:"protocols"`
	Alerts      []Alert                `json:"alerts"`
	BurnedPorts int                    `json:"burned_ports"`
	Burned      []BurnedPort           `json:"burned"`
	Reports24h  int                    `json:"reports_24h"`
}

// ComputeHealth derives Health from the stored reports.
func ComputeHealth(st *State, now time.Time) Health {
	h := Health{Protocols: map[Proto]*ProtoHealth{}, Alerts: []Alert{}, Burned: []BurnedPort{}}
	since := now.Add(-HealthWindow)
	type key struct {
		kind  ReportKind
		proto Proto
	}
	users := map[key]map[string]bool{}
	last := map[key]time.Time{}
	for _, r := range st.Reports {
		if !r.Time.After(since) {
			continue
		}
		h.Reports24h++
		k := key{r.KindOrPort(), r.Proto}
		if users[k] == nil {
			users[k] = map[string]bool{}
		}
		users[k][r.UserID] = true
		if r.Time.After(last[k]) {
			last[k] = r.Time
		}
	}
	for k, u := range users {
		if k.proto != "" {
			ph := h.Protocols[k.proto]
			if ph == nil {
				ph = &ProtoHealth{}
				h.Protocols[k.proto] = ph
			}
			switch k.kind {
			case ReportPort:
				ph.PortReports = len(u)
			case ReportProtocol:
				ph.ProtocolReports = len(u)
			}
			if last[k].After(ph.LastReport) {
				ph.LastReport = last[k]
			}
		}
		level := map[ReportKind]string{ReportServer: "danger", ReportProtocol: "warn", ReportPort: "info"}[k.kind]
		h.Alerts = append(h.Alerts, Alert{Level: level, Kind: k.kind, Proto: k.proto, Users: len(u), Last: last[k]})
	}
	rank := map[string]int{"danger": 0, "warn": 1, "info": 2}
	sort.Slice(h.Alerts, func(i, j int) bool {
		a, b := h.Alerts[i], h.Alerts[j]
		if rank[a.Level] != rank[b.Level] {
			return rank[a.Level] < rank[b.Level]
		}
		return a.Last.After(b.Last)
	})
	for k, until := range st.Burned {
		if !until.After(now) {
			continue
		}
		h.BurnedPorts++
		var b BurnedPort
		if _, err := fmt.Sscanf(strings.Replace(k, "/", " ", 1), "%s %d", &b.L4, &b.Port); err == nil {
			b.Until = until
			h.Burned = append(h.Burned, b)
		}
	}
	sort.Slice(h.Burned, func(i, j int) bool { return h.Burned[i].Port < h.Burned[j].Port })
	return h
}
