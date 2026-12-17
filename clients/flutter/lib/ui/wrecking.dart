import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// What the home screen's wrecking ball is doing.
enum Siege {
  /// Wall standing, ball hanging still behind it.
  idle,

  /// Ball swinging higher and higher behind the wall (connecting).
  windUp,

  /// Ball smashes out through the wall (connected).
  breach,

  /// Ball hits the wall, which cracks but holds (connection failed).
  repelled,

  /// Wall standing, scene dimmed (paused).
  paused,
}

/// A brick wall seen from the front, with a wrecking ball swinging
/// behind it. On [Siege.breach] the ball bursts out through the wall
/// and the bricks fly towards you; on [Siege.repelled] the wall bulges,
/// cracks and the ball falls back; back to [Siege.idle] the bricks fly
/// back into place. Drawn flat, like a cartoon.
class WreckingScene extends StatefulWidget {
  const WreckingScene({super.key, required this.siege, this.height = 220});
  final Siege siege;
  final double height;

  @override
  State<WreckingScene> createState() => WreckingSceneState();
}

class WreckingSceneState extends State<WreckingScene> with SingleTickerProviderStateMixin {
  final _yard = _Yard();

  /// Bricks knocked out of the wall, whether the wall is cracked, and
  /// whether everything has come to rest.
  @visibleForTesting
  ({int down, bool cracked, bool resting}) get debugState =>
      (down: _yard.bricks.where((b) => b.away).length, cracked: _yard.crack > 0 && !_yard.broken, resting: _yard.resting);

  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _first = true;

  bool get _still => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_first) {
      _first = false;
      // Opening the app while connected: start with the wall down.
      _yard.command(widget.siege);
      if (widget.siege == Siege.breach || widget.siege == Siege.repelled || _still) {
        _yard.settle();
      } else {
        _wake();
      }
    }
  }

  @override
  void didUpdateWidget(WreckingScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.siege == widget.siege) return;
    _yard.command(widget.siege);
    if (_still) {
      _yard.settle();
      _yard.changed();
    } else {
      _wake();
    }
  }

  void _wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 1 / 30);
    _last = now;
    _yard.advance(dt);
    _yard.changed();
    if (_yard.resting) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _yard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: widget.siege == Siege.paused ? .5 : 1,
      duration: const Duration(milliseconds: 300),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ClipRect(child: CustomPaint(painter: _ScenePainter(_yard, Hue.p))),
      ),
    );
  }
}

// ---------- simulation (front view, in a 340 × 220 design box) ----------

const _w = 340.0, _h = 180.0;
const _ground = 168.0;
const _cols = 8, _rows = 4;
const _bw = 30.0, _bh = 17.0;
const _wallL = (_w - _cols * _bw) / 2;
const _wallTop = _ground - _rows * _bh;
const _pivot = Offset(158, 22);
const _chain = 100.0;
const _r = 24.0;

/// Depth of the wall's back face from the ball's resting point.
const _wallZ = 30.0;

/// The swing runs diagonally: towards you and to the right.
const _side = .9;
const _g = 16.0; // gravity / chain length
const _windUp = .27;

double get _hitAngle => math.asin(_wallZ / _chain);

/// Screen scale of something [z] towards the viewer.
double _scale(double z) => 1 + z / 150;

class _Brick {
  _Brick(this.home, this.width, this.row, this.tone) : pos = home;
  final Offset home;
  final double width, tone;
  final int row;
  Offset pos;
  double z = 0, angle = 0, spin = 0, delay = 0, vz = 0, floor = _ground;
  Offset v = Offset.zero;
  bool loose = false, landed = false;

  // Flying home.
  Offset from = Offset.zero;
  double fromAngle = 0, fromZ = 0;

  bool get away => (pos - home).distanceSquared > .25 || angle.abs() > .01 || z > .5;
}

class _Dust {
  _Dust(this.p, this.v, this.size);
  Offset p, v;
  final double size;
  double age = 0;
}

