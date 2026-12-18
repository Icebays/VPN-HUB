import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// What the home screen's wrecking ball is doing.
enum Siege {
  /// Wall standing, ball resting behind it.
  idle,

  /// Ball swinging behind the wall (connecting).
  windUp,

  /// Ball smashes through the wall (connected).
  breach,

  /// Ball hits the wall, which cracks but holds (connection failed).
  repelled,

  /// Wall standing, scene dimmed (paused).
  paused,
}

/// A solid brick wall with a hollow wrecking ball behind it, played as a
/// fixed, timed animation. On [Siege.breach] the ball smashes through and
/// the bricks fly at you, growing as they come, out of the screen; on
/// [Siege.repelled] the wall shakes and cracks and the ball falls back;
/// back to [Siege.idle] the bricks fly back into place. Each hit is felt
/// through the phone's haptics.
class WreckingScene extends StatefulWidget {
  const WreckingScene({super.key, required this.siege, this.height = 200});
  final Siege siege;
  final double height;

  @override
  State<WreckingScene> createState() => WreckingSceneState();
}

class WreckingSceneState extends State<WreckingScene> with SingleTickerProviderStateMixin {
  final _show = _Show();
  final _portal = OverlayPortalController();
  final _sceneKey = GlobalKey();
  final _flyKey = GlobalKey();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _first = true;

  /// Bricks knocked out of the wall, whether the wall is cracked, and
  /// whether the animation has finished.
  @visibleForTesting
  ({int down, bool cracked, bool resting}) get debugState => (down: _show.down, cracked: _show.cracked, resting: _show.resting);

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab must not leave flying bricks on screen.
    if (!TickerMode.valuesOf(context).enabled && _portal.isShowing) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && _portal.isShowing) _portal.hide();
      });
    }
    if (_first) {
      _first = false;
      // Opening the app while connected (or after a failure): start at the end.
      _show.start(widget.siege, jump: widget.siege != Siege.windUp || _still);
      if (!_show.resting) _wake();
    }
  }

  @override
  void didUpdateWidget(WreckingScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.siege == widget.siege) return;
    if (_still) {
      _show.start(widget.siege, jump: true);
      _show.changed();
      switch (widget.siege) {
        case Siege.breach:
          HapticFeedback.successNotification();
        case Siege.repelled:
          HapticFeedback.errorNotification();
        default:
      }
      return;
    }
    _show.request(widget.siege);
    _wake();
  }

  void _wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration now) {
    // A long stall (app in the background) doesn't skip the animation.
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .1);
    _last = now;
    _show.advance(dt);
    _show.changed();
    final flying = _show.flying && Overlay.maybeOf(context) != null;
    if (flying != _portal.isShowing) flying ? _portal.show() : _portal.hide();
    if (_show.resting) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _show.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Hue.p;
    final overlay = Overlay.maybeOf(context) != null;
    final scene = AnimatedOpacity(
      opacity: widget.siege == Siege.paused ? .5 : 1,
      duration: const Duration(milliseconds: 300),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          key: _sceneKey,
          painter: _ScenePainter(_show, p, flyingHere: !overlay),
        ),
      ),
    );
    if (!overlay) return scene;
    // Flying bricks are drawn above everything else on the screen.
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => Positioned.fill(
        child: IgnorePointer(
          child: CustomPaint(key: _flyKey, painter: _FlyPainter(_show, p, _sceneKey, _flyKey)),
        ),
      ),
      child: scene,
    );
  }
}

// ---------- the animation (in a 300 × 200 design box) ----------

const _w = 300.0, _h = 200.0;
const _ground = 190.0;
const _cols = 5, _rows = 6;
const _bw = 30.0, _bh = 17.0;
const _wallL = (_w - _cols * _bw) / 2;
const _wallTop = _ground - _rows * _bh;
const _r = 24.0;

/// Where the ball rests (its top peeking over the wall), where it pulls
/// back to before a strike, and where it hits the wall.
const _rest = Offset(_w / 2, _wallTop + 12);
const _back = Offset(_w / 2, _wallTop - 6);
const _hit = Offset(_w / 2, _wallTop + 25);

enum _Clip { windUp, breach, repelled, rebuild }

double _length(_Clip c) => switch (c) {
  _Clip.windUp => 1.2, // one swing, repeated
  _Clip.breach => 1.7,
  _Clip.repelled => 1.3,
  _Clip.rebuild => 1.0,
};

/// The moment the ball meets the wall in a strike.
const _impact = .5;

