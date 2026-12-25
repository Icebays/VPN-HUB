import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'brand_data.dart';
import 'theme.dart';

/// The logo, drawn from brand_data.dart: striped letters and one blue dash
/// that runs into the H. Colours follow light and dark mode.
Color get brandInk => Hue.p.dark ? Colors.white : const Color(0xFF0F2466);
Color get brandDash => Hue.p.dark ? const Color(0xFF5E8DFF) : const Color(0xFF2F62F0);

/// Reads the rows of brand_data.dart; one path for each row.
List<Path> _rows(String data) => [
  for (final row in data.split('/'))
    row.split(';').fold(Path(), (path, piece) {
      final n = [for (final v in piece.split(' ')) double.parse(v)];
      return path..addPolygon([for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])], true);
    }),
];

final _word = _rows(wordRows), _wordDash = _rows(wordDash).single;
final _small = _rows(wordSmallRows), _smallDash = _rows(wordSmallDash).single;
final _rest = _rows(wordRestRows), _mark = _rows(markRows);

/// The name as the logo writes it.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'VPN-HUB',
    image: true,
    child: CustomPaint(
      size: Size(height * wordSize.$1 / wordSize.$2, height),
      painter: _WordPainter(ink: brandInk, dash: brandDash),
    ),
  );
}

class _WordPainter extends CustomPainter {
  _WordPainter({required this.ink, required this.dash});
  final Color ink, dash;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / wordSize.$2);
    // Five stripes where seven would blur.
    final small = size.height < 32;
    final p = Paint()..color = ink;
    for (final r in small ? _small : _word) {
      canvas.drawPath(r, p);
    }
    canvas.drawPath(small ? _smallDash : _wordDash, Paint()..color = dash);
  }

  @override
  bool shouldRepaint(_WordPainter old) => old.ink != ink || old.dash != dash;
}

/// The opening animation, the same as on iPhone (LaunchAnimation.swift).
///
/// The V stands alone. The dash leaves it and writes the name, the V moving
/// up to its place in it. Then the dash shoots out of the screen and the
/// screen goes with it: it comes apart in stripes, the middle one first,
/// and the app is behind.
class OpeningPainter extends CustomPainter {
  OpeningPainter({required this.seconds, required this.ground, required this.ink, required this.dash, required super.repaint});
  final double Function() seconds;
  final Color ground, ink, dash;

  /// The whole animation, in seconds, and when the screen starts to break.
  static const length = 1.8, breaks = 1.2;

  static double _at(double t, double from, double to, Curve c) => c.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final t = seconds();
    if (t < breaks) {
      canvas.drawRect(Offset.zero & size, Paint()..color = ground);
      _name(canvas, size, t);
      return;
    }
    // An odd number of bands, the dash in the middle one.
    const n = 11;
    final h = size.height / n, lean = h * .23;
    for (var i = 0; i < n; i++) {
      final away = (i - n ~/ 2).abs();
      final go = _at(t, breaks + away * .028, breaks + away * .028 + .44, Curves.easeInCubic);
      if (go >= 1) continue;
      final top = (i * h).roundToDouble(), bottom = ((i + 1) * h).roundToDouble();
      Path slab(double x0, double x1, double thin) =>
          Path()..addPolygon([Offset(x0 + lean, top + thin), Offset(x1 + lean, top + thin), Offset(x1, bottom - thin), Offset(x0, bottom - thin)], true);
      canvas.save();
      canvas.translate(go * (size.width + 140), 0);
      if (go > 0) canvas.drawPath(slab(-lean - 58, -lean - 12, h * .13), Paint()..color = dash);
      canvas.clipPath(slab(-lean, size.width + 200, h * .13 * math.min(1, go * 6)));
      canvas.drawRect(Rect.fromLTRB(-lean, top, size.width + 200, bottom), Paint()..color = ground);
      _name(canvas, size, t);
      canvas.restore();
    }
  }

  void _name(Canvas canvas, Size size, double t) {
    final (w, hw) = wordSize;
    final move = _at(t, .12, .62, Curves.easeInOutCubic);
    // From the V in the middle, 88 points high (the launch screen of
    // iPhone), to the whole name.
    final k0 = 88 / hw, k1 = math.min(size.width * .72, 440.0) / w;
    final k = k0 + (k1 - k0) * move;
    // The V is 80 wide where it is 100 high.
    final x0 = (size.width - 80 * k0) / 2, x = x0 + ((size.width - w * k1) / 2 - x0) * move;
    canvas.save();
    canvas.translate(x, (size.height - hw * k) / 2);
    canvas.scale(k);
    final p = Paint()..color = ink;
    for (final r in _mark) {
      canvas.drawPath(r, p);
    }
    final (dashX, dashY, dashH) = markDash;
    final mid = _rest.length ~/ 2;
    for (final (i, r) in _rest.indexed) {
      final front = dashX + (w - dashX + 30) * _at(t, .26 + (i - mid).abs() * .035, .74 + (i - mid).abs() * .035, Curves.easeOutCubic);
      if (front <= dashX) continue;
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(-20, -10, front, hw + 10));
      canvas.drawPath(r, p);
      canvas.restore();
    }
    final b = _wordDash.getBounds();
    final right = (size.width - x) / k + 40;
    final end = dashX + (b.right - dashX) * _at(t, .16, .52, Curves.easeOutCubic) + (right - b.right) * _at(t, breaks - .16, breaks + .02, Curves.easeInCubic);
    final start = dashX + (b.left - dashX) * _at(t, .4, .8, Curves.easeInOutCubic);
    if (end > start + 4) {
      final lean = dashH * .23;
      canvas.drawPath(
        Path()..addPolygon([Offset(start + lean, dashY), Offset(end, dashY), Offset(end - lean, dashY + dashH), Offset(start, dashY + dashH)], true),
        Paint()..color = dash,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(OpeningPainter old) => true;
}
