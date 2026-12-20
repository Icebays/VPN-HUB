import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Simplified country flags drawn for small sizes (Flagpack, MIT; see
/// assets/map/flags-LICENSE.txt), in one image: cells of 32×24 at 3×.
class FlagAtlas {
  FlagAtlas._(this.image, this.cell, this.cols, this.index);

  final ui.Image image;
  final Size cell;
  final int cols;
  final Map<String, int> index;

  static Future<FlagAtlas>? _loading;
  static FlagAtlas? loaded;

  static Future<FlagAtlas> load() => _loading ??= _load();

  static Future<FlagAtlas> _load() async {
    final text = await rootBundle.loadString('assets/map/flags.txt');
    final lines = text.split('\n');
    final head = lines[0].trim().split(' ').map(int.parse).toList();
    final codes = lines[1].trim().split(',');
    final data = await rootBundle.load('assets/map/flags.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final frame = await codec.getNextFrame();
    return loaded = FlagAtlas._(frame.image, Size(head[0].toDouble(), head[1].toDouble()), head[2], {for (final (i, c) in codes.indexed) c: i});
  }

  /// Where [code]'s flag is in the image; null if there is none.
  Rect? cellOf(String? code) {
    if (code == null) return null;
    var c = code.toUpperCase();
    if (c == 'UK') c = 'GB';
    final i = index[c];
    if (i == null) return null;
    return Offset((i % cols) * cell.width, (i ~/ cols) * cell.height) & cell;
  }
}

/// A country's flag with Apple's continuous (superellipse) corners and a
/// hairline edge; a globe when there is no flag for it.
class FlagIcon extends StatefulWidget {
  const FlagIcon(this.code, {super.key, this.width = 28});

  /// ISO 3166 code, e.g. JP.
  final String? code;
  final double width;

  @override
  State<FlagIcon> createState() => _FlagIconState();
}

class _FlagIconState extends State<FlagIcon> {
  FlagAtlas? _atlas = FlagAtlas.loaded;

  @override
  void initState() {
    super.initState();
    if (_atlas == null) {
      FlagAtlas.load().then((a) {
        if (mounted) setState(() => _atlas = a);
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width, h = w * .75;
    final src = _atlas?.cellOf(widget.code);
    final radius = w * flagRadius;
    return Semantics(
      excludeSemantics: true,
      child: SizedBox(
        width: w,
        height: h,
        child: src == null
            ? DecoratedBox(
                decoration: ShapeDecoration(
                  color: Hue.raised,
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius)),
                ),
                child: Icon(Icons.public, size: h * .8, color: Hue.muted),
              )
            : CustomPaint(painter: _FlagPainter(_atlas!.image, src, radius, Hue.p.dark)),
      ),
    );
  }
}

/// Corner radius as a share of the flag's width (the SwiftUI app uses the
/// same, with RoundedRectangle's .continuous style).
const flagRadius = .18;

class _FlagPainter extends CustomPainter {
  _FlagPainter(this.image, this.src, this.radius, this.dark);
  final ui.Image image;
  final Rect src;
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RSuperellipse.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.save();
    canvas.clipRSuperellipse(r);
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
    canvas.drawRSuperellipse(
      r.deflate(.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .5
        ..color = (dark ? Colors.white : Colors.black).withValues(alpha: dark ? .16 : .14),
    );
  }

  @override
  bool shouldRepaint(_FlagPainter o) => o.image != image || o.src != src || o.radius != radius || o.dark != dark;
}