/// When each clip buzzes the phone (seconds into the clip).
final _haptics = <_Clip, List<(double, Future<void> Function())>>{
  _Clip.breach: [
    (_impact, HapticFeedback.heavyImpact),
    (_impact + .07, HapticFeedback.heavyImpact),
    (_impact + .16, HapticFeedback.mediumImpact),
    (_impact + .27, HapticFeedback.lightImpact),
    (_impact + .6, HapticFeedback.successNotification),
  ],
  _Clip.repelled: [(_impact, HapticFeedback.heavyImpact), (_impact + .12, HapticFeedback.lightImpact), (_impact + .4, HapticFeedback.errorNotification)],
  _Clip.rebuild: [(.85, HapticFeedback.lightImpact)],
};

class _Brick {
  _Brick(this.home, this.width, this.row);
  final Offset home;
  final double width;
  final int row;

  bool hole = false;
  Offset dir = Offset.zero;
  double spread = 0, spin = 0, delay = 0;
}

typedef _Ball = ({Offset c, double s, bool front});

class _Show extends ChangeNotifier {
  _Show() {
    final rnd = math.Random(7);
    for (var row = 0; row < _rows; row++) {
      final y = _ground - _bh * (row + .5);
      final widths = row.isEven ? List.filled(_cols, _bw) : [_bw / 2, ...List.filled(_cols - 1, _bw), _bw / 2];
      var x = _wallL;
      for (final w in widths) {
        final b = _Brick(Offset(x + w / 2, y), w, row);
        x += w;
        final d = b.home - _hit;
        b.hole = row > 0 && ((d.dx / 58) * (d.dx / 58) + (d.dy / 74) * (d.dy / 74) < 1 || (d.dy < 0 && d.dx.abs() < 60));
        final a = rnd.nextDouble() * math.pi * 2;
        b.dir = d.distance < 6 ? Offset(math.cos(a), math.sin(a)) : d / d.distance;
        b.spread = 14 + 22 * rnd.nextDouble();
        b.spin = (rnd.nextDouble() * 2 - 1) * 5;
        b.delay = d.distance / 700 + .05 * rnd.nextDouble();
        bricks.add(b);
      }
    }
  }

  final bricks = <_Brick>[];

  _Clip? clip;
  double t = 0;

  /// The wall has a hole in it (the hole bricks are gone).
  bool broken = false;
  bool cracked = false;

  /// The ball's pose when the current clip started, to blend from.
  _Ball from = (c: _rest, s: 1.0, front: false);

  /// What to do once the current one-shot clip has finished.
  Siege? pending;

  /// No haptics (while skipping to the end of a clip).
  bool quiet = false;

  void changed() => notifyListeners();

  int get down => bricks.where((b) => b.hole && flight(b) > 0).length;
  bool get flying => bricks.any((b) => b.hole && flight(b) > 0 && flight(b) < 1);
  bool get resting => clip == null && pending == null;

  /// A new state from the app. Strikes and rebuilds play to the end first;
  /// a swing gives way at once.
  void request(Siege s) {
    pending = s;
    if (clip == null || clip == _Clip.windUp) _next();
  }

  /// Starts [s] now; with [jump], skips straight to where it ends.
  void start(Siege s, {bool jump = false}) {
    pending = s;
    _next();
    if (!jump) return;
    quiet = true;
    while (clip != null && clip != _Clip.windUp) {
      advance(_length(clip!));
    }
    quiet = false;
    if (clip == _Clip.windUp) t = 0;
  }

  void _next() {
    final s = pending;
    pending = null;
    if (s == null) {
      clip = null;
      return;
    }
    final start = ball;
    _Clip? play;
    switch (s) {
      case Siege.breach:
        cracked = false;
        play = broken ? null : _Clip.breach;
      case Siege.windUp:
        cracked = false;
        if (broken) {
          pending = s;
          play = _Clip.rebuild;
        } else {
          play = _Clip.windUp;
        }
      case Siege.repelled:
        if (broken) {
          pending = s;
          play = _Clip.rebuild;
        } else {
          cracked = false;
          play = _Clip.repelled;
        }
      case Siege.idle || Siege.paused:
        play = broken ? _Clip.rebuild : null;
    }
    from = start;
    clip = play;
    t = 0;
  }

