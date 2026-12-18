import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The middle of the home screen: a guilloche rosette, the engraved
/// pattern of banknotes and passports that says "protected" without words,
/// with a shield in the middle in the colour of the connection state.
/// It does not move; only its colours change with the state.
class Guilloche extends StatelessWidget {
  const Guilloche({super.key, required this.tone, required this.on, this.icon = Icons.shield_outlined});

  /// The state colour (green when protected, red when not …).
  final Color tone;

  /// Protected: the rosette is drawn a little stronger.
  final bool on;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: tone),
      duration: const Duration(milliseconds: 450),
      builder: (context, c, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: on ? 1 : 0),
        duration: const Duration(milliseconds: 450),
        builder: (context, strength, _) => LayoutBuilder(
          builder: (context, box) {
            final d = math.min(box.maxWidth, box.maxHeight);
            return Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _GuillochePainter(ink: Hue.accent, tone: c ?? tone, strength: strength, dark: Hue.p.dark),
                    ),
                  ),
                ),
                // The emblem in the eye of the rosette.
                Container(
                  width: d * .25,
                  height: d * .25,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Hue.bg,
                    border: Border.all(color: (c ?? tone).withValues(alpha: .55), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: (c ?? tone).withValues(alpha: .18 + .12 * strength),
                        blurRadius: d * .08,
                      ),
                    ],
                  ),
                  child: Icon(icon, size: d * .11, color: c ?? tone),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GuillochePainter extends CustomPainter {
  _GuillochePainter({required this.ink, required this.tone, required this.strength, required this.dark});
  final Color ink, tone;
  final double strength;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 * .96;
    if (r <= 0) return;

    // Background: fine engraved waves, faded towards the edges.
    final waves = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..shader = RadialGradient(
        colors: [
          ink.withValues(alpha: dark ? .16 : .13),
          ink.withValues(alpha: 0),
        ],
        stops: const [.35, 1],
      ).createShader(Rect.fromCircle(center: c, radius: math.max(size.width, size.height) * .62));
    final step = 9.0;
    for (var y = -step; y < size.height + step; y += step) {
      final path = Path();
      for (var x = 0.0; x <= size.width; x += 4) {
        final dy = math.sin(x / 26 + y / 40) * 3.2;
        x == 0 ? path.moveTo(x, y + dy) : path.lineTo(x, y + dy);
      }
      canvas.drawPath(path, waves);
    }

    // Clear the round centre of the waves so the rosette reads cleanly.
    canvas.drawCircle(c, r * .99, Paint()..color = Hue.bg.withValues(alpha: .82));

    // Three woven bands, outer to inner: each is [strands] sine rings of the
    // same radius, shifted against each other, so they cross like lace.
    final bands = <({double radius, double amp, int petals, int strands, double width, double alpha})>[
      (radius: .86, amp: .085, petals: 18, strands: 7, width: .8, alpha: .55),
      (radius: .62, amp: .095, petals: 12, strands: 6, width: .9, alpha: .7),
      (radius: .38, amp: .075, petals: 8, strands: 5, width: 1, alpha: .85),
    ];
    for (final (i, b) in bands.indexed) {
      // The inner band takes the state colour; the rest stays navy.
      final colour = i == bands.length - 1 ? Color.lerp(ink, tone, .55 + .25 * strength)! : ink;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = b.width
        ..isAntiAlias = true
        ..color = colour.withValues(alpha: b.alpha * (dark ? .62 : .5) * (.8 + .2 * strength));
      for (var s = 0; s < b.strands; s++) {
        final phase = s * 2 * math.pi / b.strands;
        final path = Path();
        const n = 720;
        for (var k = 0; k <= n; k++) {
          final t = k / n * 2 * math.pi;
          // A second, slower harmonic keeps the lace from looking mechanical.
          final rr = r * (b.radius + b.amp * math.sin(b.petals * t + phase) + b.amp * .35 * math.sin(3 * t - phase));
          final p = c + Offset(math.cos(t) * rr, math.sin(t) * rr);
          k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, paint);
      }
    }

    // Hairline rings between the bands, like the frame of an engraving.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = ink.withValues(alpha: dark ? .28 : .22);
    for (final f in [.985, .74, .5]) {
      canvas.drawCircle(c, r * f, ring);
    }
    // Dotted ring with tick marks on the outside.
    final tick = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..color = ink.withValues(alpha: dark ? .35 : .28);
    for (var k = 0; k < 120; k++) {
      final a = k / 120 * 2 * math.pi;
      final long = k % 10 == 0;
      final p1 = c + Offset(math.cos(a), math.sin(a)) * r * (long ? .955 : .968);
      final p2 = c + Offset(math.cos(a), math.sin(a)) * r * .98;
      canvas.drawLine(p1, p2, tick);
    }
  }

  @override
  bool shouldRepaint(_GuillochePainter old) => old.ink != ink || old.tone != tone || old.strength != strength || old.dark != dark;
}
