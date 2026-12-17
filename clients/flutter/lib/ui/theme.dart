import 'package:material_ui/material_ui.dart';

/// "Lighthouse" palette shared with the admin panel: a navy night sea,
/// a beacon-amber light, sea-glass for healthy, signal red for blocked.
abstract final class Hue {
  static const night = Color(0xFF0F1A2B);
  static const deck = Color(0xFF16233A);
  static const deck2 = Color(0xFF1C2B45);
  static const line = Color(0xFF26364F);
  static const text = Color(0xFFE7EDF6);
  static const muted = Color(0xFF8C9CB5);
  static const beacon = Color(0xFFF2B544);
  static const beaconInk = Color(0xFF2A1D00);
  static const glass = Color(0xFF5FD0B0);
  static const signal = Color(0xFFFF6B5E);
}

ThemeData buildTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Hue.beacon,
    onPrimary: Hue.beaconInk,
    secondary: Hue.glass,
    onSecondary: Hue.night,
    error: Hue.signal,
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
  return base.copyWith(
    scaffoldBackgroundColor: Hue.night,
    textTheme: t.copyWith(
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: .2),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      bodyMedium: t.bodyMedium?.copyWith(color: Hue.text),
      bodySmall: t.bodySmall?.copyWith(color: Hue.muted),
    ),
    cardTheme: const CardThemeData(
      color: Hue.deck,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    dividerTheme: const DividerThemeData(color: Hue.line, thickness: 1, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Hue.night,
      indicatorColor: Hue.deck2,
      surfaceTintColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? Hue.beacon : Hue.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(fontFamily: 'Barlow', fontSize: 12, color: s.contains(WidgetState.selected) ? Hue.text : Hue.muted),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Hue.night,
      indicatorColor: Hue.deck2,
      selectedIconTheme: IconThemeData(color: Hue.beacon),
      unselectedIconTheme: IconThemeData(color: Hue.muted),
      selectedLabelTextStyle: TextStyle(fontFamily: 'Barlow', color: Hue.text, fontSize: 13),
      unselectedLabelTextStyle: TextStyle(fontFamily: 'Barlow', color: Hue.muted, fontSize: 13),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide(color: Hue.line)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.beacon : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.beaconInk : Hue.text),
        visualDensity: VisualDensity.compact,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.beaconInk : Hue.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Hue.beacon : Hue.deck2),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Hue.deck2,
      contentTextStyle: TextStyle(fontFamily: 'Barlow', color: Hue.text),
      behavior: SnackBarBehavior.floating,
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
  const Tag(this.text, {super.key, this.color = Hue.muted, this.filled = false});
  final String text;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: filled ? color : color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(text, style: TextStyle(fontSize: 12, height: 1.4, color: filled ? Hue.beaconInk : color, fontWeight: FontWeight.w500)),
  );
}

/// Section heading.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
    child: Row(
      children: [
        Text(text, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        ?trailing,
      ],
    ),
  );
}

/// Brand mark: lamp + beam, matching the admin panel.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final u = s.width / 32;
    canvas.drawCircle(
      Offset(16 * u, 16 * u),
      14 * u,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * u
        ..color = Hue.beacon.withValues(alpha: .45),
    );
    canvas.drawPath(
      Path()
        ..moveTo(14 * u, 16 * u)
        ..lineTo(28 * u, 10 * u)
        ..lineTo(28 * u, 22 * u)
        ..close(),
      Paint()..color = Hue.beacon.withValues(alpha: .55),
    );
    canvas.drawCircle(Offset(12 * u, 16 * u), 4.2 * u, Paint()..color = Hue.beacon);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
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
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.headlineSmall),
          if (lede != null) ...[const SizedBox(height: 6), Text(lede!, style: t.bodyMedium?.copyWith(color: Hue.muted, height: 1.5))],
        ],
      ),
    );
  }
}
