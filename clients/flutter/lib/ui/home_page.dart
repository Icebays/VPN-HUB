import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controller.dart';
import '../core/diagnosis.dart';
import '../geo.dart';
import '../models.dart';
import 'flag.dart';
import 'glass.dart';
import 'hop_page.dart';
import 'world_map.dart';
import 'router_page.dart';
import 'status_card.dart';
import 'theme.dart';

import 'package:url_launcher/url_launcher.dart';

import '../i18n.dart';

/// The connect screen: a world map filling the whole screen (the servers,
/// where this device is, the line to the server in use), the logo
/// floating at the top and the VPN box (state, host, line, connect /
/// pause) floating at the bottom, within reach of the thumb. On a wide
/// window the box, network and lines sit in a panel on the left.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller, this.sidebar = false});
  final AppController controller;

  /// The window shows the sidebar, which has the logo already.
  final bool sidebar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final p = c.active;
        final pad = MediaQuery.paddingOf(context);
        return LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 860;
            final side = wide ? 36.0 : 16.0;
            final top = [if (p == null) _Header(sidebar: sidebar && !wide), if (c.message != null) _Message(text: c.message!), _UpdateCard(controller: c)];
            if (p == null) {
              return ListView(padding: EdgeInsets.fromLTRB(side, pad.top + 6, side, pad.bottom + 24), children: [...top, const _Empty()]);
            }
            return wide ? _WideStage(controller: c, sidebar: sidebar) : _Stage(controller: c, top: top);
          },
        );
      },
    );
  }
}

/// The recent events ("最近動態"), newest first.
List<Widget> activityList(BuildContext context, AppController controller) {
  final ev = controller.events.take(6).toList();
  if (ev.isEmpty) return const [];
  String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  return [
    SectionTitle(tr('最近動態')),
    Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          children: [
            for (final e in ev)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 48, child: Text(hm(e.time), style: Theme.of(context).textTheme.bodySmall)),
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(top: 6, right: 10),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: e.warn ? Hue.amber : Hue.line),
                    ),
                    Expanded(child: Text(e.text)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  ];
}

/// Phones: the map under everything, two buttons at the top, the panel at
/// the bottom. The map keeps what matters in the part they leave free.
class _Stage extends StatefulWidget {
  const _Stage({required this.controller, required this.top});
  final AppController controller;
  final List<Widget> top;

  @override
  State<_Stage> createState() => _StageState();
}

