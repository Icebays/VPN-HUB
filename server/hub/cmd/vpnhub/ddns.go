package main

import (
	"flag"
	"fmt"
	"strings"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
)

const ddnsUsage = `usage:
  vpnhub ddns [status]               show the domain, the IP sent and the last error
  vpnhub ddns update                 check the public IP and update the record now
  vpnhub ddns set --provider P --domain D [--token T] [--zone Z] [--user U --pass W]
                  [--server HOST] [--url URL] [--ipv6] [--interval 5m] [--public-host]
  vpnhub ddns off
providers: ` + "cloudflare, duckdns, dynv6, noip, dynu, dnspod, aliyun, dyndns2, custom"

// cmdDDNS shows or changes the dynamic DNS settings of the running server.
func cmdDDNS(args []string) error {
	fs := flag.NewFlagSet("ddns", flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	provider := fs.String("provider", "", "DNS provider")
	domain := fs.String("domain", "", "full domain name to keep up to date")
	token := fs.String("token", "", "API token (DNSPod: ID,Token)")
	zone := fs.String("zone", "", "DNS zone (Cloudflare/DNSPod/Aliyun, found automatically when empty)")
	user := fs.String("user", "", "username (No-IP, Dynu, DynDNS2), or the AccessKey ID (Aliyun)")
	pass := fs.String("pass", "", "password (No-IP, Dynu, DynDNS2), or the AccessKey Secret (Aliyun)")
	server := fs.String("server", "", "update host of a DynDNS2 service")
	url := fs.String("url", "", "custom update URL; {ip} {type} {domain} are replaced")
	v6 := fs.Bool("ipv6", false, "also update the AAAA record")
	every := fs.Duration("interval", 0, "how often to check the public IP (default 5m)")
	public := fs.Bool("public-host", false, "use the domain as the address in every subscription")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	what := "status"
	if len(pos) > 0 {
		what = pos[0]
	}
	switch what {
	case "status":
		var st ddns.Status
		if err := call(*dir, "GET", "/api/ddns", nil, &st); err != nil {
			return err
		}
		printDDNS(st)
		return nil
	case "update", "now":
		var st ddns.Status
		err := call(*dir, "POST", "/api/ddns/update", map[string]any{}, &st)
		if err != nil {
			return err
		}
		printDDNS(st)
		return nil
	case "set", "off":
	default:
		return fmt.Errorf("%s", ddnsUsage)
	}

	var s core.Settings
	if err := call(*dir, "GET", "/api/settings", nil, &s); err != nil {
		return err
	}
	if what == "off" {
		s.DDNS.Enabled = false
	} else {
		d := &s.DDNS
		set := map[string]bool{}
		fs.Visit(func(f *flag.Flag) { set[f.Name] = true })
		if set["provider"] {
			d.Provider = strings.ToLower(*provider)
		}
		for name, p := range map[string]*string{"domain": &d.Domain, "token": &d.Token, "zone": &d.Zone,
			"user": &d.Username, "pass": &d.Password, "server": &d.Server, "url": &d.URL} {
			if set[name] {
				*p = map[string]string{"domain": *domain, "token": *token, "zone": *zone,
					"user": *user, "pass": *pass, "server": *server, "url": *url}[name]
			}
		}
		if set["ipv6"] {
			d.IPv6 = *v6
		}
		if set["interval"] {
			d.Interval = core.Duration(*every)
		}
		if set["public-host"] {
			d.UseAsPublicHost = *public
		}
		d.Enabled = true
	}
	start := time.Now()
	var saved struct {
		PublicHost string `json:"public_host"`
	}
	if err := call(*dir, "PUT", "/api/settings", s, &saved); err != nil {
		return err
	}
	if !s.DDNS.Enabled {
		fmt.Println("DDNS off; public address:", saved.PublicHost)
		return nil
	}
	// The server checks right after a change; show the outcome.
	var st ddns.Status
	for i := 0; i < 60; i++ {
		time.Sleep(500 * time.Millisecond)
		if call(*dir, "GET", "/api/ddns", nil, &st) == nil && st.State != "updating" && st.CheckedAt.After(start) {
			break
		}
	}
	printDDNS(st)
	return nil
}

func printDDNS(st ddns.Status) {
	if !st.Enabled {
		fmt.Println("DDNS off (vpnhub ddns set --provider ... --domain ...)")
		return
	}
	fmt.Printf("domain:   %s (%s)\n", st.Domain, st.Provider)
	if st.IPv4 != "" {
		fmt.Printf("ipv4:     %s\n", st.IPv4)
	}
	if st.IPv6 != "" {
		fmt.Printf("ipv6:     %s\n", st.IPv6)
	}
	if !st.CheckedAt.IsZero() {
		fmt.Printf("checked:  %s\n", st.CheckedAt.Local().Format("2006-01-02 15:04:05"))
	}
	if !st.UpdatedAt.IsZero() {
		fmt.Printf("updated:  %s\n", st.UpdatedAt.Local().Format("2006-01-02 15:04:05"))
	}
	if st.Message != "" {
		fmt.Printf("result:   %s\n", st.Message)
	}
	if st.Error != "" {
		fmt.Printf("error:    %s\n", st.Error)
	}
}
