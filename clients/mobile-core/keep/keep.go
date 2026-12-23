// Package keep adds the "keep" outbound to sing-box: it carries traffic
// over the line a selector is on and watches that the line works, without
// testing the lines all the time as a urltest group does.
//
// Someone watching the network must not see every protocol of the hub being
// tried twice a minute. So the traffic itself is the test: while answers
// come back, nothing is sent. Only when new connections stay without an
// answer is the line in use tested, and only when that fails are the others
// tried, one after another, until one works.
//
//	{"type": "keep", "tag": "proxy", "outbound": "line", "default": "VLESS-Reality"}
//	{"type": "selector", "tag": "line", "outbounds": ["VLESS-Reality", "Hysteria2"]}
//
// The selector's order is the order they are tried in. The core for the
// other platforms is built with this package copied in: see
// packaging/core/source.sh.
package keep

import (
	"context"
	"math/rand/v2"
	"net"
	"sync"
	"sync/atomic"
	"time"

	"github.com/sagernet/sing-box/adapter"
	"github.com/sagernet/sing-box/adapter/outbound"
	"github.com/sagernet/sing-box/common/interrupt"
	"github.com/sagernet/sing-box/common/urltest"
	"github.com/sagernet/sing-box/log"
	"github.com/sagernet/sing-box/protocol/group"
	E "github.com/sagernet/sing/common/exceptions"
	M "github.com/sagernet/sing/common/metadata"
	N "github.com/sagernet/sing/common/network"
	"github.com/sagernet/sing/service"
)

const Type = "keep"

// Options of the outbound.
type Options struct {
	// Outbound is the tag of the selector that holds the lines.
	Outbound string `json:"outbound" reference:"outbound"`
	// Default is the line to start on, whatever the selector remembers.
	Default string `json:"default,omitempty" reference:"outbound"`
	// URL is asked for through a line to test it.
	URL string `json:"url,omitempty"`
}

// Register adds the outbound to a registry.
func Register(registry *outbound.Registry) {
	outbound.Register[Options](registry, Type, New)
}

// How long things may take. Variables for the tests.
var (
	answerWait  = 4 * time.Second         // a new connection without an answer
	testTimeout = 5 * time.Second         // one test
	retestAfter = time.Second             // before a failed line is tested again
	patience    = 2500 * time.Millisecond // for the line in use, before the others are tried
	quietMin    = 20 * time.Second        // after a test that passed
	quietMax    = 5 * time.Minute         // the same, when it keeps passing
	retryMin    = 15 * time.Second        // after every line failed
	retryMax    = 2 * time.Minute         // the same, when they keep failing
	gapMin      = 300 * time.Millisecond  // between one line and the next
	gapMax      = 1200 * time.Millisecond
)

type Outbound struct {
	outbound.Adapter
	ctx         context.Context
	manager     adapter.OutboundManager
	logger      log.ContextLogger
	history     *urltest.HistoryStorage
	selectorTag string
	defaultTag  string
	url         string
	selector    *group.Selector
	conns       *interrupt.Group
	test        func(ctx context.Context, url string, line N.Dialer) (uint16, error)

	lastAnswer atomic.Int64 // UnixNano of the last answer over the line in use

	access   sync.Mutex
	moved    context.Context // done when the line in use is given up
	move     context.CancelFunc
	checking bool
	checked  chan struct{} // closed when the check under way ends
	quietEnd time.Time     // no tests before
	quiet    time.Duration
	retry    time.Duration
}

// New makes the outbound; it is started with the box.
func New(ctx context.Context, router adapter.Router, logger log.ContextLogger, tag string, options Options) (adapter.Outbound, error) {
	if options.Outbound == "" {
		return nil, E.New("missing outbound")
	}
	k := &Outbound{
		Adapter:     outbound.NewAdapter(Type, tag, []string{N.NetworkTCP, N.NetworkUDP}, []string{options.Outbound}),
		ctx:         ctx,
		manager:     service.FromContext[adapter.OutboundManager](ctx),
		logger:      logger,
		history:     service.PtrFromContext[urltest.HistoryStorage](ctx),
		selectorTag: options.Outbound,
		defaultTag:  options.Default,
		url:         options.URL,
		conns:       interrupt.NewGroup(),
		test:        urltest.URLTest,
	}
	k.moved, k.move = context.WithCancel(ctx)
	return k, nil
}

