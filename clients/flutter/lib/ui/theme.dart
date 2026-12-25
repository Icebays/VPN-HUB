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
