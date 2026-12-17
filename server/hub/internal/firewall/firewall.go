// Package firewall maps the rotating public ports onto the fixed internal
// listen ports with NAT redirect rules (nftables or iptables), and
// optionally hides the internal ports from direct access.
//
// Rotating ports therefore never restarts sing-box: only the redirect table
// changes, so established connections are not interrupted.
package firewall

import (
	"bytes"
	"fmt"
	"os/exec"
	"sort"
	"strings"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// Plan is the full rule set to apply.
type Plan struct {
	Redirects []core.Redirect
	// Protect lists internal ports (l4/port) that only accept redirected
	// traffic. Empty when hiding is disabled.
	Protect []Protected
}

// Protected is an internal port reachable only via redirect.
type Protected struct {
	L4   string
	Port int
}

// BuildPlan derives the firewall plan from settings and state.
func BuildPlan(s *core.Settings, st *core.State) Plan {
	p := Plan{Redirects: core.Redirects(s, st)}
	if s.Firewall.HideInternalPorts {
		seen := map[Protected]bool{}
		for _, pi := range s.Protos() {
			if !pi.Enabled {
				continue
			}
			for _, l4 := range pi.L4 {
				k := Protected{l4, pi.Internal}
				if !seen[k] {
					seen[k] = true
					p.Protect = append(p.Protect, k)
				}
			}
		}
		sort.Slice(p.Protect, func(i, j int) bool {
			if p.Protect[i].L4 != p.Protect[j].L4 {
				return p.Protect[i].L4 < p.Protect[j].L4
			}
			return p.Protect[i].Port < p.Protect[j].Port
		})
	}
	return p
}

// Backend applies a plan.
type Backend interface {
	Name() string
	Apply(Plan) error
	Clear() error
}

// New returns the backend for name ("auto", "nft", "iptables", "none").
func New(name string) (Backend, error) {
	switch name {
	case "nft":
		return &NFT{}, nil
	case "iptables":
		return &IPTables{}, nil
	case "none", "off":
		return None{}, nil
	case "", "auto":
		if _, err := exec.LookPath("nft"); err == nil {
			if probeNFT() == nil {
				return &NFT{}, nil
			}
		}
		if _, err := exec.LookPath("iptables"); err == nil {
			return &IPTables{}, nil
		}
		return nil, fmt.Errorf("neither a working nft nor iptables was found")
	}
	return nil, fmt.Errorf("unknown firewall backend %q", name)
}

// None does nothing; clients must use the internal ports directly.
type None struct{}

func (None) Name() string     { return "none" }
func (None) Apply(Plan) error { return nil }
func (None) Clear() error     { return nil }

func portExpr(r core.Redirect) string {
	if r.Start == r.End {
		return fmt.Sprintf("%d", r.Start)
	}
	return fmt.Sprintf("%d-%d", r.Start, r.End)
}

// ---- nftables ----

// NFT manages a dedicated "inet vpnhub" table, replaced atomically.
type NFT struct{}

const nftTable = "vpnhub"

func (*NFT) Name() string { return "nftables" }

// RenderNFT returns the nft script for a plan.
func RenderNFT(p Plan) string {
	var b strings.Builder
	// Create-then-delete makes the script idempotent on first run.
	fmt.Fprintf(&b, "table inet %s {}\ndelete table inet %s\n", nftTable, nftTable)
	fmt.Fprintf(&b, "table inet %s {\n", nftTable)
	b.WriteString("  chain prerouting {\n    type nat hook prerouting priority dstnat - 5; policy accept;\n")
	for _, r := range p.Redirects {
		fmt.Fprintf(&b, "    fib daddr type local %s dport %s redirect to :%d comment \"%s\"\n", r.L4, portExpr(r), r.Internal, r.Proto)
	}
	b.WriteString("  }\n")
	b.WriteString("  chain input {\n    type filter hook input priority filter - 5; policy accept;\n")
	for _, pr := range p.Protect {
		fmt.Fprintf(&b, "    %s dport %d ct status dnat accept\n", pr.L4, pr.Port)
		fmt.Fprintf(&b, "    iif != \"lo\" %s dport %d drop\n", pr.L4, pr.Port)
	}
	b.WriteString("  }\n}\n")
	return b.String()
}

func runInput(stdin string, name string, args ...string) error {
	cmd := exec.Command(name, args...)
	cmd.Stdin = strings.NewReader(stdin)
	var out bytes.Buffer
	cmd.Stdout, cmd.Stderr = &out, &out
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("%s %s: %v: %s", name, strings.Join(args, " "), err, strings.TrimSpace(out.String()))
	}
	return nil
}