func (k *Outbound) Start(stage adapter.StartStage, scope *adapter.Scope) error {
	if stage != adapter.StartStateStart {
		return nil
	}
	detour, loaded := k.manager.Outbound(k.selectorTag)
	if !loaded {
		return E.New("outbound not found: ", k.selectorTag)
	}
	selector, isSelector := detour.(*group.Selector)
	if !isSelector {
		return E.New("not a selector: ", k.selectorTag)
	}
	k.selector = selector
	if k.defaultTag != "" && !selector.SelectOutbound(k.defaultTag) {
		return E.New("default outbound not found: ", k.defaultTag)
	}
	return nil
}

func (k *Outbound) line() adapter.Outbound { return k.selector.Selected(N.NetworkTCP) }

func (k *Outbound) DialContext(ctx context.Context, network string, destination M.Socksaddr) (net.Conn, error) {
	for {
		k.access.Lock()
		moved := k.moved
		k.access.Unlock()
		line := k.line()
		start := time.Now()
		// Dropped packets keep the dial itself waiting, so it counts too.
		timer := time.AfterFunc(answerWait, func() { k.suspect(line, start) })
		// Still dialing when the line is given up: on over the next one.
		dialCtx, cancel := context.WithCancel(ctx)
		stop := context.AfterFunc(moved, cancel)
		conn, err := line.DialContext(dialCtx, network, destination)
		stop()
		if err != nil {
			timer.Stop()
			cancel()
			if moved.Err() != nil && ctx.Err() == nil && k.ctx.Err() == nil {
				continue
			}
			k.failed(ctx, err, line, start)
			// While the lines are looked at, the app waits for the answer
			// instead of getting an error. The core itself fetches its rule
			// lists this way, and does not start without them.
			if k.waitMove(ctx, moved) {
				continue
			}
			return nil, err
		}
		conn = &watchedConn{Conn: conn, keep: k, line: line, start: start, timer: timer, done: cancel}
		return k.conns.NewConn(conn, interrupt.IsExternalConnectionFromContext(ctx)), nil
	}
}

func (k *Outbound) ListenPacket(ctx context.Context, destination M.Socksaddr) (net.PacketConn, error) {
	line := k.line()
	start := time.Now()
	conn, err := line.ListenPacket(ctx, destination)
	if err != nil {
		k.failed(ctx, err, line, start)
		return nil, err
	}
	return k.conns.NewPacketConn(conn, interrupt.IsExternalConnectionFromContext(ctx)), nil
}

// waitMove waits for the check under way, if any, and tells whether it moved
// to another line.
func (k *Outbound) waitMove(ctx, moved context.Context) bool {
	k.access.Lock()
	checking, checked := k.checking, k.checked
	k.access.Unlock()
	if checking {
		select {
		case <-moved.Done():
		case <-checked:
		case <-ctx.Done():
		}
	}
	return moved.Err() != nil && ctx.Err() == nil && k.ctx.Err() == nil
}

// failed is told of a dial that did not work, unless the app gave up early.
func (k *Outbound) failed(ctx context.Context, err error, line adapter.Outbound, start time.Time) {
	if ctx.Err() == nil || E.IsTimeout(err) || time.Since(start) >= answerWait/2 {
		k.suspect(line, start)
	}
}

// answered notes that something came back over line.
func (k *Outbound) answered(line adapter.Outbound) {
	if line != k.line() {
		return
	}
	last := k.lastAnswer.Swap(time.Now().UnixNano())
	if last != 0 && time.Since(time.Unix(0, last)) < time.Second {
		return
	}
	k.access.Lock()
	k.quiet, k.retry = 0, 0
	k.access.Unlock()
}

func (k *Outbound) answeredSince(t time.Time) bool { return k.lastAnswer.Load() > t.UnixNano() }

// suspect is told of a connection made at start that got nowhere. One is
// often the far site's fault: the line is only tested when nothing else
// came back over it either.
func (k *Outbound) suspect(line adapter.Outbound, start time.Time) {
	if line != k.line() || k.answeredSince(start) || k.ctx.Err() != nil {
		return
	}
	k.access.Lock()
	defer k.access.Unlock()
	if k.checking || time.Now().Before(k.quietEnd) {
		return
	}
	k.checking = true
	k.checked = make(chan struct{})
	go k.check(line)
}

func (k *Outbound) check(line adapter.Outbound) {
	pause := k.settle(line)
	k.access.Lock()
	k.checking = false
	close(k.checked)
	k.quietEnd = time.Now().Add(pause)
	k.access.Unlock()
}

