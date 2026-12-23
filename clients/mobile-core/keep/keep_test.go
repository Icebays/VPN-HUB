package keep

import (
	"context"
	"errors"
	"io"
	"net"
	"os"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	box "github.com/sagernet/sing-box"
	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/adapter/outbound"
	"github.com/sagernet/sing-box/include"
	"github.com/sagernet/sing-box/log"
	"github.com/sagernet/sing-box/option"
	"github.com/sagernet/sing/common/json"
	M "github.com/sagernet/sing/common/metadata"
	N "github.com/sagernet/sing/common/network"
	"github.com/sagernet/sing/service"
)

// fake is a line: it answers, swallows everything, or cuts off.
type fake struct {
	outbound.Adapter
	mode  atomic.Int32
	dials atomic.Int32
	tests atomic.Int32
}

const (
	answers = iota
	silent
	resets
	refuses
	hangs // the dial itself, as with dropped packets
)

func (f *fake) DialContext(ctx context.Context, network string, destination M.Socksaddr) (net.Conn, error) {
	f.dials.Add(1)
	mode := f.mode.Load()
	if mode == refuses {
		return nil, errors.New("refused")
	}
	if mode == hangs {
		<-ctx.Done()
		return nil, ctx.Err()
	}
	near, far := net.Pipe()
	go func() {
		if mode == resets {
			far.Close()
			return
		}
		b := make([]byte, 64)
		for {
			n, err := far.Read(b)
			if err != nil {
				return
			}
			if f.mode.Load() == answers {
				far.Write(b[:n])
			}
		}
	}()
	return near, nil
}

func (f *fake) ListenPacket(ctx context.Context, destination M.Socksaddr) (net.PacketConn, error) {
	return nil, errors.New("no UDP")
}

func TestMain(m *testing.M) {
	answerWait, testTimeout, retestAfter, patience = 60*time.Millisecond, 50*time.Millisecond, 10*time.Millisecond, 25*time.Millisecond
	quietMin, quietMax = 100*time.Millisecond, 400*time.Millisecond
	retryMin, retryMax = 50*time.Millisecond, 100*time.Millisecond
	gapMin, gapMax = time.Millisecond, 2*time.Millisecond
	os.Exit(m.Run())
}

type rig struct {
	t     *testing.T
	keep  *Outbound
	lines map[string]*fake
}

func newRig(t *testing.T) *rig {
	r := &rig{t: t, lines: map[string]*fake{}}
	registry := include.OutboundRegistry()
	Register(registry)
	outbound.Register[struct{}](registry, "fake", func(ctx context.Context, _ adapter.Router, _ log.ContextLogger, tag string, _ struct{}) (adapter.Outbound, error) {
		f := &fake{Adapter: outbound.NewAdapter("fake", tag, []string{N.NetworkTCP}, nil)}
		r.lines[tag] = f
		return f, nil
	})
	ctx := box.Context(context.Background(), include.InboundRegistry(), registry, include.EndpointRegistry(),
		include.DNSTransportRegistry(), include.ServiceRegistry(), include.CertificateProviderRegistry())
	options, err := json.UnmarshalExtendedContext[option.Options](ctx, []byte(`{"log": {"disabled": true}, "outbounds": [
		{"type": "keep", "tag": "proxy", "outbound": "line", "default": "b"},
		{"type": "selector", "tag": "line", "outbounds": ["a", "b", "c"]},
		{"type": "fake", "tag": "a"}, {"type": "fake", "tag": "b"}, {"type": "fake", "tag": "c"}]}`))
	if err != nil {
		t.Fatal(err)
	}
	ctx = service.ExtendContext(ctx)
	b, err := box.New(box.Options{Context: ctx, Options: options})
	if err != nil {
		t.Fatal(err)
	}
	if err = b.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { b.Close() })
	proxy, _ := service.FromContext[adapter.OutboundManager](ctx).Outbound("proxy")
	r.keep = proxy.(*Outbound)
	r.keep.test = func(ctx context.Context, _ string, line N.Dialer) (uint16, error) {
		line.(*fake).tests.Add(1)
		conn, err := line.DialContext(ctx, "tcp", M.Socksaddr{})
		if err != nil {
			return 0, err
		}
		defer conn.Close()
		conn.SetDeadline(time.Now().Add(testTimeout))
		conn.Write([]byte("?"))
		_, err = conn.Read(make([]byte, 1))
		return 1, err
	}
	return r
}

// use opens a connection as an app does and waits a while for an answer.
func (r *rig) use(wait time.Duration) (net.Conn, bool) {
	conn, err := r.keep.DialContext(context.Background(), "tcp", M.Socksaddr{})
	if err != nil {
		return nil, false
	}
	conn.SetDeadline(time.Now().Add(wait))
	conn.Write([]byte("hello"))
	_, err = io.ReadFull(conn, make([]byte, 5))
	return conn, err == nil
}