func probeNFT() error {
	// A dry run of a nat table proves both nft and kernel NAT support.
	return runInput("table inet vpnhub_probe {\n chain p { type nat hook prerouting priority dstnat; }\n}\n", "nft", "-c", "-f", "-")
}

func (*NFT) Apply(p Plan) error { return runInput(RenderNFT(p), "nft", "-f", "-") }

func (*NFT) Clear() error {
	return runInput(fmt.Sprintf("table inet %s {}\ndelete table inet %s\n", nftTable, nftTable), "nft", "-f", "-")
}

// ---- iptables ----

// IPTables manages VPNHUB-PRE (nat) and VPNHUB-IN (filter) chains for both
// iptables and ip6tables.
type IPTables struct{}

func (*IPTables) Name() string { return "iptables" }

const (
	iptPre = "VPNHUB-PRE"
	iptIn  = "VPNHUB-IN"
)

// RenderIPTables returns iptables-restore input (with --noflush semantics:
// only our chains are flushed).
func RenderIPTables(p Plan) string {
	var b strings.Builder
	b.WriteString("*nat\n")
	fmt.Fprintf(&b, ":%s - [0:0]\n-F %s\n", iptPre, iptPre)
	for _, r := range p.Redirects {
		ports := strings.ReplaceAll(portExpr(r), "-", ":")
		fmt.Fprintf(&b, "-A %s -p %s -m addrtype --dst-type LOCAL --dport %s -j REDIRECT --to-ports %d\n", iptPre, r.L4, ports, r.Internal)
	}
	b.WriteString("COMMIT\n*filter\n")
	fmt.Fprintf(&b, ":%s - [0:0]\n-F %s\n", iptIn, iptIn)
	for _, pr := range p.Protect {
		fmt.Fprintf(&b, "-A %s -p %s --dport %d -m conntrack --ctstate DNAT -j ACCEPT\n", iptIn, pr.L4, pr.Port)
		fmt.Fprintf(&b, "-A %s ! -i lo -p %s --dport %d -j DROP\n", iptIn, pr.L4, pr.Port)
	}
	b.WriteString("COMMIT\n")
	return b.String()
}

func (*IPTables) Apply(p Plan) error {
	rules := RenderIPTables(p)
	for _, fam := range []string{"iptables", "ip6tables"} {
		if _, err := exec.LookPath(fam + "-restore"); err != nil {
			if fam == "ip6tables" {
				continue
			}
			return err
		}
		if err := runInput(rules, fam+"-restore", "--noflush"); err != nil {
			if fam == "ip6tables" {
				continue // IPv6 NAT may be unavailable; IPv4 is what matters
			}
			return err
		}
		// Hook our chains in once.
		hooks := [][]string{
			{"-t", "nat", "PREROUTING", "-j", iptPre},
			{"-t", "filter", "INPUT", "-j", iptIn},
		}
		for _, h := range hooks {
			check := append([]string{h[0], h[1], "-C"}, h[2:]...)
			if exec.Command(fam, check...).Run() != nil {
				ins := append([]string{h[0], h[1], "-I"}, append([]string{h[2], "1"}, h[3:]...)...)
				if out, err := exec.Command(fam, ins...).CombinedOutput(); err != nil && fam == "iptables" {
					return fmt.Errorf("%s %v: %v: %s", fam, ins, err, out)
				}
			}
		}
	}
	return nil
}

func (*IPTables) Clear() error {
	for _, fam := range []string{"iptables", "ip6tables"} {
		for _, c := range [][]string{
			{"-t", "nat", "-D", "PREROUTING", "-j", iptPre},
			{"-t", "filter", "-D", "INPUT", "-j", iptIn},
			{"-t", "nat", "-F", iptPre}, {"-t", "nat", "-X", iptPre},
			{"-t", "filter", "-F", iptIn}, {"-t", "filter", "-X", iptIn},
		} {
			_ = exec.Command(fam, c...).Run()
		}
	}
	return nil
}