class _StageState extends State<_Stage> {
  // The room the buttons and the panel take from the map.
  double _top = 120, _bottom = 330;
  final _details = ValueNotifier(false);

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final s = _stateOf(c);
    final pad = MediaQuery.paddingOf(context);
    const side = 16.0;
    return LayoutBuilder(
      builder: (context, box) {
        return Stack(
          fit: StackFit.expand,
          children: [
            _Map(
              controller: c,
              state: s,
              insets: EdgeInsets.only(top: _top, bottom: _bottom),
              details: _details,
            ),
            // A soft fade under the status bar and the buttons.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: _top + 10,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Hue.bg.withValues(alpha: .92), Hue.bg.withValues(alpha: .6), Hue.bg.withValues(alpha: 0)],
                      stops: const [0, .55, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: side,
              right: side,
              child: _Measure(
                onSize: (z) => setState(() => _top = z.height),
                child: Padding(
                  padding: EdgeInsets.only(top: pad.top + 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [const SizedBox(height: 52), ...widget.top], // The room of _Chips.
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _Panel(controller: c, room: box.maxHeight - pad.top - 60, onCover: (h) => setState(() => _bottom = h)),
            ),
            _Chips(controller: c, state: s, margins: EdgeInsets.fromLTRB(side, pad.top + 8, side, 0), open: _details),
          ],
        );
      },
    );
  }
}

/// How far up the panel is: the state and the buttons; also the host and
/// the country; everything.
enum _Detent { small, medium, large }

/// The connection card of a phone, as on the iPhone: it reaches down to
/// the bottom of the screen, around the tab bar floating on it, and is
/// pulled up for more or down to see the map.
class _Panel extends StatefulWidget {
  const _Panel({required this.controller, required this.room, required this.onCover});
  final AppController controller;

  /// The height it may grow to, from the bottom of the screen.
  final double room;

  /// Told how much of the screen it covers, for the map.
  final ValueChanged<double> onCover;

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> with SingleTickerProviderStateMixin {
  static const _edge = 8.0, _grabber = 22.0, _side = 14.0;

  var _detent = _Detent.medium;
  double _top = 64, _rows = 70, _actions = 64;
  double? _target, _cover;
  bool _dragging = false;
  _State? _last;

  /// The height of the part above the tab bar.
  late final _height = AnimationController.unbounded(vsync: this);
  final _scroll = ScrollController();

  @override
  void dispose() {
    _height.dispose();
    _scroll.dispose();
    super.dispose();
  }

  double _of(_Detent d, double large) => switch (d) {
    _Detent.small => math.min(_grabber + _top + _actions, large),
    _Detent.medium => math.min(_grabber + _top + _rows + _actions, large),
    _Detent.large => large,
  };

  void _go(_Detent d) => setState(() => _detent = d);

  /// Moves to [to], from wherever it is and as fast as it is going.
  void _settle(double to, [double velocity = 0]) {
    if (_target == null || MediaQuery.disableAnimationsOf(context)) {
      _height.value = to;
    } else {
      _height.animateWith(SpringSimulation(SpringDescription.withDampingRatio(mass: 1, stiffness: 320, ratio: .88), _height.value, to, velocity));
    }
    _target = to;
  }

  void _drag(double dy, double large) {
    _dragging = true;
    _height.value = (_height.value - dy).clamp(_of(_Detent.small, large) - 24, large + 16);
  }

  /// Lets go: on to the height nearest to where the throw would end.
  void _drop(double velocity, double large) {
    if (!_dragging) return;
    _dragging = false;
    final end = _height.value - velocity * .18;
    final next = _Detent.values.reduce((a, b) => (_of(a, large) - end).abs() <= (_of(b, large) - end).abs() ? a : b);
    if (next != _Detent.large && _scroll.hasClients) _scroll.jumpTo(0);
    _settle(_of(next, large), -velocity);
    _go(next);
  }

  /// Dragging the list down from its top moves the panel.
  bool _listMoved(ScrollNotification n, double large) {
    if (n.depth != 0) return false;
    if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0) {
      _drag(-n.overscroll, large);
    } else if (n is ScrollUpdateNotification && n.dragDetails != null && _dragging && (n.scrollDelta ?? 0) > 0) {
      _drag(-n.scrollDelta!, large);
    } else if (n is ScrollEndNotification && _dragging) {
      final v = n.dragDetails?.primaryVelocity ?? 0;
      // Not while the list is being told that it ended.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _drop(v, large);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, s = _stateOf(c);
    // Show the line flying to the server.
    if (s == _State.connecting && _last != null && _last != s) _detent = _Detent.small;
    _last = s;

    // The part behind the tab bar, or above the system's own bar.
    final under = math.max(MediaQuery.paddingOf(context).bottom - _edge, 0.0);
    final large = math.max(widget.room - under - _edge, 120.0);
    // Too short for anything but a list (a phone on its side).
    final short = _grabber + _top + _actions + 40 > large;
    final to = short ? large : _of(_detent, large);
    if (to != _target && !_dragging) _settle(to);
    final cover = (short ? large : math.min(to, _of(_Detent.medium, large))) + under + _edge;
    if (cover != _cover) {
      _cover = cover;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onCover(cover);
      });
    }

    final top = _Measure(
      onSize: (z) => setState(() => _top = z.height),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _side),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (c.lanRouter != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _RouterCard(controller: c, margin: EdgeInsets.zero),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _VpnState(controller: c),
            ),
          ],
        ),
      ),
    );
    final shape = RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28), bottom: Radius.circular(36)),
      side: BorderSide(color: Hue.line),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(_edge, 0, _edge, _edge),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          // On a big or unfolded phone it keeps a phone's width.
          constraints: const BoxConstraints(maxWidth: 520),
          child: GestureDetector(
            onVerticalDragUpdate: short ? null : (d) => _drag(d.delta.dy, large),
            onVerticalDragEnd: short ? null : (d) => _drop(d.primaryVelocity ?? 0, large),
            onVerticalDragCancel: short ? null : () => _drop(0, large),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: shape,
                shadows: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: Hue.p.dark ? .45 : .14),
                    blurRadius: 28,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Hue.card,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: AnimatedBuilder(
                  animation: _height,
                  builder: (context, child) {
                    // Pulled below its smallest, it slides down whole
                    // instead of squeezing what is in it.
                    final h = _height.value + under, whole = math.max(h, short ? 0.0 : _of(_Detent.small, large) + under + .01);
                    return SizedBox(
                      height: h,
                      child: OverflowBox(alignment: Alignment.topCenter, minHeight: whole, maxHeight: whole, child: child),
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        button: true,
                        label: tr('拉動以顯示更多'),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _go(_Detent.values[(_detent.index + 1) % 3]),
                          child: SizedBox(
                            height: _grabber,
                            child: Center(
                              child: Container(
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(color: Hue.muted.withValues(alpha: .45), borderRadius: BorderRadius.circular(2)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!short) top,
                      Expanded(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (n) => _listMoved(n, large),
                          child: ScrollConfiguration(
                            // The panel moves instead of a glow or a stretch.
                            behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
                            child: SingleChildScrollView(
                              controller: _scroll,
                              physics: _detent == _Detent.large || short ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (short) top,
                                  _Measure(
                                    onSize: (z) => setState(() => _rows = z.height),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          const Divider(indent: 12, endIndent: 12),
                                          _VpnChoices(controller: c),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(_side, 4, _side, 12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        _NetworkCard(controller: c),
                                        SectionTitle(tr('線路')),
                                        NodeList(controller: c),
                                        ...activityList(context, c),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      _Measure(
                        onSize: (z) => setState(() => _actions = z.height),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(_side, 8, _side, 4),
                          child: _VpnActions(controller: c),
                        ),
                      ),
                      SizedBox(height: under),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wide windows: the map fills the window; the VPN box, network and lines
/// are in a panel on the left.
class _WideStage extends StatefulWidget {
  const _WideStage({required this.controller, required this.sidebar});
  final AppController controller;
  final bool sidebar;

  @override
  State<_WideStage> createState() => _WideStageState();
}

class _WideStageState extends State<_WideStage> {
  final _details = ValueNotifier(false);

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller, sidebar = widget.sidebar;
    final pad = MediaQuery.paddingOf(context);
    const gap = 16.0, panel = 430.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        _Map(
          controller: c,
          state: _stateOf(c),
          insets: EdgeInsets.only(left: gap + panel, top: pad.top + gap + 48, bottom: pad.bottom + gap),
          details: _details,
        ),
        Positioned(
          left: gap,
          top: pad.top + gap,
          bottom: pad.bottom + gap,
          width: panel,
          child: _Floating(
            radius: 28,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: ColoredBox(
                color: Hue.bg,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
                  children: [
                    _Header(sidebar: sidebar),
                    if (c.message != null) _Message(text: c.message!),
                    _UpdateCard(controller: c),
                    if (c.lanRouter != null) ...[const SizedBox(height: 8), _RouterCard(controller: c)],
                    const SizedBox(height: 10),
                    _VpnBox(controller: c),
                    const SizedBox(height: 18),
                    _NetworkCard(controller: c),
                    ...activityList(context, c),
                  ],
                ),
              ),
            ),
          ),
        ),
        _Chips(controller: c, state: _stateOf(c), margins: EdgeInsets.fromLTRB(gap * 2 + panel, pad.top + gap, gap, 0), open: _details),
      ],
    );
  }
}

/// A soft shadow under what floats over the map.
class _Floating extends StatelessWidget {
  const _Floating({required this.child, this.radius = 22});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: Hue.p.dark ? .45 : .14),
          blurRadius: 28,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: child,
  );
}

/// Tells its parent its size after each layout that changes it.
class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onSize, required super.child});
  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasure(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure renderObject) => renderObject.onSize = onSize;
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onSize);
  ValueChanged<Size> onSize;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    final z = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onSize(z);
    });
  }
}

