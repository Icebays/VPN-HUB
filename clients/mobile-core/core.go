// Package vpnhubcore is a small gomobile wrapper around sing-box for the
// iOS (and Mac App Store) Network Extension. The extension runs sing-box with a local SOCKS
// inbound and moves packets from the utun device into it with
// hev-socks5-tunnel — the same design as the Android client.
//
// Build: gomobile bind -target ios -tags "$TAGS" -o Vpnhubcore.xcframework .
package vpnhubcore

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"sync"

	box "github.com/sagernet/sing-box"
	C "github.com/sagernet/sing-box/constant"
	"github.com/sagernet/sing-box/experimental/deprecated"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/log"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/json"
	"github.com/sagernet/sing/service"

	"github.com/icebays/vpn-hub/clients/mobile-core/keep"
)

var (
	mu       sync.Mutex
	instance *box.Box
	cancel   context.CancelFunc
)

// Start parses configJSON and starts sing-box. workDir holds the cache
// file and downloaded rule-sets.
func Start(configJSON string, workDir string) error {
	mu.Lock()
	defer mu.Unlock()
	if instance != nil {
		return errors.New("already running")
	}
	// Network Extensions are limited to about 50 MB, but not on the Mac.
	if runtime.GOOS != "darwin" {
		debug.SetMemoryLimit(30 << 20)
		debug.SetGCPercent(10)
	}
	if workDir != "" {
		keepCrash(workDir)
		if err := os.MkdirAll(workDir, 0o755); err != nil {
			return err
		}
		if err := os.Chdir(workDir); err != nil {
			return err
		}
	}

	ctx := boxContext(service.ContextWith(context.Background(), deprecated.NewStderrManager(log.StdLogger())))
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(configJSON))
	if err != nil {
		return err
	}
	ctx, stop := context.WithCancel(service.ExtendContext(ctx))
	b, err := box.New(box.Options{Context: ctx, Options: options})
	if err != nil {
		stop()
		return err
	}
	if err := b.Start(); err != nil {
		b.Close()
		stop()
		return err
	}
	instance, cancel = b, stop
	return nil
}

// keepCrash has the Go runtime write what it died of to crash.log in dir
// (the extension's own output goes nowhere). The next start reads it.
func keepCrash(dir string) {
	if os.MkdirAll(dir, 0o755) != nil {
		return
	}
	f, err := os.OpenFile(filepath.Join(dir, "crash.log"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return
	}
	defer f.Close() // the runtime keeps its own copy
	_ = debug.SetCrashOutput(f, debug.CrashOptions{})
}

// FreeMemory hands unused memory back to the system: iOS ends an
// extension that goes over its limit.
func FreeMemory() { debug.FreeOSMemory() }

// boxContext is include.Context with the "keep" outbound added.
func boxContext(ctx context.Context) context.Context {
	outbounds := include.OutboundRegistry()
	keep.Register(outbounds)
	return box.Context(ctx, include.InboundRegistry(), outbounds, include.EndpointRegistry(),
		include.DNSTransportRegistry(), include.ServiceRegistry(), include.CertificateProviderRegistry())
}

// Stop shuts sing-box down. It is safe to call when not running.
func Stop() error {
	mu.Lock()
	defer mu.Unlock()
	if instance == nil {
		return nil
	}
	err := instance.Close()
	cancel()
	instance, cancel = nil, nil
	debug.FreeOSMemory()
	return err
}

// Running reports whether sing-box is started.
func Running() bool {
	mu.Lock()
	defer mu.Unlock()
	return instance != nil
}

// Version returns the bundled sing-box version.
func Version() string { return C.Version }
