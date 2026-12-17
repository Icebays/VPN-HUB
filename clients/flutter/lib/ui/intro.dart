import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Opening animation, the same as the admin panel's sign-in page: a
/// beam of light sweeps up from the logo, then the screen fades away
/// to show the app.
class Intro extends StatefulWidget {
  const Intro({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  static const _sweep = Duration(milliseconds: 1500);
  static const _total = Duration(milliseconds: 2000);
  late final AnimationController _t = AnimationController(vsync: this, duration: _total);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_t.isAnimating || _t.isCompleted) return;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) _t.value = _sweep.inMilliseconds / _total.inMilliseconds;
    _t.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final split = _sweep.inMilliseconds / _total.inMilliseconds;
    return AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final v = _t.value;
        final sweep = Curves.easeOutCubic.transform((v / split).clamp(0, 1));
        final out = Curves.easeInCubic.transform(((v - split) / (1 - split)).clamp(0, 1));
        final mark = Curves.easeOutBack.transform((v / .45).clamp(0, 1));
        return IgnorePointer(
          ignoring: out > .6,
          child: Opacity(
            opacity: 1 - out,
            child: ColoredBox(
              color: Hue.bg,
              child: CustomPaint(
                painter: BeamPainter(progress: sweep, color: Hue.p.dark ? const Color(0xFF6F8FE8) : Hue.fill),
                child: Center(
                  child: Transform.scale(
                    scale: .7 + .3 * mark + .25 * out,
                    child: Opacity(
                      opacity: (v / .25).clamp(0, 1),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const BrandMark(size: 76, tile: true),
                          const SizedBox(height: 16),
                          Text(
                            'VPN-HUB',
                            style: TextStyle(
                              fontFamily: 'Barlow',
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.5,
                              color: Hue.text,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The beam: a wedge of light from the centre, turning from −110° to
/// −18° as [progress] goes from 0 to 1 (the panel's `sweep` keyframes).
class BeamPainter extends CustomPainter {
  BeamPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final len = size.longestSide;
    final angle = (-110 + 92 * progress) * math.pi / 180;
    final fade = progress < .25 ? progress / .25 : 1 - .25 * (progress - .25) / .75;
    final spread = len * .19;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final wedge = Path()
      ..moveTo(0, 0)
      ..lineTo(len, -spread)
      ..lineTo(len, spread)
      ..close();
    canvas.drawPath(wedge, Paint()..shader = ui.Gradient.radial(Offset.zero, len, [color.withValues(alpha: .5 * fade), color.withValues(alpha: 0)]));
    canvas.restore();
    canvas.drawCircle(c, 9, Paint()..color = color.withValues(alpha: fade));
  }

  @override
  bool shouldRepaint(BeamPainter old) => old.progress != progress || old.color != color;
}