/// The world map: every host, where this device is, and the line to the
/// host in use. Tapping a host picks it; tapping the one in use opens the
/// line picker.
class _Map extends StatefulWidget {
  const _Map({required this.controller, required this.state, required this.insets, required this.details});
  final AppController controller;
  final _State state;

  /// What the header and the box cover.
  final EdgeInsets insets;

  /// Whether the state card of [_Chips] is open.
  final ValueNotifier<bool> details;

  @override
  State<_Map> createState() => _MapState();
}

class _MapState extends State<_Map> {
  World? _world;

  @override
  void initState() {
    super.initState();
    World.load().then((w) {
      if (mounted) setState(() => _world = w);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final w = _world;
    // Hosts at the same place share one pin.
    final groups = <String, List<Profile>>{};
    final at = <String, LatLon>{};
    if (w != null) {
      for (final p in c.profiles) {
        final l = p.location == null ? null : w.locate(p.location!);
        if (l == null) continue;
        final key = '${l.lon.toStringAsFixed(1)},${l.lat.toStringAsFixed(1)}';
        groups.putIfAbsent(key, () => []).add(p);
        at[key] = l;
      }
    }
    final pins = <MapPin>[];
    final members = <String, List<Profile>>{};
    for (final MapEntry(:key, :value) in groups.entries) {
      final lead = value.firstWhere((p) => p.id == c.activeId, orElse: () => value.first);
      members[lead.id] = value;
      pins.add(MapPin(id: lead.id, at: at[key]!, label: value.length == 1 ? lead.name : '${lead.name} +${value.length - 1}'));
    }
    final me = w == null || c.me == null ? null : w.locate(c.me!);
    // Multi Hop: the exit traffic goes on to from the server.
    MapPin? exitPin;
    final ex = c.hopping ? c.active?.hopExit : null;
    if (w != null && ex != null) {
      final spot = Spot(country: ex.country);
      final where = ex.lat != null && ex.lon != null ? LatLon(ex.lon!, ex.lat!) : w.locate(spot);
      if (where != null) {
        exitPin = MapPin(id: 'exit:${ex.id}', at: where, label: tr('出口 {}', [hopExitLabel(ex, ex.country == null ? null : w.countryName(spot))]));
      }
    }
    final phase = switch (widget.state) {
      _State.on => MapPhase.on,
      _State.connecting => MapPhase.connecting,
      _ => MapPhase.idle,
    };
    final where = _seenFrom(w, c, phase == MapPhase.on);
    final ins = widget.insets;
    return Stack(
      fit: StackFit.expand,
      children: [
        WorldMap(
          pins: pins,
          selected: c.activeId,
          me: me,
          exit: exitPin,
          phase: phase,
          semanticLabel: '${_title(widget.state)}${where == null ? '' : '，$where'}',
          insets: ins,
          onPinTap: (id) {
            final group = members[id] ?? const [];
            HapticFeedback.selectionClick();
            if (group.length > 1) {
              showHostPicker(context, c);
            } else if (id == c.activeId) {
              showLinePicker(context, c);
            } else {
              final p = c.profiles.where((p) => p.id == id).firstOrNull;
              if (p != null) c.selectProfile(p);
            }
          },
        ),
        // A touch anywhere else on the map closes the card.
        ListenableBuilder(
          listenable: widget.details,
          builder: (context, _) => widget.details.value
              ? Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => widget.details.value = false)
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// The name of the country traffic is seen from: the device's while off,
/// the host's once connected.
String? _seenFrom(World? w, AppController c, bool on) {
  final at = on ? c.active?.location ?? c.me : c.me;
  return w == null || at == null ? null : w.countryName(at);
}

/// The two buttons over the map, in one row: the state at the left, which
/// grows into a card, and the line in use at the right. Above everything
/// else on the page: on a small screen the open card needs the room of the
/// connection box.
class _Chips extends StatelessWidget {
  const _Chips({required this.controller, required this.state, required this.margins, required this.open});
  final AppController controller;
  final _State state;
  final EdgeInsets margins;
  final ValueNotifier<bool> open;

  @override
  Widget build(BuildContext context) {
    final on = state == _State.on;
    return Positioned.fill(
      left: margins.left,
      top: margins.top,
      right: margins.right,
      bottom: MediaQuery.paddingOf(context).bottom + 8, // It scrolls if it must.
      child: ListenableBuilder(
        listenable: open,
        builder: (context, _) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: FutureBuilder(
                future: World.load(),
                initialData: World.loaded,
                builder: (context, world) {
                  final where = _seenFrom(world.data, controller, on);
                  return StatusCard(
                    controller: controller,
                    icon: _icon(state),
                    tone: _tone(state),
                    text: where == null
                        ? _title(state)
                        : on
                        ? tr('經{}連線', [where])
                        : tr('你在{}', [where]),
                    short: where,
                    open: open.value,
                    onToggle: () {
                      HapticFeedback.selectionClick();
                      open.value = !open.value;
                    },
                  );
                },
              ),
            ),
            if (!open.value) ...[const SizedBox(width: 8), _LinePill(controller: controller)],
          ],
        ),
      ),
    );
  }
}

/// Logo and name.
class _Header extends StatelessWidget {
  const _Header({required this.sidebar});

  /// The window shows the sidebar, which has the logo already.
  final bool sidebar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: Row(
        children: [
          if (sidebar)
            Text(tr('連接'), style: Theme.of(context).textTheme.headlineSmall)
          else ...[
            const BrandMark(size: 34, tile: true),
            const SizedBox(width: 10),
            Text(
              'VPN-HUB',
              style: TextStyle(fontFamily: 'Barlow', fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: .8, color: Hue.text),
            ),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Hue.coral.withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.error_outline, color: Hue.coral, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

/// This version of the app is old, or too old to connect.
class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final u = controller.appUpdate;
    if (u == null) return const SizedBox.shrink();
    final color = u.tooOld ? Hue.coral : Hue.amber;
    final until = u.until, progress = controller.updateProgress;
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      // Not see-through: on a phone it lies on the map.
      decoration: BoxDecoration(color: Color.alphaBlend(color.withValues(alpha: .12), Hue.card), borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(u.tooOld ? tr('這個版本太舊，不能連接') : tr('有新版本 {}', [u.wanted]), style: Theme.of(context).textTheme.titleSmall)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            u.tooOld ? tr('管理員要求 {} 或以上，你用的是 {}。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。', [u.wanted, u.current]) : tr('你用的是 {}。舊版有些功能可能用不到，亦可能有已修正的安全和連線問題。', [u.current]),
          ),
          if (until != null) ...[
            const SizedBox(height: 4),
            Text(tr('可以用到 {}，之後要更新才能連接。', [hm(until)])),
          ],
          if (u.tooOld && until == null && !u.mayConnect) ...[const SizedBox(height: 4), Text(tr('更新用的 30 分鐘今日已用過，明天可以再用。'))],
          if (u.url == null) ...[const SizedBox(height: 4), Text(tr('請向管理員索取新版本。'))],
          const SizedBox(height: 4),
          if (progress != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      value: progress,
                      color: Hue.accent,
                      backgroundColor: Hue.line,
                      borderRadius: BorderRadius.circular(3),
                      minHeight: 6,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(tr('下載中 {}%', [(progress * 100).floor()])),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (u.direct)
                  FilledButton(onPressed: controller.downloadUpdate, child: Text(tr('更新')))
                else if (u.url != null)
                  FilledButton(
                    onPressed: () => launchUrl(Uri.parse(u.url!), mode: LaunchMode.externalApplication),
                    child: Text(tr('更新')),
                  ),
                if (u.mayConnect) TextButton(onPressed: controller.connectToUpdate, child: Text(tr('先連 30 分鐘去更新'))),
                if (!u.tooOld) TextButton(onPressed: controller.closeUpdate, child: Text(tr('稍後'))),
              ],
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 72),
    child: Column(
      children: [
        const BrandMark(size: 88, tile: true),
        const SizedBox(height: 22),
        Text(tr('還沒有訂閱'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          tr('在「訂閱」頁掃描管理員給你的二維碼，\n或貼上 vpnhub:// 鏈接。'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Hue.muted, height: 1.5),
        ),
      ],
    ),
  );
}

// ---------- state shared by the rosette and the box ----------

enum _State { off, connecting, on, paused, routerPaused, stopping, error }

_State _stateOf(AppController c) {
  if (c.paused && !c.connected && c.status != CoreStatus.connecting) return c.autoPaused ? _State.routerPaused : _State.paused;
  return switch (c.status) {
    CoreStatus.connected => _State.on,
    CoreStatus.connecting => _State.connecting,
    CoreStatus.stopping => _State.stopping,
    CoreStatus.error => _State.error,
    CoreStatus.stopped => _State.off,
    CoreStatus.paused => _State.paused,
  };
}

Color _tone(_State s) => switch (s) {
  _State.on || _State.routerPaused => Hue.ok,
  _State.paused => Hue.amber,
  _State.off || _State.error => Hue.coral,
  _State.connecting || _State.stopping => Hue.accent,
};

IconData _icon(_State s) => switch (s) {
  _State.on || _State.routerPaused => Icons.shield,
  _State.paused => Icons.pause,
  _State.error => Icons.gpp_maybe_outlined,
  _State.connecting || _State.stopping => Icons.more_horiz,
  _State.off => Icons.shield_outlined,
};

String _title(_State s) => switch (s) {
  _State.on => tr('已受保護'),
  _State.routerPaused => tr('由路由器保護'),
  _State.paused => tr('已暫停'),
  _State.connecting => tr('連接中…'),
  _State.stopping => tr('斷開中…'),
  _State.error => tr('連接失敗'),
  _State.off => tr('未受保護'),
};

// ---------- line button (top right) ----------

class _LinePill extends StatelessWidget {
  const _LinePill({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final (text, color) = switch (c.connected ? c.diagnosis?.condition ?? NetCondition.unknown : NetCondition.unknown) {
      NetCondition.normal => (tr('網絡正常'), Hue.ok),
      NetCondition.udpRestricted => (tr('UDP 受限'), Hue.amber),
      NetCondition.serverUnreachable => (tr('伺服器無法連接'), Hue.coral),
      NetCondition.offline => (tr('沒有網絡'), Hue.coral),
      NetCondition.unknown => (c.connected ? tr('偵測中') : tr('未連接'), Hue.muted),
    };
    final mode = c.settings.selection;
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    final node = c.connected && current != null ? c.active?.nodeByTag(current) : null;
    final name = node != null
        ? NodeInfo.protoLabel(node.proto)
        : switch (mode) {
            SelectionMode.smart => tr('智能選擇'),
            SelectionMode.auto => tr('最低延遲'),
            SelectionMode.manual => tr('手動選擇'),
          };
    return Semantics(
      button: true,
      label: tr('線路：{}，{}', [name, text]),
      excludeSemantics: true,
      child: Material(
        color: Hue.card.withValues(alpha: .9),
        shape: StadiumBorder(side: BorderSide(color: Hue.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showNetworkSheet(context, c),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(mode == SelectionMode.manual ? Icons.alt_route : Icons.bolt, size: 18, color: Hue.accent),
                  const SizedBox(width: 6),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(tr('線路'), style: t.labelSmall?.copyWith(color: Hue.muted, height: 1.1)),
                          const SizedBox(width: 5),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                          ),
                          const SizedBox(width: 3),
                          Text(text, style: t.labelSmall?.copyWith(color: color == Hue.muted ? Hue.muted : color, height: 1.1)),
                        ],
                      ),
                      Text(
                        name,
                        style: t.labelLarge?.copyWith(color: Hue.text, fontWeight: FontWeight.w700, height: 1.2),
                      ),
                    ],
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.expand_more, size: 20, color: Hue.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line button's sheet: every line, the selection mode and the
/// network's state, then the recent events.
Future<void> showNetworkSheet(BuildContext context, AppController c) {
  unawaited(c.linesShown());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      maxChildSize: .92,
      builder: (context, scroll) => ListenableBuilder(
        listenable: c,
        builder: (context, _) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.paddingOf(context).bottom + 18),
          children: [
            Text(tr('線路'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
            NodeList(controller: c, onPicked: () => Navigator.of(context).pop()),
            SectionTitle(tr('網絡')),
            _NetworkCard(controller: c),
            ...activityList(context, c),
          ],
        ),
      ),
    ),
  );
}

// ---------- the VPN box ----------

/// The VPN box of a wide window: the state, the choices and the buttons.
class _VpnBox extends StatelessWidget {
  const _VpnBox({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 14, 6, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _VpnState(controller: controller),
          ),
          const SizedBox(height: 8),
          const Divider(indent: 12, endIndent: 12),
          _VpnChoices(controller: controller),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: _VpnActions(controller: controller),
          ),
        ],
      ),
    ),
  );
}

/// What is happening, and for how long.
class _VpnState extends StatefulWidget {
  const _VpnState({required this.controller});
  final AppController controller;

  @override
  State<_VpnState> createState() => _VpnStateState();
}

class _VpnStateState extends State<_VpnState> {
  late _State _last = _stateOf(widget.controller);

  /// A tap of the Taptic Engine when the tunnel comes up or fails.
  void _feel(_State s) {
    if (s == _last) return;
    final was = _last;
    _last = s;
    if (s == _State.on && was == _State.connecting) {
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 120), HapticFeedback.successNotification);
    } else if (s == _State.error) {
      HapticFeedback.errorNotification();
    } else if (s == _State.off && was == _State.stopping) {
      HapticFeedback.lightImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final t = Theme.of(context).textTheme;
    final s = _stateOf(c);
    _feel(s);
    String hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final Widget sub = switch (s) {
      _State.on => _Uptime(since: c.connectedSince),
      _State.routerPaused => Text(tr('「{}」已為整個網絡翻牆，離開後自動恢復', [c.lanRouter?.name ?? tr('路由器')])),
      _State.paused => Text(tr('{} 自動恢復', [hm(c.pausedUntil!)])),
      _State.connecting => Text(tr('正在建立加密通道')),
      _State.stopping => Text(tr('正在關閉加密通道')),
      _State.error => Text(tr('請重試，或換一條線路')),
      _State.off => Text(tr('你的網絡流量沒有受到保護')),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Level with the middle of the title.
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(top: 12, right: 10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _tone(s),
            boxShadow: [BoxShadow(color: _tone(s).withValues(alpha: .45), blurRadius: 8)],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                child: Text(
                  _title(s),
                  key: ValueKey(s),
                  style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              DefaultTextStyle.merge(
                style: t.bodyMedium?.copyWith(color: Hue.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                child: sub,
              ),
              // Once connected or behind the router, it worked.
              if (c.restricted && s != _State.on && s != _State.routerPaused) const _RestrictedNote(),
            ],
          ),
        ),
      ],
    );
  }
}