func (r *rig) tests() (a, b, c int32) {
	return r.lines["a"].tests.Load(), r.lines["b"].tests.Load(), r.lines["c"].tests.Load()
}

func (r *rig) waitLine(want string) {
	r.t.Helper()
	for i := 0; i < 200; i++ {
		if r.keep.line().Tag() == want {
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	r.t.Fatalf("on %s, want %s", r.keep.line().Tag(), want)
}

func TestWorkingLineIsNeverTested(t *testing.T) {
	r := newRig(t)
	r.waitLine("b") // the default, not the first
	for i := 0; i < 20; i++ {
		conn, ok := r.use(time.Second)
		if !ok {
			t.Fatal("no answer")
		}
		time.Sleep(10 * time.Millisecond)
		conn.Close()
	}
	time.Sleep(2 * answerWait)
	if a, b, c := r.tests(); a+b+c != 0 {
		t.Fatalf("tests %d %d %d", a, b, c)
	}
}

func TestOneDeadSiteDoesNotTouchTheOtherLines(t *testing.T) {
	r := newRig(t)
	// Dead sites and nothing else: the line is tested, less and less often.
	r.lines["b"].mode.Store(resets)
	r.keep.test = func(ctx context.Context, _ string, line N.Dialer) (uint16, error) {
		line.(*fake).tests.Add(1)
		return 1, nil
	}
	end := time.Now().Add(time.Second)
	for time.Now().Before(end) {
		if conn, _ := r.use(20 * time.Millisecond); conn != nil {
			conn.Close()
		}
	}
	a, b, c := r.tests()
	if a+c != 0 || b < 1 || b > 6 {
		t.Fatalf("tests %d %d %d", a, b, c)
	}
	r.waitLine("b")
}

func TestMovesOnOneByOne(t *testing.T) {
	for name, mode := range map[string]int32{"silent": silent, "resets": resets, "refuses": refuses} {
		t.Run(name, func(t *testing.T) {
			r := newRig(t)
			if _, ok := r.use(time.Second); !ok {
				t.Fatal("no answer")
			}
			open, _ := r.use(time.Second)
			r.lines["a"].mode.Store(mode)
			r.lines["b"].mode.Store(mode)
			time.Sleep(time.Millisecond)
			conn, ok := r.use(answerWait * 2)
			if ok != (mode == refuses) {
				// A refused dial is made again over the next line.
				t.Fatal("answered: ", ok)
			}
			if conn != nil {
				conn.Close()
			}
			r.waitLine("c")
			if a, b, c := r.tests(); a != 1 || b != 2 || c != 1 {
				t.Fatalf("tests %d %d %d", a, b, c)
			}
			// Connections on the dead line are closed.
			open.SetReadDeadline(time.Now().Add(time.Second))
			if _, err := open.Read(make([]byte, 1)); err == nil || errors.Is(err, context.DeadlineExceeded) {
				t.Fatal("still open: ", err)
			}
			if _, ok := r.use(time.Second); !ok {
				t.Fatal("no answer over the new line")
			}
		})
	}
}

func TestDialsUnderWayMoveToo(t *testing.T) {
	r := newRig(t)
	r.lines["b"].mode.Store(hangs)
	r.lines["a"].mode.Store(hangs)
	if _, ok := r.use(20 * answerWait); !ok {
		t.Fatal("no answer")
	}
	r.waitLine("c")
}

func TestRefusedDialsWaitForTheNextLine(t *testing.T) {
	r := newRig(t)
	r.lines["b"].mode.Store(refuses)
	r.lines["a"].mode.Store(refuses)
	if _, ok := r.use(20 * answerWait); !ok {
		t.Fatal("no answer")
	}
	r.waitLine("c")
}

func TestAChoiceMadeMeanwhileStays(t *testing.T) {
	r := newRig(t)
	r.lines["b"].mode.Store(silent)
	r.lines["a"].mode.Store(silent)
	go r.use(answerWait * 2)
	for r.lines["b"].tests.Load() == 0 {
		time.Sleep(time.Millisecond)
	}
	r.keep.selector.SelectOutbound("a")
	time.Sleep(10 * testTimeout)
	if got := r.keep.line().Tag(); got != "a" {
		t.Fatal("moved to ", got)
	}
}

func TestAllDeadThenBack(t *testing.T) {
	r := newRig(t)
	for _, f := range r.lines {
		f.mode.Store(refuses)
	}
	var wg sync.WaitGroup
	for i := 0; i < 50; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); r.use(20 * time.Millisecond) }()
		time.Sleep(10 * time.Millisecond)
	}
	wg.Wait()
	r.waitLine("b")
	if a, _, _ := r.tests(); a < 1 || a > 8 {
		t.Fatal("rounds: ", a)
	}
	for _, f := range r.lines {
		f.mode.Store(answers)
	}
	if _, ok := r.use(time.Second); !ok {
		t.Fatal("no answer after the network came back")
	}
}
