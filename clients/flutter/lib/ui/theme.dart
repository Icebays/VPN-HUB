import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// One colour set. The app follows the phone's light or dark mode;
/// selection and primary actions are navy in both.
class Palette {
  const Palette({
    required this.brightness,
    required this.bg,
    required this.card,
    required this.raised,
    required this.line,
    required this.text,
    required this.muted,
    required this.fill,
    required this.accent,
    required this.ok,
    required this.amber,
    required this.coral,
    required this.brick,
    required this.steel,
  });
  final Brightness brightness;

  /// Page, cards, controls on cards, hairlines.
  final Color bg, card, raised, line;
  final Color text, muted;

  /// Navy fill for selected and primary controls; white text on it.
  final Color fill;

  /// Navy as a foreground on [bg] / [card] (lighter in dark mode).
  final Color accent;

  /// Protected / fast, attention, unprotected / blocked.
  final Color ok, amber, coral;

  /// The brick wall and the wrecking ball on the home screen.
  final Color brick, steel;

  bool get dark => brightness == Brightness.dark;

  static const light = Palette(
    brightness: Brightness.light,
    bg: Color(0xFFF1F3F8),
    card: Color(0xFFFFFFFF),
    raised: Color(0xFFE7EBF3),
    line: Color(0xFFD9DFEA),
    text: Color(0xFF0B1430),
    muted: Color(0xFF5E6986),
    fill: Color(0xFF1B2D5B),
    accent: Color(0xFF1B2D5B),
    ok: Color(0xFF12935F),
    amber: Color(0xFFC07A00),
    coral: Color(0xFFD63F48),
    brick: Color(0xFFE0663F),
    steel: Color(0xFF26304A),
  );

  static const darkMode = Palette(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    card: Color(0xFF111215),
    raised: Color(0xFF1C1E23),
    line: Color(0xFF2B2E36),
    text: Color(0xFFF3F4F7),
    muted: Color(0xFF8E94A3),
    fill: Color(0xFF26418A),
    accent: Color(0xFFA3B8F0),
    ok: Color(0xFF35D49A),
    amber: Color(0xFFF2B84B),
    coral: Color(0xFFFF6B6B),
    brick: Color(0xFFD45A36),
    steel: Color(0xFF4A5675),
  );

  static Palette of(Brightness b) => b == Brightness.dark ? darkMode : light;
}

/// The palette in use. [p] is switched when the phone changes between
/// light and dark mode, and the whole tree rebuilds.
abstract final class Hue {
  static Palette p = Palette.darkMode;

  static Color get bg => p.bg;
  static Color get card => p.card;
  static Color get raised => p.raised;
  static Color get line => p.line;
  static Color get text => p.text;
  static Color get muted => p.muted;
  static Color get fill => p.fill;
  static const onFill = Color(0xFFFFFFFF);
  static Color get accent => p.accent;
  static Color get ok => p.ok;
  static Color get amber => p.amber;
  static Color get coral => p.coral;
}

ThemeData buildTheme(Palette p) {
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.fill,
    onPrimary: Hue.onFill,
    secondary: p.accent,
    onSecondary: p.bg,
    error: p.coral,
    onError: Colors.white,
    surface: p.bg,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    surfaceContainerLowest: p.bg,
    surfaceContainerLow: p.card,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.raised,
    surfaceContainerHighest: p.raised,
    outline: p.line,
    outlineVariant: p.line,
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Barlow', useMaterial3: true);
  final t = base.textTheme.apply(bodyColor: p.text, displayColor: p.text);
  const pill = StadiumBorder();
  const label = TextStyle(fontFamily: 'Barlow', fontSize: 16, fontWeight: FontWeight.w600);
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(14)),
    borderSide: BorderSide(color: c, width: w),
  );
  return base.copyWith(
    scaffoldBackgroundColor: p.bg,
    textTheme: t.copyWith(
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.2),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: t.bodyMedium?.copyWith(color: p.text),
      bodySmall: t.bodySmall?.copyWith(color: p.muted),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        side: p.dark ? BorderSide.none : BorderSide(color: p.line.withValues(alpha: .6)),
      ),
    ),
    dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: p.muted),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.fill,
        foregroundColor: Hue.onFill,
        disabledBackgroundColor: p.raised,
        disabledForegroundColor: p.muted,
        minimumSize: const Size(0, 52),
        shape: pill,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        side: BorderSide(color: p.line, width: 1.4),
        minimumSize: const Size(0, 52),
        shape: pill,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: p.accent)),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: p.bg),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: p.line)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.fill : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.onFill : p.text),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.fill : p.raised),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.muted)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: p.line,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(BorderSide(color: p.line)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)))),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.raised.withValues(alpha: p.dark ? 1 : .5),
      border: field(p.line),
      enabledBorder: field(p.line),
      focusedBorder: field(p.accent, 1.6),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.dark ? p.raised : p.text,
      contentTextStyle: TextStyle(fontFamily: 'Barlow', color: p.dark ? p.text : p.bg),
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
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
  const Tag(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Hue.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, height: 1.4, color: c, fontWeight: FontWeight.w600),
      ),
    );
  }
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
  const BrandMark({super.key, required this.size, this.color, this.ink, this.tile = false});
  final double size;

  /// Shield colour and the colour of the hub cut into it.
  final Color? color, ink;

  /// Draw on a rounded navy tile, like the launcher icon.
  final bool tile;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(color: color ?? (tile ? Colors.white : Hue.text), ink: tile ? const Color(0xFF0B1D52) : ink ?? Hue.bg, tile: tile),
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
            colors: Hue.p.dark
                ? [const Color(0xFF2A2D35).withValues(alpha: .72), const Color(0xFF15161A).withValues(alpha: .80)]
                : [Colors.white.withValues(alpha: .82), const Color(0xFFF4F6FB).withValues(alpha: .86)],
          ),
          border: Border.all(color: Hue.p.dark ? Colors.white.withValues(alpha: .10) : const Color(0xFF0B1430).withValues(alpha: .08)),
          boxShadow: Hue.p.dark ? null : [BoxShadow(color: const Color(0xFF0B1430).withValues(alpha: .10), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: child,
      ),
    ),
  );
}
