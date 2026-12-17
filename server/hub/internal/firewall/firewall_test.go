package firewall

import (
	"os"
	"os/exec"
	"strings"
	"testing"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

func samplePlan() Plan {
	return Plan{
		Redirects: []core.Redirect{
			{L4: "tcp", Start: 23456, End: 23456, Internal: 10443, Proto: core.ProtoVLESS},
			{L4: "udp", Start: 30000, End: 30999, Internal: 10444, Proto: core.ProtoHysteria2},
		},
		Protect: []Protected{{"tcp", 10443}, {"udp", 10444}},
	}
}

func TestRenderNFT(t *testing.T) {
	out := RenderNFT(samplePlan())
	for _, want := range []string{
		"tcp dport 23456 redirect to :10443",
		"udp dport 30000-30999 redirect to :10444",
		"tcp dport 10443 ct status dnat accept",
		"iif != \"lo\" udp dport 10444 drop",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q in:\n%s", want, out)
		}
	}
	// Validate syntax with nft -c when possible (needs root/CAP_NET_ADMIN).
	if os.Getenv("VPNHUB_NFT_CHECK") != "" {
		cmd := exec.Command("nft", "-c", "-f", "-")
		cmd.Stdin = strings.NewReader(out)
		if b, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("nft -c: %v\n%s\n%s", err, b, out)
		}
	}
}

func TestRenderIPTables(t *testing.T) {
	out := RenderIPTables(samplePlan())
	for _, want := range []string{
		"--dport 30000:30999 -j REDIRECT --to-ports 10444",
		"--dport 10443 -m conntrack --ctstate DNAT -j ACCEPT",
	} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q in:\n%s", want, out)
		}
	}
}