// settle tests line and, when it is dead, moves to one that works. It
// returns how long to leave the lines alone.
func (k *Outbound) settle(line adapter.Outbound) time.Duration {
	start := time.Now()
	// Twice, as one test can get lost. The others are not kept waiting for
	// all of it: whoever is behind this has no internet.
	result := make(chan bool, 1)
	go func() { result <- k.works(line) || k.sleep(retestAfter) && k.works(line) }()
	tested, works := false, false
	alive := func(wait time.Duration) bool {
		if !tested {
			select {
			case works = <-result:
				tested = true
			case <-time.After(wait):
			}
		}
		return works || k.answeredSince(start)
	}
	if alive(patience) {
		return k.next(&k.quiet, quietMin, quietMax)
	}
	k.logger.Info("line ", line.Tag(), " does not answer")
	for _, tag := range k.selector.All() {
		if tag == line.Tag() {
			continue
		}
		other, loaded := k.manager.Outbound(tag)
		if !loaded || !k.sleep(between(gapMin, gapMax)) {
			continue
		}
		// It came back, or someone chose another in the meantime.
		if alive(0) || k.line() != line {
			return quietMin
		}
		if !k.works(other) {
			continue
		}
		if alive(0) || k.line() != line {
			return quietMin
		}
		k.logger.Info("moved to line ", tag)
		k.selector.SelectOutbound(tag)
		// What is still open hangs on the dead line: apps connect again.
		k.conns.Interrupt(true)
		k.access.Lock()
		k.move()
		k.moved, k.move = context.WithCancel(k.ctx)
		k.quiet, k.retry = 0, 0
		k.access.Unlock()
		return quietMin
	}
	if alive(2*testTimeout + retestAfter) {
		return quietMin
	}
	return k.next(&k.retry, retryMin, retryMax)
}

func (k *Outbound) works(line adapter.Outbound) bool {
	ctx, cancel := context.WithTimeout(k.ctx, testTimeout)
	defer cancel()
	// A dial need not end with its context.
	result := make(chan uint16, 1)
	go func() {
		delay, err := k.test(ctx, k.url, line)
		if err != nil {
			k.logger.Debug("line ", line.Tag(), ": ", err)
			delay = 0
		} else if delay == 0 {
			delay = 1
		}
		result <- delay
	}()
	var delay uint16
	select {
	case delay = <-result:
	case <-ctx.Done():
	}
	if k.ctx.Err() != nil {
		return false
	}
	if k.history != nil {
		if delay == 0 {
			k.history.DeleteURLTestHistory(line.Tag())
		} else {
			k.history.StoreURLTestHistory(line.Tag(), &adapter.URLTestHistory{Time: time.Now(), Delay: delay})
		}
	}
	return delay != 0
}

// next doubles *d within [least, most] and returns it, not quite exactly.
func (k *Outbound) next(d *time.Duration, least, most time.Duration) time.Duration {
	k.access.Lock()
	defer k.access.Unlock()
	*d = min(max(*d*2, least), most)
	return between(*d*3/4, *d*5/4)
}

func (k *Outbound) sleep(d time.Duration) bool {
	select {
	case <-k.ctx.Done():
		return false
	case <-time.After(d):
		return true
	}
}

func between(a, b time.Duration) time.Duration { return a + rand.N(b-a+1) }

// watchedConn follows a connection until its first answer.
type watchedConn struct {
	net.Conn
	keep     *Outbound
	line     adapter.Outbound
	start    time.Time
	timer    *time.Timer
	done     context.CancelFunc
	answered atomic.Bool
	closed   atomic.Bool
}

func (c *watchedConn) Read(p []byte) (int, error) {
	n, err := c.Conn.Read(p)
	if n > 0 {
		if !c.answered.Swap(true) {
			c.timer.Stop()
			c.keep.answered(c.line)
		}
	} else if err != nil && !c.answered.Load() && !c.closed.Load() {
		// Cut off before anything came back, as injected resets do.
		c.keep.suspect(c.line, c.start)
	}
	return n, err
}

func (c *watchedConn) Close() error {
	c.closed.Store(true)
	c.timer.Stop()
	// The app would not wait any longer.
	if !c.answered.Load() && time.Since(c.start) >= answerWait/2 {
		c.keep.suspect(c.line, c.start)
	}
	defer c.done()
	return c.Conn.Close()
}

// After the first answer copying goes straight to the line's connection.
// Until then sing asks for the first read on its own.
func (c *watchedConn) NeedHandshakeForRead() bool { return !c.answered.Load() }
func (c *watchedConn) ReaderReplaceable() bool    { return c.answered.Load() }
func (c *watchedConn) WriterReplaceable() bool    { return true }
func (c *watchedConn) Upstream() any              { return c.Conn }