/// This network blocks VPNs.
class _RestrictedNote extends StatelessWidget {
  const _RestrictedNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: CustomPaint(size: const Size(18, 18), painter: _CellPainter(Hue.coral)),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            tr('你處於受限制網絡，連線可能受影響'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Hue.coral, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

/// Someone behind the bars of a cell (the same drawing as CellIcon in
/// Panel.swift), on a grid of 18.
class _CellPainter extends CustomPainter {
  const _CellPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 18);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(RRect.fromLTRBR(1.25, 1.25, 16.75, 16.75, const Radius.circular(3)), line);
    for (final x in const [5.1, 9.0, 12.9]) {
      canvas.drawLine(Offset(x, 1.25), Offset(x, 16.75), line);
    }
    final body = Paint()..color = color.withValues(alpha: .45);
    canvas.drawCircle(const Offset(9, 6.9), 2.7, body);
    canvas.drawPath(
      Path()
        ..moveTo(3.6, 16)
        ..cubicTo(3.6, 8.8, 14.4, 8.8, 14.4, 16)
        ..close(),
      body,
    );
  }

  @override
  bool shouldRepaint(_CellPainter old) => old.color != color;
}

/// The host in use and, with Multi Hop, the exit country.
class _VpnChoices extends StatelessWidget {
  const _VpnChoices({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller, p = c.active!, hosts = c.profiles.length;
    String host() {
      final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
      final n = (current == null ? null : p.nodeByTag(current)) ?? p.nodes.firstOrNull;
      return n?.host ?? Uri.tryParse(p.subUrl)?.host ?? '';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PickRow(
          icon: Icons.dns_outlined,
          label: tr('主機'),
          title: p.name,
          sub: hosts > 1 ? tr('{} · 共 {} 部主機', [host(), hosts]) : host(),
          onTap: () => showHostPicker(context, c),
        ),
        if (p.hopEnabled) ...[const Divider(indent: 60, endIndent: 12), _CountryRow(controller: c)],
      ],
    );
  }
}

