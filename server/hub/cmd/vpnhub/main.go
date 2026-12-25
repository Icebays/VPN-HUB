// Command vpnhub is the VPN-HUB server control plane.
package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"text/tabwriter"
	"time"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
	"github.com/icebays/vpn-hub/server/hub/internal/ddns"
	"github.com/icebays/vpn-hub/server/hub/internal/gen"
	"github.com/icebays/vpn-hub/server/hub/internal/geo"
	"github.com/icebays/vpn-hub/server/hub/internal/hop"
	"github.com/icebays/vpn-hub/server/hub/internal/hub"
	"github.com/icebays/vpn-hub/server/hub/internal/update"
	"github.com/icebays/vpn-hub/server/hub/internal/web"
)

var version = "dev"

const usage = `vpnhub - VPN-HUB server control plane

Usage:
  vpnhub update [check|now|tonight|cancel]   GitHub releases (hotfix now, larger updates at night)
  vpnhub ddns [status|update|off]   dynamic DNS; vpnhub ddns set --provider P --domain D --token T
  vpnhub init   --host <public ip/domain> [--dir DIR] [--panel-port 8443] [--admin-pass PW]
                [--firewall auto|nft|iptables|none] [--protocols vless-reality,hysteria2,...]
  vpnhub serve  [--dir DIR]
  vpnhub status [--dir DIR]
  vpnhub user add <name> [--days N] [--note TEXT]
  vpnhub user list | show <name> | del <name> | reset <name> | enable <name> | disable <name>
  vpnhub rotate [protocol]          rotate all (or one protocol's) public ports now
  vpnhub passwd <new-password>      reset the admin panel password
  vpnhub passkey [off]              show admin passkeys, or turn the passkey step off
  vpnhub render server|client <user> [--mode tun|proxy|socks] [--platform P]
  vpnhub api <METHOD> </api/path> [JSON]   raw admin API call (used by LuCI); binary
                                    responses are printed as a data: URL
  vpnhub version

DIR defaults to $VPNHUB_DIR or /etc/vpnhub.
Protocols: vless-reality, hysteria2, shadowsocks, vmess-ws, wireguard, openvpn
`

func defaultDir() string {
	if d := os.Getenv("VPNHUB_DIR"); d != "" {
		return d
	}
	return "/etc/vpnhub"
}

