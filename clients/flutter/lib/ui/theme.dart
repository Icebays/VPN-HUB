import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Navy palette shared with the admin panel. Aqua means protected,
/// amber means attention, coral means unprotected or blocked.
abstract final class Hue {
  static const night = Color(0xFF071330);
  static const deck = Color(0xFF0E1C42);
  static const deck2 = Color(0xFF15275A);
  static const line = Color(0xFF233668);
  static const text = Color(0xFFEEF2FB);
  static const muted = Color(0xFF93A2C7);

  /// Accent: protected, selected, primary action.
  static const aqua = Color(0xFF3FE0C5);
  static const aquaInk = Color(0xFF02261F);

  /// Light call-to-action buttons on navy (Disconnect, Pause …).
  static const paper = Color(0xFFEAF0FF);
  static const paperInk = Color(0xFF0A1A44);

  static const amber = Color(0xFFF5B544);
  static const coral = Color(0xFFFF6B6B);

  /// Bright navy used for glows and the logo.
  static const azure = Color(0xFF3D6BFF);
}

ThemeData buildTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Hue.aqua,
    onPrimary: Hue.aquaInk,
    secondary: Hue.paper,
    onSecondary: Hue.paperInk,
    error: Hue.coral,
    onError: Hue.night,
    surface: Hue.night,
    onSurface: Hue.text,
    onSurfaceVariant: Hue.muted,
    surfaceContainerLowest: Hue.night,
    surfaceContainerLow: Hue.deck,
    surfaceContainer: Hue.deck,
    surfaceContainerHigh: Hue.deck2,
    surfaceContainerHighest: Hue.deck2,
    outline: Hue.line,
    outlineVariant: Hue.line,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Barlow', useMaterial3: true);
  final t = base.textTheme.apply(bodyColor: Hue.text, displayColor: Hue.text);
  const pill = StadiumBorder();
  return base.copyWith(
    scaffoldBackgroundColor: Hue.night,
    textTheme: t.copyWith(
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: .2),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: .2),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: t.bodyMedium?.copyWith(color: Hue.text),
      bodySmall: t.bodySmall?.copyWith(color: Hue.muted),
    ),
    cardTheme: const CardThemeData(
      color: Hue.deck,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))),
    ),
    dividerTheme: const DividerThemeData(color: Hue.line, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Hue.paper,
        foregroundColor: Hue.paperInk,
        disabledBackgroundColor: Hue.deck2,
        minimumSize: const Size(0, 50),
        shape: pill,
        textStyle: const TextStyle(fontFamily: 'Barlow', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Hue.text,
        side: const BorderSide(color: Hue.line, width: 1.4),
        minimumSize: const Size(0, 50),
        shape: pill,
        textStyle: const TextStyle(fontFamily: 'Barlow', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Hue.aqua)),
    navigationRailTheme: const NavigationRailThemeData(backgroundColor: Hue.night),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide(color: Hue.line)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.aqua : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.aquaInk : Hue.text),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.aquaInk : Hue.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.aqua : Hue.deck2),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.aqua : Hue.muted)),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Hue.deck,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Hue.line,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Hue.deck,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Hue.deck2),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)))),
      ),
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: Hue.deck2,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Hue.deck,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: Hue.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: Hue.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        borderSide: BorderSide(color: Hue.aqua, width: 1.6),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Hue.deck2,
      contentTextStyle: TextStyle(fontFamily: 'Barlow', color: Hue.text),
      behavior: SnackBarBehavior.floating,
      shape: StadiumBorder(),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      },
    ),
  );
}

/// Small rounded label used for node states.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = Hue.muted});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, height: 1.4, color: color, fontWeight: FontWeight.w500),
    ),
  );
}

/// Section heading.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
    child: Row(
      children: [
        Text(text, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        ?trailing,
      ],
    ),
  );
}

/// The app logo: a shield with three linked nodes (the hub). Same
/// drawing as the launcher icon and the admin panel's mark.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size, this.color = Hue.text, this.ink = Hue.night, this.tile = false});
  final double size;

  /// Shield colour and the colour of the hub cut into it.
  final Color color, ink;

  /// Draw on a rounded navy tile, like the launcher icon.
  final bool tile;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(color: color, ink: tile ? const Color(0xFF0B1D52) : ink, tile: tile),
  );
}

/// Shield outline in a 100 × 100 box.
Path shieldPath(double u) => Path()
  ..moveTo(50 * u, 8 * u)
  ..cubicTo(62 * u, 15 * u, 74 * u, 18 * u, 84 * u, 19 * u)
  ..cubicTo(85 * u, 30 * u, 85 * u, 42 * u, 84 * u, 51 * u)
  ..cubicTo(81 * u, 72 * u, 67 * u, 85 * u, 50 * u, 93 * u)
  ..cubicTo(33 * u, 85 * u, 19 * u, 72 * u, 16 * u, 51 * u)
  ..cubicTo(15 * u, 42 * u, 15 * u, 30 * u, 16 * u, 19 * u)
  ..cubicTo(26 * u, 18 * u, 38 * u, 15 * u, 50 * u, 8 * u)
  ..close();

class _MarkPainter extends CustomPainter {
  _MarkPainter({required this.color, required this.ink, required this.tile});
  final Color color, ink;
  final bool tile;

  @override
  void paint(Canvas canvas, Size s) {
    var u = s.width / 100;
    if (tile) {
      final r = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(s.width * .23));
      canvas.drawRRect(r, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, s.height), const [Color(0xFF16307A), Color(0xFF081644)]));
      canvas.save();
      canvas.translate(s.width * .17, s.height * .17);
      u *= .66;
    }
    canvas.drawPath(shieldPath(u), Paint()..color = color);
    // Hub: three nodes on a ring around the centre, joined to it.
    final c = Offset(50 * u, 49 * u);
    final hub = Paint()
      ..color = ink
      ..strokeWidth = 4.6 * u
      ..strokeCap = StrokeCap.round;
    for (final a in [-90.0, 30.0, 150.0]) {
      final d = Offset(math.cos(a * math.pi / 180), math.sin(a * math.pi / 180));
      canvas.drawLine(c, c + d * 19 * u, hub);
      canvas.drawCircle(c + d * 19 * u, 7 * u, Paint()..color = ink);
    }
    canvas.drawCircle(c, 8.5 * u, Paint()..color = ink);
    if (tile) canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.ink != ink || old.tile != tile;
}

/// Page heading with an optional one-line explanation.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.lede});
  final String title;
  final String? lede;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.headlineMedium),
          if (lede != null) ...[const SizedBox(height: 8), Text(lede!, style: t.bodyMedium?.copyWith(color: Hue.muted, height: 1.5))],
        ],
      ),
    );
  }
}

/// Frosted panel for floating chrome (the tab bar on Android / desktop).
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 999});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [const Color(0xFF233A7A).withValues(alpha: .72), const Color(0xFF0E1C42).withValues(alpha: .78)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: .10)),
        ),
        child: child,
      ),
    ),
  );
}