/// Connect, disconnect, pause.
class _VpnActions extends StatelessWidget {
  const _VpnActions({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller, s = _stateOf(c);
    final working = c.busy || s == _State.connecting || s == _State.stopping;
    final pauses = [(Duration(minutes: 15), tr('暫停 15 分鐘')), (Duration(minutes: 30), tr('暫停 30 分鐘')), (Duration(hours: 2), tr('暫停 2 小時'))];
    final Widget actions = switch (s) {
      _State.on => Row(
        children: [
          Expanded(
            child: GlassAction(label: tr('斷開'), symbol: 'power', icon: Icons.power_settings_new, onPressed: c.busy ? null : c.toggle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GlassMenuAction(
              label: tr('暫停'),
              symbol: 'pause.fill',
              icon: Icons.pause,
              enabled: !c.busy,
              items: [for (final (_, l) in pauses) l],
              onSelected: (i) => c.pause(pauses[i].$1),
            ),
          ),
        ],
      ),
      _State.paused || _State.routerPaused => Row(
        children: [
          Expanded(
            child: GlassAction(label: tr('立即恢復'), symbol: 'play.fill', icon: Icons.play_arrow, prominent: true, onPressed: c.busy ? null : c.resume),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GlassAction(label: tr('斷開'), onPressed: c.busy ? null : () => c.disconnect(user: true)),
          ),
        ],
      ),
      _ => GlassAction(
        label: switch (s) {
          _State.connecting => tr('連接中…'),
          _State.stopping => tr('斷開中…'),
          _State.error => tr('重試'),
          _ => tr('連接'),
        },
        symbol: 'power',
        prominent: true,
        onPressed: working ? null : c.toggle,
      ),
    };

    return AnimatedSize(duration: const Duration(milliseconds: 250), curve: Curves.easeOutCubic, child: actions);
  }
}

/// "已連接 · 12:34", ticking every second.
class _Uptime extends StatefulWidget {
  const _Uptime({required this.since});
  final DateTime? since;

  @override
  State<_Uptime> createState() => _UptimeState();
}

class _UptimeState extends State<_Uptime> {
  // Started in initState: a lazy (late) field would only start the timer
  // when dispose first reads it, so the clock never ticked.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = widget.since == null ? Duration.zero : DateTime.now().difference(widget.since!);
    String two(int n) => n.toString().padLeft(2, '0');
    final clock = d.inHours > 0 ? '${d.inHours}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}' : '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: tr('已連接')),
          TextSpan(
            text: '  $clock',
            style: TextStyle(color: Hue.text, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      style: t.bodyMedium?.copyWith(color: Hue.muted),
    );
  }
}

/// A tappable row of the connection card: what it is, the current
/// choice, and a chevron to change it.
class _PickRow extends StatelessWidget {
  const _PickRow({required this.icon, required this.label, required this.title, required this.sub, required this.onTap, this.leading});
  final IconData icon;

  /// Drawn in the tile in place of [icon], e.g. a flag.
  final Widget? leading;
  final String label, title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 6, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: Hue.raised,
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: leading ?? Icon(icon, color: Hue.accent, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: t.labelMedium?.copyWith(color: Hue.muted)),
                    Text(
                      title,
                      style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (sub.isNotEmpty) Text(sub, style: t.bodySmall, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Multi Hop: the country traffic goes on to from the host; opens the
/// exit list. Shown only when the admin allows Multi Hop.
class _CountryRow extends StatelessWidget {
  const _CountryRow({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final e = c.active?.hopExit;
    final off = c.settings.hopMode == HopMode.off;
    return _PickRow(
      leading: FlagIcon(e?.country, width: 30),
      icon: Icons.public,
      label: tr('國家'),
      title: e == null ? tr('不經其他國家') : hopExitLabel(e, e.country == null ? null : World.loaded?.countryName(Spot(country: e.country))),
      sub: e == null
          ? tr('經主機再連去其他國家，按此選擇')
          : e.error != null
          ? tr('出口未能連線')
          : off
          ? tr('這部裝置已關閉多跳')
          : '${e.providerLabel}${e.load == null ? '' : tr(' · 負載 {}%', [e.load])}',
      onTap: () => pickHopExit(context, c),
    );
  }
}

/// Bottom sheet listing every subscription (each is one hub / host).
Future<void> showHostPicker(BuildContext context, AppController c) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final t = Theme.of(context).textTheme;
      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.paddingOf(context).bottom + 18),
        children: [
          Text(tr('選擇主機'), style: t.titleLarge),
          const SizedBox(height: 14),
          Card(
            color: Hue.raised.withValues(alpha: .55),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, p) in c.profiles.indexed) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  _HostRow(
                    profile: p,
                    selected: p.id == c.activeId,
                    onTap: () {
                      Navigator.of(context).pop();
                      if (p.id != c.activeId) c.selectProfile(p);
                    },
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(c.connected ? tr('換主機後會自動重新連接。') : tr('在「訂閱」頁可以加入更多主機。'), style: t.bodySmall),
          ),
        ],
      );
    },
  ),
);