func main() {
	log.SetFlags(log.LstdFlags)
	if len(os.Args) < 2 {
		fmt.Print(usage)
		os.Exit(2)
	}
	// In Docker, run the update the panel saved on the data volume.
	update.Handoff(version)
	cmd, args := os.Args[1], os.Args[2:]
	var err error
	switch cmd {
	case "init":
		err = cmdInit(args)
	case "serve", "run":
		err = cmdServe(args)
	case "status":
		err = cmdStatus(args)
	case "user", "users":
		err = cmdUser(args)
	case "rotate":
		err = cmdRotate(args)
	case "passwd":
		err = cmdPasswd(args)
	case "passkey", "passkeys":
		err = cmdPasskey(args)
	case "render":
		err = cmdRender(args)
	case "api":
		err = cmdAPI(args)
	case "update", "upgrade":
		err = cmdUpdate(args)
	case "ddns":
		err = cmdDDNS(args)
	case "version", "--version", "-v":
		fmt.Println("vpnhub", version)
	case "help", "-h", "--help":
		fmt.Print(usage)
	default:
		fmt.Fprintf(os.Stderr, "unknown command %q\n\n%s", cmd, usage)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
}

// parseFlags parses flags that may appear after positional arguments.
func parseFlags(fs *flag.FlagSet, args []string) ([]string, error) {
	var pos []string
	for len(args) > 0 {
		if err := fs.Parse(args); err != nil {
			return nil, err
		}
		args = fs.Args()
		if len(args) > 0 {
			pos = append(pos, args[0])
			args = args[1:]
		}
	}
	return pos, nil
}

func cmdInit(args []string) error {
	fs := flag.NewFlagSet("init", flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	host := fs.String("host", "", "public IP or domain clients connect to (required)")
	panelPort := fs.Int("panel-port", 8443, "admin panel / subscription port")
	adminUser := fs.String("admin-user", "admin", "admin username")
	adminPass := fs.String("admin-pass", "", "admin password (generated if empty)")
	fw := fs.String("firewall", "auto", "firewall backend: auto, nft, iptables, none")
	protos := fs.String("protocols", "", "comma separated protocols to enable (default: all)")
	singbox := fs.String("sing-box", "sing-box", "path to the sing-box binary")
	panelTLS := fs.String("panel-tls", "self-signed", "panel TLS: self-signed, acme, file, off")
	domain := fs.String("domain", "", "panel domain (for --panel-tls acme)")
	if _, err := parseFlags(fs, args); err != nil {
		return err
	}
	if *host == "" {
		return fmt.Errorf("--host is required")
	}
	s := core.DefaultSettings()
	s.PublicHost = *host
	s.Panel.Listen = fmt.Sprintf(":%d", *panelPort)
	s.Panel.TLS = *panelTLS
	s.Panel.Domain = *domain
	s.Firewall.Backend = *fw
	s.SingBox.Path = *singbox
	if *fw == "none" {
		s.Rotation.Enabled = false
		s.Firewall.HideInternalPorts = false
	}
	if *protos != "" {
		want := map[string]bool{}
		for _, p := range strings.Split(*protos, ",") {
			want[strings.TrimSpace(p)] = true
		}
		pr := &s.Protocols
		pr.VLESS.Enabled = want[string(core.ProtoVLESS)]
		pr.VMess.Enabled = want[string(core.ProtoVMess)]
		pr.SS.Enabled = want[string(core.ProtoSS)]
		pr.Hysteria2.Enabled = want[string(core.ProtoHysteria2)]
		pr.WireGuard.Enabled = want[string(core.ProtoWireGuard)]
		pr.OpenVPN.Enabled = want[string(core.ProtoOpenVPN)]
	}
	store, pw, err := core.Init(*dir, s, *adminUser, *adminPass)
	if err != nil {
		return err
	}
	var set core.Settings
	var st core.State
	store.Read(func(a *core.Settings, b *core.State) { set, st = *a, *b })
	fmt.Printf("VPN-HUB initialised in %s\n\n", *dir)
	fmt.Printf("  Admin panel : %s%s/\n", web.BaseURL(set), set.Panel.Path)
	fmt.Printf("  Username    : %s\n  Password    : %s\n", *adminUser, pw)
	if set.Panel.TLS == "self-signed" {
		fmt.Printf("  Panel cert  : self-signed, SHA-256 %s\n", st.Keys.PanelCertSHA256)
	}
	fmt.Printf("\nInternal ports (open these in ufw/firewalld if you use one):\n")
	for _, pi := range set.Protos() {
		if pi.Enabled {
			fmt.Printf("  %-14s %s/%d\n", pi.Proto, strings.Join(pi.L4, "+"), pi.Internal)
		}
	}
	fmt.Printf("Public rotation range: %d-%d (tcp+udp)\n", set.Rotation.PortMin, set.Rotation.PortMax)
	return nil
}

func cmdServe(args []string) error {
	fs := flag.NewFlagSet("serve", flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	if _, err := parseFlags(fs, args); err != nil {
		return err
	}
	store, err := core.Open(*dir)
	if err != nil {
		return fmt.Errorf("open %s: %w (run `vpnhub init` first)", *dir, err)
	}
	h, err := hub.New(store)
	if err != nil {
		return err
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()
	restart := make(chan struct{}, 1)
	srv := &web.Server{Hub: h, Version: version}
	srv.Updater = update.New(version, func() core.UpdateSettings {
		var u core.UpdateSettings
		store.Read(func(s *core.Settings, _ *core.State) { u = s.Update })
		return u
	}, func() { restart <- struct{}{} })
	srv.DDNS = ddns.New(func() core.DDNSSettings {
		var d core.DDNSSettings
		store.Read(func(s *core.Settings, _ *core.State) { d = s.DDNS })
		return d
	})
	srv.Geo = geo.New()
	srv.Hop = &hop.Manager{Store: store, C: hop.New(), Apply: h.Apply}
	log.Printf("vpnhub %s starting (data %s, firewall %s)", version, *dir, h.FW.Name())
	errc := make(chan error, 3)
	hubDone := make(chan error, 1)
	go func() { hubDone <- h.Run(ctx) }()
	go func() { errc <- srv.ListenAndServe(ctx) }()
	go func() {
		if err := srv.ServeControl(ctx); err != nil {
			log.Printf("control socket: %v", err)
		}
	}()
	go srv.Updater.Run(ctx)
	go srv.DDNS.Run(ctx)
	go srv.RenewCerts(ctx)
	go srv.Geo.Run(ctx)
	go srv.Hop.Run(ctx, nil)
	select {
	case <-ctx.Done():
		<-hubDone
		return nil
	case err := <-hubDone:
		cancel()
		return err
	case err := <-errc:
		cancel()
		<-hubDone
		return err
	case <-restart:
		// A new binary is in place: stop sing-box and the listeners, then
		// become the new version under the same PID (systemd, procd and a
		// plain shell all keep working).
		cancel()
		select {
		case <-hubDone:
		case <-time.After(15 * time.Second):
		}
		time.Sleep(500 * time.Millisecond)
		exe, err := update.Target()
		if err != nil {
			return err
		}
		log.Printf("restarting into the updated binary")
		return syscall.Exec(exe, os.Args, os.Environ())
	}
}

// ---- self update ----

// cmdUpdate: vpnhub update [check|now [version]|tonight [version]|cancel]
// (default: check).
func cmdUpdate(args []string) error {
	dir, pos, _, err := dirFlag("update", args)
	if err != nil {
		return err
	}
	what := "check"
	if len(pos) > 0 {
		what = pos[0]
	}
	var st update.Status
	switch what {
	case "check", "status":
		err = call(dir, "POST", "/api/update/check", map[string]any{}, &st)
	case "now", "tonight", "cancel":
		err = call(dir, "POST", "/api/update/apply", map[string]string{"when": what, "version": strings.Join(pos[1:], "")}, &st)
	default:
		return fmt.Errorf("usage: vpnhub update [check|now [version]|tonight [version]|cancel]")
	}
	if err != nil {
		return err
	}
	fmt.Printf("current: %s\n", st.Current)
	switch {
	case st.Kind == update.None:
		fmt.Println("up to date")
	default:
		fmt.Printf("latest:  %s (%s)\n", st.Latest, st.Kind)
		if len(st.Versions) > 1 {
			tags := make([]string, len(st.Versions))
			for i, v := range st.Versions {
				tags[i] = v.Tag
			}
			fmt.Printf("newer:   %s\n", strings.Join(tags, " "))
		}
	}
	if st.ScheduledAt != nil {
		fmt.Printf("scheduled: %s %s\n", st.ScheduledAt.Local().Format("2006-01-02 15:04"), st.Target)
	}
	if st.State == "restarting" {
		fmt.Println("installed, restarting")
	}
	if !st.CanApply {
		fmt.Println("note:", st.Reason)
	}
	return nil
}

// ---- raw API (LuCI) ----

// cmdAPI forwards one admin API request over the control socket and prints
// the response body. Errors are printed as {"error": ...} on stdout too, so
// LuCI's fs.exec can show them.
func cmdAPI(args []string) error {
	dir, pos, _, err := dirFlag("api", args)
	if err != nil {
		return err
	}
	fail := func(msg string) error {
		b, _ := json.Marshal(map[string]string{"error": msg})
		fmt.Println(string(b))
		os.Exit(1)
		return nil
	}
	if len(pos) < 2 || !strings.HasPrefix(pos[1], "/api/") {
		return fail("usage: vpnhub api <METHOD> </api/path> [JSON]")
	}
	var rd io.Reader
	if len(pos) > 2 {
		rd = strings.NewReader(pos[2])
	}
	req, err := http.NewRequest(strings.ToUpper(pos[0]), "http://vpnhub"+pos[1], rd)
	if err != nil {
		return fail(err.Error())
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := control(dir).Do(req)
	if err != nil {
		return fail("vpnhub serve is not running: " + err.Error())
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(resp.Body)
	ct := resp.Header.Get("Content-Type")
	switch {
	case strings.HasPrefix(ct, "application/json"):
		os.Stdout.Write(data)
		fmt.Println()
	case strings.HasPrefix(ct, "image/"):
		fmt.Printf("data:%s;base64,%s\n", ct, base64.StdEncoding.EncodeToString(data))
	default:
		os.Stdout.Write(data)
	}
	if resp.StatusCode >= 300 {
		os.Exit(1)
	}
	return nil
}

// ---- control socket client ----

func control(dir string) *http.Client {
	sock := web.ControlSocketPath(dir)
	return &http.Client{
		Timeout: 30 * time.Second,
		Transport: &http.Transport{DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			var d net.Dialer
			return d.DialContext(ctx, "unix", sock)
		}},
	}
}

func call(dir, method, path string, body any, out any) error {
	var rd io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		rd = bytes.NewReader(b)
	}
	req, _ := http.NewRequest(method, "http://vpnhub"+path, rd)
	req.Header.Set("Content-Type", "application/json")
	resp, err := control(dir).Do(req)
	if err != nil {
		return fmt.Errorf("cannot reach the running server (is `vpnhub serve` running? %v)", err)
	}
	defer resp.Body.Close()
	data, _ := io.ReadAll(resp.Body)
	if resp.StatusCode >= 300 {
		var e struct{ Error string }
		if json.Unmarshal(data, &e) == nil && e.Error != "" {
			return fmt.Errorf("%s", e.Error)
		}
		return fmt.Errorf("%s: %s", resp.Status, data)
	}
	if ae := resp.Header.Get("X-Apply-Error"); ae != "" {
		fmt.Fprintln(os.Stderr, "warning: apply failed:", ae)
	}
	if out != nil {
		return json.Unmarshal(data, out)
	}
	return nil
}

func dirFlag(name string, args []string) (string, []string, *flag.FlagSet, error) {
	fs := flag.NewFlagSet(name, flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	pos, err := parseFlags(fs, args)
	return *dir, pos, fs, err
}

func cmdStatus(args []string) error {
	dir, _, _, err := dirFlag("status", args)
	if err != nil {
		return err
	}
	var st struct {
		Version       string
		Name          string
		BaseURL       string `json:"base_url"`
		Firewall      string
		FirewallError string           `json:"firewall_error"`
		SingBox       hub.RunnerStatus `json:"sing_box"`
		NextRotation  time.Time        `json:"next_rotation"`
		Users         int
		ActiveUsers   int `json:"active_users"`
		Protocols     []struct {
			Name     string
			Enabled  bool
			Internal int `json:"internal_port"`
			Current  []core.PortRange
			Retired  []core.PortRange
		}
	}
	if err := call(dir, "GET", "/api/status", nil, &st); err != nil {
		return err
	}
	fmt.Printf("%s  (vpnhub %s)\nPanel base: %s\nsing-box: running=%v pid=%d restarts=%d %s\n",
		st.Name, st.Version, st.BaseURL, st.SingBox.Running, st.SingBox.PID, st.SingBox.Restarts, st.SingBox.LastErr)
	fmt.Printf("Firewall: %s %s\nUsers: %d (%d active)\nNext rotation: %s\n\n", st.Firewall, st.FirewallError, st.Users, st.ActiveUsers, st.NextRotation.Local().Format(time.RFC3339))
	tw := tabwriter.NewWriter(os.Stdout, 0, 4, 2, ' ', 0)
	fmt.Fprintln(tw, "PROTOCOL\tINTERNAL\tPUBLIC PORTS\tRETIRED (grace)")
	for _, p := range st.Protocols {
		if !p.Enabled {
			continue
		}
		fmt.Fprintf(tw, "%s\t%d\t%s\t%s\n", p.Name, p.Internal, ranges(p.Current), ranges(p.Retired))
	}
	return tw.Flush()
}

func ranges(rs []core.PortRange) string {
	var s []string
	for _, r := range rs {
		s = append(s, r.String())
	}
	if len(s) == 0 {
		return "-"
	}
	return strings.Join(s, ",")
}

type userOut struct {
	ID        string
	Name      string
	Note      string
	Enabled   bool
	Active    bool
	ExpiresAt *time.Time `json:"expires_at"`
	LastSeen  *time.Time `json:"last_seen"`
	SubURL    string     `json:"sub_url"`
	AppLink   string     `json:"app_link"`
}

func cmdUser(args []string) error {
	if len(args) == 0 {
		args = []string{"list"}
	}
	sub := args[0]
	fs := flag.NewFlagSet("user "+sub, flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	days := fs.Int("days", 0, "account validity in days (0 = never expires)")
	note := fs.String("note", "", "note")
	pos, err := parseFlags(fs, args[1:])
	if err != nil {
		return err
	}
	need := func() (string, error) {
		if len(pos) == 0 {
			return "", fmt.Errorf("user name required")
		}
		return pos[0], nil
	}
	switch sub {
	case "list", "ls":
		var users []userOut
		if err := call(*dir, "GET", "/api/users", nil, &users); err != nil {
			return err
		}
		tw := tabwriter.NewWriter(os.Stdout, 0, 4, 2, ' ', 0)
		fmt.Fprintln(tw, "NAME\tACTIVE\tEXPIRES\tLAST SEEN\tNOTE")
		for _, u := range users {
			fmt.Fprintf(tw, "%s\t%v\t%s\t%s\t%s\n", u.Name, u.Active, fmtTime(u.ExpiresAt), fmtTime(u.LastSeen), u.Note)
		}
		return tw.Flush()
	case "add":
		name, err := need()
		if err != nil {
			return err
		}
		var u userOut
		if err := call(*dir, "POST", "/api/users", map[string]any{"name": name, "note": *note, "days": *days}, &u); err != nil {
			return err
		}
		fmt.Printf("User %s created.\n\n", u.Name)
		return showUser(*dir, u.Name)
	case "show":
		name, err := need()
		if err != nil {
			return err
		}
		return showUser(*dir, name)
	case "del", "rm", "delete":
		name, err := need()
		if err != nil {
			return err
		}
		return call(*dir, "DELETE", "/api/users/"+name, nil, nil)
	case "reset":
		name, err := need()
		if err != nil {
			return err
		}
		if err := call(*dir, "POST", "/api/users/"+name+"/reset", map[string]any{}, nil); err != nil {
			return err
		}
		return showUser(*dir, name)
	case "enable", "disable":
		name, err := need()
		if err != nil {
			return err
		}
		return call(*dir, "PATCH", "/api/users/"+name, map[string]any{"enabled": sub == "enable"}, nil)
	}
	return fmt.Errorf("unknown user command %q", sub)
}

func fmtTime(t *time.Time) string {
	if t == nil {
		return "-"
	}
	return t.Local().Format("2006-01-02 15:04")
}

func showUser(dir, name string) error {
	var l struct {
		SubURL  string `json:"sub_url"`
		AppLink string `json:"app_link"`
		Links   []struct{ Tag, Proto, Link string }
	}
	if err := call(dir, "GET", "/api/users/"+name+"/links", nil, &l); err != nil {
		return err
	}
	fmt.Printf("Subscription (auto-detects client):\n  %s\n", l.SubURL)
	fmt.Printf("  sing-box / Hiddify : %s?format=singbox\n  Clash Meta / mihomo: %s?format=clash\n", l.SubURL, l.SubURL)
	fmt.Printf("  WireGuard config   : %s/wireguard.conf\n  OpenVPN profile    : %s/openvpn.ovpn\n", l.SubURL, l.SubURL)
	fmt.Printf("VPN-HUB app import link:\n  %s\n\nShare links:\n", l.AppLink)
	for _, x := range l.Links {
		fmt.Printf("  [%s]\n  %s\n", x.Tag, x.Link)
	}
	return nil
}

func cmdRotate(args []string) error {
	dir, pos, _, err := dirFlag("rotate", args)
	if err != nil {
		return err
	}
	proto := ""
	if len(pos) > 0 {
		proto = pos[0]
	}
	if err := call(dir, "POST", "/api/rotate", map[string]string{"proto": proto}, nil); err != nil {
		return err
	}
	fmt.Println("Rotated. New ports:")
	return cmdStatus([]string{"--dir", dir})
}

func cmdPasswd(args []string) error {
	dir, pos, _, err := dirFlag("passwd", args)
	if err != nil {
		return err
	}
	if len(pos) == 0 {
		return fmt.Errorf("usage: vpnhub passwd <new-password>")
	}
	return call(dir, "POST", "/api/admin-password", map[string]string{"new": pos[0]}, nil)
}

// cmdPasskey shows the admin passkeys, or turns the passkey step off
// (locked out: lost phone, panel moved to another domain).
func cmdPasskey(args []string) error {
	dir, pos, _, err := dirFlag("passkey", args)
	if err != nil {
		return err
	}
	if len(pos) > 0 && pos[0] == "off" {
		if err := call(dir, "PUT", "/api/passkeys/required", map[string]bool{"required": false}, nil); err != nil {
			return err
		}
		fmt.Println("passkey sign-in turned off: the password alone signs in again")
		return nil
	}
	var out struct {
		Eligible bool   `json:"eligible"`
		Reason   string `json:"reason"`
		RPID     string `json:"rp_id"`
		Required bool   `json:"required"`
		Active   bool   `json:"active"`
		Passkeys []struct {
			Name   string `json:"name"`
			RPID   string `json:"rp_id"`
			Usable bool   `json:"usable"`
		} `json:"passkeys"`
	}
	if err := call(dir, "GET", "/api/passkeys", nil, &out); err != nil {
		return err
	}
	switch {
	case out.Active:
		fmt.Printf("passkey sign-in: on (%s)\n", out.RPID)
	case out.Required:
		fmt.Println("passkey sign-in: on, but no passkey works on the current domain, so only the password is asked")
	default:
		fmt.Println("passkey sign-in: off")
	}
	if !out.Eligible {
		fmt.Println("not available:", out.Reason)
	}
	for _, p := range out.Passkeys {
		note := ""
		if !p.Usable {
			note = " (not usable here)"
		}
		fmt.Printf("  %s  %s%s\n", p.Name, p.RPID, note)
	}
	fmt.Println("turn it off: vpnhub passkey off")
	return nil
}

// cmdRender prints configs straight from the data directory (debugging).
func cmdRender(args []string) error {
	fs := flag.NewFlagSet("render", flag.ExitOnError)
	dir := fs.String("dir", defaultDir(), "data directory")
	mode := fs.String("mode", "tun", "client mode")
	platform := fs.String("platform", "", "client platform")
	pos, err := parseFlags(fs, args)
	if err != nil {
		return err
	}
	if len(pos) == 0 {
		return fmt.Errorf("usage: vpnhub render server | client <user>")
	}
	store, err := core.Open(*dir)
	if err != nil {
		return err
	}
	var out []byte
	store.Read(func(s *core.Settings, st *core.State) {
		switch pos[0] {
		case "server":
			out, err = gen.ServerConfig(s, st, time.Now())
		case "client":
			if len(pos) < 2 {
				err = fmt.Errorf("user name required")
				return
			}
			u := st.FindUser(pos[1])
			if u == nil {
				err = core.ErrNotFound
				return
			}
			out, err = gen.ClientConfig(s, st, u, gen.ClientOptions{Mode: *mode, Platform: *platform})
		default:
			err = fmt.Errorf("unknown render target %q", pos[0])
		}
	})
	if err != nil {
		return err
	}
	fmt.Println(string(out))
	return nil
}
