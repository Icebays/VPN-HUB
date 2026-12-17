package gen

import (
	"fmt"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// Node is one connectable server entry for a user.
type Node struct {
	Tag   string     `json:"tag"`
	Proto core.Proto `json:"proto"`
	Host  string     `json:"host"`
	// Port is the (first) public port; for hopping it is the range start.
	Port int `json:"port"`
	// HopEnd is set for port-hopping nodes (Port..HopEnd).
	HopEnd int `json:"hop_end,omitempty"`
	// Ports lists every current public port (OpenVPN multi-remote).
	Ports []int `json:"ports,omitempty"`
	// Network is the transport the node depends on ("tcp" or "udp"),
	// so clients can tell a UDP-restricted network from a blocked node.
	Network string `json:"network"`
}

func nodeNetwork(pi core.ProtoInfo) string {
	if len(pi.L4) == 1 && pi.L4[0] == "udp" {
		return "udp"
	}
	return "tcp"
}

// HopRange returns "start:end" for hopping nodes.
func (n Node) HopRange() string { return fmt.Sprintf("%d:%d", n.Port, n.HopEnd) }

// Nodes lists the user's nodes using the current public ports.
//
// Proxy protocols get one node per public port so that a client-side
// url-test group automatically fails over when one port gets blocked.
// WireGuard and OpenVPN get exactly one node: two tunnels with the same
// identity would keep kicking each other off the server.
func Nodes(s *core.Settings, st *core.State) []Node {
	var out []Node
	host := s.PublicHost
	for _, pi := range s.Protos() {
		if !pi.Enabled {
			continue
		}
		name := pi.Proto.DisplayName()
		if s.DirectMode() {
			n := Node{Tag: name, Proto: pi.Proto, Host: host, Port: pi.Internal}
			if pi.Proto == core.ProtoOpenVPN {
				n.Ports = []int{pi.Internal}
			}
			out = append(out, n)
			continue
		}
		ps := st.Ports[pi.Proto]
		if ps == nil || len(ps.Current) == 0 {
			continue
		}
		switch {
		case pi.Hop:
			for _, r := range ps.Current {
				out = append(out, Node{Tag: fmt.Sprintf("%s %d-%d", name, r.Start, r.End), Proto: pi.Proto, Host: host, Port: r.Start, HopEnd: r.End})
			}
		case pi.Proto == core.ProtoWireGuard:
			r := ps.Current[0]
			out = append(out, Node{Tag: fmt.Sprintf("%s %d", name, r.Start), Proto: pi.Proto, Host: host, Port: r.Start})
		case pi.Proto == core.ProtoOpenVPN:
			n := Node{Tag: name, Proto: pi.Proto, Host: host, Port: ps.Current[0].Start}
			for _, r := range ps.Current {
				n.Ports = append(n.Ports, r.Start)
			}
			out = append(out, n)
		default:
			for _, r := range ps.Current {
				out = append(out, Node{Tag: fmt.Sprintf("%s %d", name, r.Start), Proto: pi.Proto, Host: host, Port: r.Start})
			}
		}
	}
	for i := range out {
		for _, pi := range s.Protos() {
			if pi.Proto == out[i].Proto {
				out[i].Network = nodeNetwork(pi)
			}
		}
	}
	return out
}

// IsTunnel reports protocols that are full tunnels (endpoints) rather
// than censorship-resistant proxies.
func IsTunnel(p core.Proto) bool { return p == core.ProtoWireGuard || p == core.ProtoOpenVPN }