class _Yard extends ChangeNotifier {
  _Yard() {
    final rnd = math.Random(7);
    for (var row = 0; row < _rows; row++) {
      final y = _ground - _bh * (row + .5);
      final widths = row.isEven ? List.filled(_cols, _bw) : [_bw / 2, ...List.filled(_cols - 1, _bw), _bw / 2];
      var x = _wallL;
      for (final w in widths) {
        bricks.add(_Brick(Offset(x + w / 2, y), w, row, rnd.nextDouble() * 2 - 1));
        x += w;
      }
    }
  }

  final bricks = <_Brick>[];
  final dust = <_Dust>[];
  final _rnd = math.Random(11);

  double theta = 0, omega = 0;
  Siege mode = Siege.idle;
  bool broken = false, striking = false, rebuilding = false;
  double shake = 0, crack = 0, glow = 0, clock = 0, rebuildClock = 0;
  Offset impact = Offset.zero;

  // Comic "pow" star where the ball hits: 1 at impact, fading to 0.
  double burst = 0;

  void changed() => notifyListeners();

  // Ball position on screen and depth (towards the viewer).
  double get ballZ => _chain * math.sin(theta);
  Offset get ball => _pivot + Offset(_side * _chain * math.sin(theta), _chain * math.cos(theta));
  bool get ballInFront => ballZ > _wallZ;

  Offset get _hitPoint => _pivot + Offset(_side * _wallZ, _chain * math.cos(_hitAngle));

  void command(Siege s) {
    final was = mode;
    mode = s;
    switch (s) {
      case Siege.breach:
        if (!broken) striking = true;
      case Siege.repelled:
        if (broken) _rebuild();
        striking = true;
      case Siege.windUp:
        if (broken) _rebuild();
        striking = false;
        crack = 0;
        if (omega.abs() < .05 && theta.abs() < .05) omega = -1.2;
      case Siege.idle || Siege.paused:
        striking = false;
        if (was != Siege.repelled) crack = 0;
        if (broken) _rebuild();
    }
  }

  void _rebuild() {
    broken = false;
    rebuilding = true;
    rebuildClock = 0;
    for (final b in bricks) {
      b.from = b.pos;
      b.fromAngle = b.angle;
      b.fromZ = b.z;
      b.loose = false;
      b.landed = false;
    }
  }

  void _snapHome() {
    rebuilding = false;
    for (final b in bricks) {
      b.pos = b.home;
      b.angle = 0;
      b.z = 0;
    }
  }

  void _smash(Offset at) {
    broken = true;
    rebuilding = false;
    impact = at;
    for (final b in bricks) {
      final d = b.home - at;
      final inHole = b.row > 0 && ((d.dx / 66) * (d.dx / 66) + (d.dy / 40) * (d.dy / 40) < 1 || (d.dy < 0 && d.dx.abs() < 72));
      if (!inHole) continue;
      final f = 1 - (d.distance / 90).clamp(0.0, 1.0);
      final dir = d.distance < 1 ? const Offset(0, -1) : d / d.distance;
      b.loose = true;
      b.landed = false;
      b.delay = d.distance / 1500;
      b.v = dir * (50 + 120 * f) * (.7 + .6 * _rnd.nextDouble()) - Offset(0, 60 + 160 * f * _rnd.nextDouble());
      b.vz = 50 + 90 * f + 40 * _rnd.nextDouble();
      b.spin = (_rnd.nextDouble() * 2 - 1) * (3 + 7 * f);
      // Where it comes to rest on the ground in front of the wall.
      b.floor = _ground + 1 + 8 * _rnd.nextDouble();
    }
    _puff(at, 12);
    burst = 1;
  }

  void _puff(Offset at, int n) {
    for (var i = 0; i < n; i++) {
      final a = _rnd.nextDouble() * math.pi * 2;
      final s = 30 + 70 * _rnd.nextDouble();
      dust.add(_Dust(at, Offset(math.cos(a) * s, math.sin(a) * s * .7), 4 + 6 * _rnd.nextDouble()));
    }
  }