  void advance(double dt) {
    var c = clip;
    if (c == null) return;
    final before = t;
    t += dt;
    if (c == _Clip.windUp) {
      // Buzz once per swing.
      final n = _length(c);
      if (!quiet && t >= .3 && (before < .3 || ((before - .3) / n).floor() != ((t - .3) / n).floor())) HapticFeedback.lightImpact();
      return;
    }
    for (final (at, buzz) in _haptics[c]!) {
      if (!quiet && before < at && t >= at) buzz();
    }
    if (c == _Clip.repelled && t >= _impact) cracked = true;
    if (t < _length(c)) return;
    if (c == _Clip.breach) broken = true;
    if (c == _Clip.rebuild) broken = false;
    clip = null;
    _next();
  }

  // ---- poses ----

  /// How far along its flight out of the wall a brick is: 0 at home,
  /// 1 gone past the viewer.
  double flight(_Brick b) {
    if (!b.hole) return 0;
    return switch (clip) {
      _Clip.breach => ((t - _impact - b.delay) / .8).clamp(0.0, 1.0),
      // Back the way they came, the top of the hole last.
      _Clip.rebuild => 1 - Curves.easeOut.transform(((t - .3 - b.delay * .6) / .55).clamp(0.0, 1.0)),
      _ => broken ? 1 : 0,
    };
  }

  /// Screen position, size and spin of a brick in flight: it comes
  /// straight at you, so it grows and spreads out from the hole.
  ({Offset c, double s, double angle, double alpha}) brick(_Brick b, double f) {
    // Constant speed towards you: the size grows ever faster, 1 → 20×.
    final e = f;
    final s = 1 / (1 - .95 * e);
    final rel = b.home - _hit + b.dir * b.spread * e * 3;
    return (c: _hit + rel * s + Offset(0, 30 * e * e), s: s, angle: b.spin * e, alpha: f < .85 ? 1.0 : (1 - (f - .85) / .15).clamp(0.0, 1.0));
  }

  _Ball get ball {
    final c = clip;
    if (c == null) return broken ? (c: _hit, s: 1.12, front: true) : (c: _rest, s: 1.0, front: false);
    switch (c) {
      case _Clip.windUp:
        final phi = 2 * math.pi * t / _length(c);
        final swing = (c: _rest + Offset(10 * math.sin(phi), -10 * math.pow(math.sin(phi), 2).toDouble()), s: 1 + .08 * math.sin(phi), front: false);
        return t < .3 ? _mix(from, swing, Curves.easeOut.transform(t / .3)) : swing;
      case _Clip.breach || _Clip.repelled:
        final end = c == _Clip.breach ? 1.3 : 1.06;
        if (t < .35) return _mix(from, (c: _back, s: .8, front: false), Curves.easeOutCubic.transform(t / .35));
        if (t < _impact) {
          final e = Curves.easeInCubic.transform((t - .35) / (_impact - .35));
          return (c: Offset.lerp(_back, _hit, e)!, s: .8 + (end - .8) * e, front: false);
        }
        final u = ((t - _impact) / (_length(c) - _impact)).clamp(0.0, 1.0);
        if (c == _Clip.breach) {
          // Through the wall and towards you, settling in the hole.
          return (c: _hit + Offset(0, -6 * math.sin(math.pi * math.min(1, u * 2))), s: 1.12 + .18 * math.pow(1 - u, 3), front: true);
        }
        // Bounced off: drops back behind the wall.
        final e = Curves.easeOutBack.transform(u);
        return (c: Offset.lerp(_hit, _rest, e)!, s: end + (1 - end) * u, front: false);
      case _Clip.rebuild:
        final e = Curves.easeInOutCubic.transform((t / .35).clamp(0.0, 1.0));
        return (c: Offset.lerp(from.c, _rest, e)!, s: from.s + (1 - from.s) * e, front: t < .35);
    }
  }

  static _Ball _mix(_Ball a, _Ball b, double e) => (c: Offset.lerp(a.c, b.c, e)!, s: a.s + (b.s - a.s) * e, front: b.front);

  /// Sideways shake of the wall after a failed hit.
  double get shake {
    if (clip != _Clip.repelled || t < _impact) return 0;
    final w = (1 - (t - _impact) / .45).clamp(0.0, 1.0);
    return math.sin(t * 70) * 3 * w;
  }

  /// The ring that spreads from the point of impact: 0..1, or null.
  double? get ring {
    if (clip != _Clip.breach && clip != _Clip.repelled) return null;
    final u = (t - _impact) / .5;
    return u < 0 || u > 1 ? null : u;
  }
}

// ---------- drawing: one colour, solid wall, hollow ball ----------

Color _inkOf(Palette p) => p.dark ? p.accent : p.fill;