class _HostRow extends StatelessWidget {
  const _HostRow({required this.profile, required this.selected, required this.onTap});
  final Profile profile;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hosts = {for (final n in profile.nodes) n.host}.where((h) => h.isNotEmpty).toList();
    final host = hosts.isNotEmpty ? hosts.first : (Uri.tryParse(profile.subUrl)?.host ?? '');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? Hue.accent : Hue.muted),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile.name, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  Text(tr('{} · {} 條線路', [host, profile.nodes.length]), style: t.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet with the selection mode and every line.
Future<void> showLinePicker(BuildContext context, AppController c) {
  unawaited(c.linesShown());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .62,
      maxChildSize: .92,
      builder: (context, scroll) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final t = Theme.of(context).textTheme;
          return ListView(
            controller: scroll,
            padding: EdgeInsets.fromLTRB(18, 0, 18, MediaQuery.paddingOf(context).bottom + 18),
            children: [
              Text(tr('選擇線路'), style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              _ModeSelector(controller: c),
              const SizedBox(height: 16),
              NodeList(controller: c, onPicked: () => Navigator.of(context).pop()),
              if (!c.connected)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                  child: Text(tr('連接後可以手動選擇線路。'), style: t.bodySmall),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _ModeSelector extends StatelessWidget {
  const _ModeSelector({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    const modes = [SelectionMode.smart, SelectionMode.auto, SelectionMode.manual];
    return GlassSegments(
      labels: [tr('智能'), tr('最低延遲'), tr('手動')],
      index: modes.indexOf(c.settings.selection),
      onChanged: (i) {
        c.settings.selection = modes[i];
        c.saveSelectionSettings();
      },
    );
  }
}

/// Every line of the active subscription, with latency and warnings.
class NodeList extends StatelessWidget {
  const NodeList({super.key, required this.controller, this.onPicked});
  final AppController controller;
  final VoidCallback? onPicked;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final p = c.active;
    if (p == null) return const SizedBox.shrink();
    final d = c.diagnosis;
    final findings = d?.findings ?? const <Finding>[];
    final suspect = {for (final f in findings) ?f.node?.tag};
    final suspectProto = {
      for (final f in findings)
        if (f.kind == FindingKind.protocol) ?f.node?.proto,
    };
    final current = c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: Hue.raised.withValues(alpha: .55),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, n) in c.listed(p.nodes).indexed) ...[
                if (i > 0) const Divider(indent: 16, endIndent: 16),
                _NodeRow(
                  node: n,
                  delay: c.delays[n.tag],
                  measured: c.delays.containsKey(n.tag),
                  connected: c.connected,
                  // Off: the line picked for the next connection.
                  inUse: n.tag == current && (c.connected || c.settings.selection == SelectionMode.manual),
                  best: c.connected && c.settings.selection == SelectionMode.smart && d?.best == n.tag,
                  suspect: suspect.contains(n.tag) || suspectProto.contains(n.proto),
                  udpBlocked: d?.condition == NetCondition.udpRestricted && n.isUdp,
                  unfit: c.unfit(n),
                  onTap: () {
                    c.selectNode(n.tag);
                    onPicked?.call();
                  },
                ),
              ],
            ],
          ),
        ),
        if (c.connected && c.settings.selection == SelectionMode.manual)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(tr('手動模式：所選線路連不上時才暫時用其他線路。WireGuard 和 OpenVPN 選用了才會啟動和測試。'), style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

// ---------- VPN-HUB router on this network ----------

class _RouterCard extends StatelessWidget {
  const _RouterCard({required this.controller, this.margin = const EdgeInsets.only(top: 12)});
  final AppController controller;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final r = c.lanRouter!;
    final paired = c.currentRouter;
    final t = Theme.of(context).textTheme;
    Future<void> open() async {
      var p = paired;
      p ??= await showPairDialog(context, c, r);
      if (p == null || !context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => routerPage(c, p!)));
    }

    return Card(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: Hue.accent.withValues(alpha: .14), shape: BoxShape.circle),
                child: Icon(Icons.router, color: Hue.accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.setup ? tr('找到新路由器') : tr('VPN-HUB 路由器「{}」', [r.name]), style: t.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      r.setup
                          ? (r.model.isEmpty ? r.host : r.model)
                          : paired != null
                          ? tr('已配對')
                          : tr('配對後可在 App 控制路由器'),
                      style: t.bodySmall?.copyWith(color: Hue.muted),
                    ),
                  ],
                ),
              ),
              Text(
                r.setup
                    ? tr('開始設定')
                    : paired != null
                    ? tr('管理')
                    : tr('配對'),
                style: t.labelLarge?.copyWith(color: Hue.accent),
              ),
              Icon(Icons.chevron_right, color: Hue.muted),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- network card ----------

