import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A tab: Material icons for Flutter, SF Symbols for the iOS tab bar.
typedef Dest = ({IconData icon, IconData selectedIcon, String label, String symbol, String selectedSymbol});

/// iOS 26 or later draws UIKit's tab bar in Liquid Glass.
bool get nativeGlassTabBar {
  if (!Platform.isIOS) return false;
  final m = RegExp(r'(\d+)\.').firstMatch(Platform.operatingSystemVersion);
  return m != null && int.parse(m.group(1)!) >= 26;
}

/// Floating frosted pill with the tabs (Android, older iOS, narrow
/// desktop windows).
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({super.key, required this.dests, required this.index, required this.onSelect});
  final List<Dest> dests;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Content scrolls under the bar; fade it out behind the pill.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Hue.bg.withValues(alpha: 0), Hue.bg.withValues(alpha: .92)],
          stops: const [0, .55],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, bottom > 0 ? bottom : 14),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Glass(
              child: SizedBox(
                height: 64,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = (box.maxWidth - 12) / dests.length;
                    return Stack(
                      children: [
                        // The selection lens slides between tabs.
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutBack,
                          left: 6 + w * index,
                          top: 6,
                          width: w,
                          height: 52,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Hue.p.dark ? Colors.white.withValues(alpha: .12) : Hue.fill.withValues(alpha: .09),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Hue.p.dark ? Colors.white.withValues(alpha: .10) : Hue.fill.withValues(alpha: .08)),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            children: [
                              for (final (i, d) in dests.indexed)
                                Expanded(
                                  child: _Tab(dest: d, selected: i == index, onTap: () => onSelect(i)),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.dest, required this.selected, required this.onTap});
  final Dest dest;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Hue.accent : Hue.muted;
    return Semantics(
      selected: selected,
      button: true,
      label: dest.label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1,
              duration: const Duration(milliseconds: 220),
              child: Icon(selected ? dest.selectedIcon : dest.icon, color: color, size: 24),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: TextStyle(
                fontFamily: 'Barlow',
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? Hue.text : Hue.muted,
              ),
              child: Text(dest.label),
            ),
          ],
        ),
      ),
    );
  }
}

/// UIKit's own tab bar (UITabBarController), so iOS 26 draws it in
/// Liquid Glass. Falls back to [fallback] when the native view does not
/// come up.
class NativeTabBar extends StatefulWidget {
  const NativeTabBar({super.key, required this.dests, required this.index, required this.onSelect, required this.fallback});
  final List<Dest> dests;
  final int index;
  final ValueChanged<int> onSelect;
  final Widget fallback;

  @override
  State<NativeTabBar> createState() => _NativeTabBarState();
}

class _NativeTabBarState extends State<NativeTabBar> {
  MethodChannel? _channel;
  double? _height;
  bool _failed = false;
  Timer? _watchdog;

  @override
  void initState() {
    super.initState();
    _watchdog = Timer(const Duration(seconds: 3), () {
      if (_height == null && mounted) setState(() => _failed = true);
    });
  }

  @override
  void didUpdateWidget(NativeTabBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _channel?.invokeMethod('select', widget.index).ignore();
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  void _created(int id) {
    _channel = MethodChannel('vpnhub/tabbar/$id')
      ..setMethodCallHandler((call) async {
        switch (call.method) {
          case 'height':
            final h = (call.arguments as num).toDouble();
            if (mounted && h > 0 && h != _height) setState(() => _height = h);
          case 'select':
            widget.onSelect(call.arguments as int);
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback;
    // Until UIKit reports the bar's height, reserve the usual size.
    final h = _height ?? 62 + MediaQuery.paddingOf(context).bottom;
    return SizedBox(
      height: h,
      child: UiKitView(
        viewType: 'vpnhub/tabbar',
        layoutDirection: TextDirection.ltr,
        creationParams: {
          'index': widget.index,
          'items': [
            for (final d in widget.dests) {'title': d.label, 'symbol': d.symbol, 'selectedSymbol': d.selectedSymbol},
          ],
        },
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _created,
      ),
    );
  }
}

/// Sidebar for wide windows (macOS, Windows, tablets).
class SideBar extends StatelessWidget {
  const SideBar({super.key, required this.dests, required this.index, required this.onSelect});
  final List<Dest> dests;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      width: 212,
      decoration: BoxDecoration(
        color: Hue.card,
        border: Border(right: BorderSide(color: Hue.line)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 22, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 28),
            child: Row(
              children: [
                const BrandMark(size: 30, tile: true),
                const SizedBox(width: 10),
                Text('VPN-HUB', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: .4)),
              ],
            ),
          ),
          for (final (i, d) in dests.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: i == index ? Hue.raised : Colors.transparent,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onSelect(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        Icon(i == index ? d.selectedIcon : d.icon, size: 22, color: i == index ? Hue.accent : Hue.muted),
                        const SizedBox(width: 12),
                        Text(
                          d.label,
                          style: t.bodyLarge?.copyWith(color: i == index ? Hue.text : Hue.muted, fontWeight: i == index ? FontWeight.w600 : FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
