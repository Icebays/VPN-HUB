import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A tab: Material icons for Flutter, SF Symbols for the iOS tab bar.
typedef Dest = ({IconData icon, IconData selectedIcon, String label, String symbol, String selectedSymbol});

/// Floating frosted pill with the tabs (Android, older iOS, narrow
/// desktop windows).
class GlassTabBar extends StatelessWidget {
  const GlassTabBar({super.key, required this.dests, required this.index, required this.onSelect, this.fade = true});
  final List<Dest> dests;
  final int index;
  final ValueChanged<int> onSelect;

  /// Fade the page out behind it; not over the home page's panel.
  final bool fade;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Content scrolls under the bar; fade it out behind the pill.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: fade
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Hue.bg.withValues(alpha: 0), Hue.bg.withValues(alpha: .92)],
                stops: const [0, .55],
              )
            : null,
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

/// Hides the iOS 26 native tab bar while a full page (the router, the QR
/// scanner) is pushed over the tabs, as UIKit's hidesBottomBarWhenPushed
/// does, and shows it again when the page is popped.
class NativeBarHider extends NavigatorObserver {
  int _pages = 0;

  void _sync() {
    if (CNTabBarNative.isEnabled) CNTabBarNative.setHidden(_pages > 0).ignore();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && previousRoute != null) {
      _pages++;
      _sync();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _gone(route);

  void _gone(Route<dynamic> route) {
    if (route is PageRoute && _pages > 0) {
      _pages--;
      _sync();
    }
  }
}

/// Sidebar for wide windows (macOS, Windows, tablets).
class SideBar extends StatelessWidget {
  const SideBar({super.key, required this.dests, required this.index, required this.onSelect, this.width = 212});
  final List<Dest> dests;

  /// Wider on a half-open foldable: up to the fold.
  final double width;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // The bar runs under the status bar (a foldable's inner display, a
    // tablet); its contents stay below it.
    final safe = MediaQuery.paddingOf(context);
    return Container(
      width: width + safe.left,
      decoration: BoxDecoration(
        color: Hue.card,
        border: Border(right: BorderSide(color: Hue.line)),
      ),
      padding: EdgeInsets.fromLTRB(14 + safe.left, 22 + safe.top, 14, 18 + safe.bottom),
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