/// Maps the design box into a widget of [size].
Matrix4 _fit(Size size) {
  final k = math.min(size.width / _w, size.height / _h);
  return Matrix4.identity()
    ..translateByDouble((size.width - _w * k) / 2, (size.height - _h * k) / 2, 0, 1)
    ..scaleByDouble(k, k, 1, 1);
}

void _paintBrick(Canvas canvas, Palette p, _Brick b, Offset at, double s, double angle, double alpha, {bool cover = false}) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(angle);
  canvas.scale(s);
  // A brick in the wall also covers its mortar, so the ball behind it
  // never shows through the gaps.
  if (cover) canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: b.width + .5, height: _bh + .5), Paint()..color = p.bg);
  final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: b.width - 3, height: _bh - 3), const Radius.circular(3.5));
  canvas.drawRRect(r, Paint()..color = _inkOf(p).withValues(alpha: alpha));
  canvas.restore();
}

void _paintFlying(Canvas canvas, Palette p, _Show y) {
  final flying = [
    for (final b in y.bricks)
      if (y.flight(b) case final f when b.hole && f > 0 && f < 1) (b, y.brick(b, f)),
  ]..sort((a, b) => a.$2.s.compareTo(b.$2.s));
  for (final (b, q) in flying) {
    if (q.alpha <= 0) continue;
    _paintBrick(canvas, p, b, q.c, q.s, q.angle, q.alpha);
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.y, this.p, {required this.flyingHere}) : super(repaint: y);
  final _Show y;
  final Palette p;

  /// Without an overlay, the flying bricks are drawn here too.
  final bool flyingHere;

  Paint _stroke(double w, Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.transform(_fit(size).storage);
    final ink = _inkOf(p);
    final ball = y.ball;

    if (!ball.front) _ball(canvas, ball);

    canvas.drawLine(const Offset(_wallL - 34, _ground + 1.5), const Offset(_wallL + _cols * _bw + 34, _ground + 1.5), _stroke(2, ink.withValues(alpha: .35)));

    final shake = Offset(y.shake, 0);
    for (final b in y.bricks) {
      if (y.flight(b) > 0) continue;
      _paintBrick(canvas, p, b, b.home + shake, 1, 0, 1, cover: true);
    }

    // Cracks: cuts through the solid bricks around the point of impact.
    if (y.cracked && !y.broken) {
      final c = _hit + shake;
      final cut = _stroke(2.2, p.bg);
      for (final (a, len) in [(-2.6, 24.0), (-.5, 20.0), (.4, 26.0), (1.5, 22.0), (2.6, 20.0)]) {
        final path = Path()..moveTo(c.dx, c.dy);
        var q = c;
        for (var i = 1; i <= 3; i++) {
          final jag = i.isEven ? .35 : -.35;
          q += Offset(math.cos(a + jag), math.sin(a + jag)) * len / 3;
          path.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(path, cut);
      }
    }

    if (ball.front) _ball(canvas, ball);

    if (y.ring case final u?) {
      final e = Curves.easeOutCubic.transform(u);
      canvas.drawCircle(_hit, 14 + 50 * e, _stroke(1 + 2.5 * (1 - u), ink.withValues(alpha: 1 - u)));
    }

    if (flyingHere) _paintFlying(canvas, p, y);
    canvas.restore();
  }

  // Hollow, but filled with the page colour so it hides what is behind.
  void _ball(Canvas canvas, _Ball b) {
    final r = _r * b.s;
    canvas.drawCircle(b.c, r, Paint()..color = p.bg);
    canvas.drawCircle(b.c, r - 1.4, _stroke(2.8, _inkOf(p)));
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.p != p || old.y != y || old.flyingHere != flyingHere;
}

/// Draws the flying bricks in the screen's overlay, lined up with the scene.
class _FlyPainter extends CustomPainter {
  _FlyPainter(this.y, this.p, this.scene, this.self) : super(repaint: y);
  final _Show y;
  final Palette p;
  final GlobalKey scene, self;

  @override
  void paint(Canvas canvas, Size size) {
    final from = scene.currentContext?.findRenderObject() as RenderBox?;
    final to = self.currentContext?.findRenderObject() as RenderBox?;
    if (from == null || to == null || !from.attached || !from.hasSize) return;
    final at = from.localToGlobal(Offset.zero) - to.localToGlobal(Offset.zero);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.transform(_fit(from.size).storage);
    _paintFlying(canvas, p, y);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlyPainter old) => old.p != p || old.y != y;
}