  void advance(double dt) {
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 120);
      _step(h);
      left -= h;
    }
  }

  void _step(double dt) {
    clock += dt;
    // ---- the ball ----
    var torque = 0.0, damping = 1.4;
    if (striking) {
      torque = 30;
      damping = 0;
    } else if (mode == Siege.windUp) {
      damping = 0;
      final energy = .5 * omega * omega + _g * (1 - math.cos(theta));
      final target = _g * (1 - math.cos(_windUp));
      torque = (4 * (target - energy) / target).clamp(-3.0, 3.0) * (omega >= 0 ? 1 : -1) * 2;
    } else if (broken) {
      damping = 1.5;
    }
    omega += (-_g * math.sin(theta) - damping * omega + torque) * dt;
    theta += omega * dt;
    final wallUp = !broken || rebuilding;
    if (wallUp && theta > _hitAngle) {
      final at = _hitPoint;
      if (striking && mode == Siege.breach) {
        striking = false;
        if (rebuilding) _snapHome();
        _smash(at);
        omega *= .5;
      } else {
        theta = _hitAngle;
        if (striking) {
          striking = false;
          crack = 1;
          impact = at;
          burst = 1;
          _puff(at, 6);
        }
        shake = math.max(shake, (omega * _chain / 260).clamp(0.0, 1.0));
        omega = -omega * .5;
      }
    }
    // ---- the wall ----
    shake = math.max(0, shake - dt * 2.2);
    burst = math.max(0, burst - dt * 2.6);
    glow += ((broken ? 1 : 0) - glow) * math.min(1, dt * 3);
    if (rebuilding) {
      rebuildClock += dt;
      var done = true;
      for (final b in bricks) {
        // Bottom courses first, the top of the hole last.
        final p = ((rebuildClock - b.row * .05) / .5).clamp(0.0, 1.0);
        final e = Curves.easeInOutCubic.transform(p);
        final moved = (b.from - b.home).distance > 2 || b.fromZ > 1;
        b.pos = Offset.lerp(b.from, b.home, e)! - Offset(0, moved ? 40 * math.sin(math.pi * p) : 0);
        b.angle = b.fromAngle * (1 - e);
        b.z = b.fromZ * (1 - e);
        if (p < 1) done = false;
      }
      if (done) _snapHome();
    } else {
      for (final b in bricks) {
        if (!b.loose || b.landed) continue;
        if (b.delay > 0) {
          b.delay -= dt;
          continue;
        }
        b.v += Offset(0, 900 * dt);
        b.pos += b.v * dt;
        b.z = math.min(48, b.z + b.vz * dt);
        b.angle += b.spin * dt;
        if (b.pos.dy > b.floor && b.v.dy > 0) {
          b.pos = Offset(b.pos.dx, b.floor);
          if (b.v.dy > 160) {
            b.v = Offset(b.v.dx * .5, -b.v.dy * .3);
            b.vz *= .4;
            b.spin *= .5;
          } else {
            b.landed = true;
            b.v = Offset.zero;
            b.vz = 0;
            b.spin = 0;
            b.angle = (b.angle / math.pi).roundToDouble() * math.pi + b.tone * .12;
          }
        }
      }
    }
    for (final d in dust) {
      d.age += dt;
      d.p += d.v * dt;
      d.v *= 1 - 2.5 * dt;
    }
    dust.removeWhere((d) => d.age > .7);
  }

  bool get resting {
    if (striking || rebuilding || mode == Siege.windUp || dust.isNotEmpty || shake > 0 || burst > 0) return false;
    if ((glow - (broken ? 1 : 0)).abs() > .01) return false;
    if (omega.abs() > .01 || theta.abs() > .004) return false;
    return bricks.every((b) => !b.loose || b.landed);
  }

  /// Jump to where the current command ends up.
  void settle() {
    for (var i = 0; i < 1200 && !resting; i++) {
      _step(1 / 120);
      if (mode == Siege.windUp && i > 240) break;
    }
    if (!broken) _snapHome();
    dust.clear();
    shake = 0;
    burst = 0;
    if (mode != Siege.windUp) {
      theta = 0;
      omega = 0;
    }
    glow = broken ? 1 : 0;
  }
}