class _NetworkCard extends StatelessWidget {
  const _NetworkCard({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context).textTheme;
    final d = c.diagnosis;
    final (condText, condColor, condHelp) = switch (c.connected ? d?.condition ?? NetCondition.unknown : NetCondition.unknown) {
      NetCondition.normal => (tr('正常'), Hue.accent, null),
      NetCondition.udpRestricted => (tr('UDP 受限'), Hue.amber, tr('這個網絡限制 UDP，已改用 TCP 協議（VLESS、Shadowsocks、VMess）。')),
      NetCondition.serverUnreachable => (tr('伺服器無法連接'), Hue.coral, tr('本機可以上網，但所有線路都失敗：伺服器 IP 可能被封鎖。恢復連接後會自動通知管理員。')),
      NetCondition.offline => (tr('本機沒有網絡'), Hue.coral, tr('請檢查 Wi-Fi 或流動數據。')),
      NetCondition.unknown => (c.connected ? tr('偵測中…') : tr('未偵測'), Hue.muted, null),
    };
    final net =
        {
          'wifi': ('Wi-Fi', Icons.wifi),
          'cellular': (tr('流動數據'), Icons.signal_cellular_alt),
          'ethernet': (tr('有線網絡'), Icons.settings_ethernet),
        }[c.networkType] ??
        (tr('網絡'), Icons.language);
    String ago(DateTime? t) {
      if (t == null) return tr('尚未偵測。');
      final m = DateTime.now().difference(t).inMinutes;
      return m < 1 ? tr('剛剛偵測過。') : tr('{} 分鐘前偵測。', [m]);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(net.$2, size: 20, color: Hue.muted),
                const SizedBox(width: 8),
                Text(net.$1, style: t.titleMedium),
                const SizedBox(width: 12),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: condColor),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(condText, style: t.bodyMedium?.copyWith(color: condColor)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topLeft,
              child: condHelp == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(condHelp, style: t.bodySmall?.copyWith(height: 1.5)),
                    ),
            ),
            const SizedBox(height: 16),
            _ModeSelector(controller: c),
            const SizedBox(height: 10),
            Text(switch (c.settings.selection) {
              SelectionMode.smart => tr('由最難被識別的線路開始用，連不上才逐條試其他線路。{}', [c.connected ? ago(c.lastEvaluated) : '']),
              SelectionMode.auto => tr('連接時和轉換網絡時測試所有線路，使用延遲最低的一條。'),
              SelectionMode.manual => tr('使用你在線路列表點選的線路。'),
            }, style: t.bodySmall?.copyWith(height: 1.5)),
            if (c.connected) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: c.evaluating ? null : c.evaluate,
                icon: c.evaluating
                    ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Hue.accent))
                    : const Icon(Icons.radar, size: 20),
                label: Text(tr('重新偵測線路')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------- node row ----------

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.node,
    required this.delay,
    required this.measured,
    required this.connected,
    required this.inUse,
    required this.best,
    required this.suspect,
    required this.udpBlocked,
    required this.unfit,
    this.onTap,
  });
  final NodeInfo node;
  final int? delay;
  final bool measured, connected, inUse, best, suspect, udpBlocked, unfit;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final Widget latency;
    if (!connected) {
      latency = const SizedBox.shrink();
    } else if (!measured) {
      latency = Text('—', style: t.bodySmall);
    } else if (delay == null) {
      latency = Text(tr('逾時'), style: t.bodyMedium?.copyWith(color: Hue.coral));
    } else {
      latency = Text(
        '$delay ms',
        style: t.bodyMedium?.copyWith(color: delay! < 250 ? Hue.accent : Hue.amber, fontWeight: FontWeight.w500),
      );
    }
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        color: inUse ? Hue.accent.withValues(alpha: .08) : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 3,
              height: 34,
              margin: const EdgeInsets.only(right: 13),
              decoration: BoxDecoration(
                color: inUse ? Hue.accent : Colors.transparent,
                borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    NodeInfo.protoLabel(node.proto),
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: unfit ? Hue.coral.withValues(alpha: .7) : null),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${node.network.toUpperCase()} ${node.portLabel}',
                        style: unfit ? t.bodySmall?.copyWith(color: Hue.coral.withValues(alpha: .7)) : t.bodySmall,
                      ),
                      if (best) Tag(tr('最佳'), color: Hue.accent),
                      if (suspect) Tag(tr('疑似被封'), color: Hue.coral),
                      if (udpBlocked) Tag(tr('UDP 受限'), color: Hue.coral),
                      if (node.isTunnel && !suspect && !unfit) Tag(tr('易被識別')),
                    ],
                  ),
                  if (unfit)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(tr('你處於受限制網絡，此線路可能並不適用'), style: t.bodySmall?.copyWith(color: Hue.coral)),
                    ),
                ],
              ),
            ),
            latency,
          ],
        ),
      ),
    );
  }
}