// ---------- drawing: flat, solid colours, no outlines ----------

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.y, this.p) : super(repaint: y);
  final _Yard y;
  final Palette p;

  Paint _fill(Color c) => Paint()..color = c;

  Paint _stroke(double w, Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final k = math.min(size.width / _w, size.height / _h);
    canvas.save();
    canvas.translate((size.width - _w * k) / 2, (size.height - _h * k) / 2);
    canvas.scale(k);

    // Open sky through the hole.
    if (y.glow > .01) {
      canvas.drawCircle(y.impact, 64, _fill(p.ok.withValues(alpha: .16 * y.glow)));
      canvas.drawCircle(y.impact, 40, _fill(p.ok.withValues(alpha: .22 * y.glow)));
    }

    // Crane: one rounded bar from behind the wall to the hook.
    final arm = p.muted.withValues(alpha: p.dark ? .45 : .4);
    canvas.drawLine(const Offset(_w + 6, _wallTop + 20), _pivot, _stroke(7, arm));
    canvas.drawCircle(_pivot, 5, _fill(arm));

    if (!y.ballInFront) _ball(canvas);

    // Ground.
    canvas.drawLine(const Offset(_wallL - 30, _ground + 1.5), const Offset(_wallL + _cols * _bw + 30, _ground + 1.5), _stroke(3, p.line));

    // Wall, bulging a little where a failed hit landed.
    final shake = y.shake > 0 ? math.sin(y.clock * 70) * 2.5 * y.shake : 0.0;
    for (final b in y.bricks) {
      if (b.loose || b.z > .5) continue;
      var at = b.pos + Offset(shake, 0);
      var s = 1.0;
      if (y.shake > 0 && y.crack > 0) {
        final d = b.home - y.impact;
        final f = (1 - d.distance / 46).clamp(0.0, 1.0) * y.shake;
        if (f > 0) {
          at += (d.distance < 1 ? Offset.zero : d / d.distance) * 3 * f;
          s += .08 * f;
        }
      }
      _brick(canvas, b, at, s);
    }

    // Cracks: thin gaps cut into the bricks.
    if (y.crack > 0 && !y.broken) {
      final c = y.impact + Offset(shake, 0);
      final cut = _stroke(2.2, p.bg)..strokeJoin = StrokeJoin.round;
      for (final (a, len) in [(-2.6, 24.0), (-1.3, 18.0), (.15, 26.0), (1.5, 16.0), (2.6, 22.0)]) {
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

    if (y.ballInFront) _ball(canvas);

    // Flying and fallen bricks, the nearest last.
    final loose = y.bricks.where((b) => b.loose || b.z > .5).toList()..sort((a, b) => a.z.compareTo(b.z));
    for (final b in loose) {
      _brick(canvas, b, b.pos, _scale(b.z));
    }

    // Dust.
    for (final d in y.dust) {
      final a = (1 - d.age / .7).clamp(0.0, 1.0);
      canvas.drawCircle(d.p, d.size * (.6 + d.age), _fill(p.muted.withValues(alpha: .3 * a)));
    }

    // Impact: a ring that spreads and fades.
    if (y.burst > 0) {
      final t = Curves.easeOutCubic.transform(1 - y.burst);
      canvas.drawCircle(y.impact, 10 + 40 * t, _stroke(4 * y.burst + 1, (y.broken ? p.ok : p.coral).withValues(alpha: y.burst)));
    }
    canvas.restore();
  }

  void _ball(Canvas canvas) {
    final b = y.ball;
    final s = _scale(y.ballZ);
    final r = _r * s;
    canvas.drawLine(_pivot, b, _stroke(2.4, p.muted.withValues(alpha: .7)));
    canvas.drawCircle(b, r, _fill(p.dark ? const Color(0xFF3A5BB8) : p.fill));
  }

  void _brick(Canvas canvas, _Brick b, Offset at, double s) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(b.angle);
    canvas.scale(s);
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: b.width - 3, height: _bh - 3), const Radius.circular(4));
    canvas.drawRRect(r, _fill(p.brick));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.p != p || old.y != y;
}
