import 'dart:async';
import 'dart:ui' show DisplayFeatureState, DisplayFeatureType;

import 'package:app_links/app_links.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'native_bridge.dart';
import 'server_admin.dart';
import 'ui/localizations.dart';
import 'ui/manage_page.dart';
import 'ui/glass.dart';
import 'ui/home_page.dart';
import 'ui/intro.dart';
import 'ui/nav.dart';
import 'ui/passkey_flow.dart';
import 'ui/profiles_page.dart';
import 'ui/router_page.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';
import 'i18n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Hue.p = Palette.of(WidgetsBinding.instance.platformDispatcher.platformBrightness);
  final controller = AppController();
  await controller.load();
  runApp(VpnHubApp(controller: controller));
}

/// Entry point of the native iPhone and Mac apps: the same logic, no
/// Flutter UI (the screens are SwiftUI).
@pragma('vm:entry-point')
Future<void> nativeMain() => runNative();

class VpnHubApp extends StatefulWidget {
  const VpnHubApp({super.key, required this.controller, this.initialTab = 0, this.brightness, this.intro = true});
  final AppController controller;

  /// Light or dark regardless of the system (screenshots).
  final Brightness? brightness;

  /// Play the opening animation.
  final bool intro;

  /// 0 = connect, 1 = subscriptions, 2 = settings.
  final int initialTab;

  @override
  State<VpnHubApp> createState() => _VpnHubAppState();
}

class _VpnHubAppState extends State<VpnHubApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _nav = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _links;
  late int _tab = widget.initialTab;
  late bool _intro = widget.intro;

  /// iOS 26+: the tab bar is the system's own TabView (Liquid Glass), with
  /// the Flutter screens inside it. [_nativeFailed] falls back to the
  /// Flutter bar.
  bool _native = false, _nativeFailed = false;
  final _hider = NativeBarHider();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onLanguage);
    // vpnhub://import?... deep links (QR codes from the admin panel).
    try {
      _links = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
    } catch (_) {}
    if (!_intro) WidgetsBinding.instance.addPostFrameCallback((_) => _enableNativeBar());
  }

  Future<void> _enableNativeBar() async {
    if (!iosGlass || _native || _nativeFailed) return;
    try {
      await CNTabBarNative.enable(
        asRoot: true,
        showCloseButton: false,
        minimizeBehavior: CNTabMinimizeBehavior.never,
        selectedIndex: _tab,
        tintColor: Hue.accent,
        isDark: Hue.p.dark,
        tabs: [for (final d in _dest) CNTab(title: d.label, sfSymbol: CNSymbol(d.symbol), activeSfSymbol: CNSymbol(d.selectedSymbol))],
        onTabSelected: (i) {
          if (mounted && i != _tab) setState(() => _tab = i);
        },
        onDismissed: () {
          if (!mounted) return;
          setState(() {
            _native = false;
            _nativeFailed = true;
          });
        },
      );
    } catch (_) {
      // Keep the Flutter bar.
    }
    if (!mounted) return;
    setState(() {
      _native = CNTabBarNative.isEnabled;
      _nativeFailed = !_native;
    });
  }

  Future<void> _onLink(Uri uri) async {
    if (uri.scheme != 'vpnhub') return;
    // The passkey page returning: the sign-in that opened it is waiting.
    if (uri.host == 'admin-auth') return;
    if (uri.host == 'admin') {
      // The panel's "add to the phone app" link.
      final say = _messenger.currentState?.showSnackBar;
      try {
        AdminServer? s;
        try {
          s = await widget.controller.addServerLink(uri.toString());
        } on AdminException catch (e) {
          final ctx = _nav.currentContext;
          if (e.code != 'passkey' || ctx == null || !ctx.mounted) rethrow;
          s = await finishWithPasskey(ctx, widget.controller, e);
        }
        if (s != null) {
          setState(() => _tab = 2);
          say?.call(SnackBar(content: Text(tr('已加入管理：{}', [s.name]))));
        }
      } catch (e) {
        say?.call(SnackBar(content: Text(tr('加入失敗：{}', [e]))));
      }
      return;
    }
    if (uri.host == 'router') {
      // QR code from the router's LuCI page, scanned with the phone camera.
      try {
        final r = await widget.controller.pairRouterLink(uri.toString());
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(tr('已和路由器「{}」配對', [r.name]))));
        // From the router's first-time setup page: go on with it here.
        await widget.controller.scanRouter();
        if (widget.controller.lanRouter?.setup ?? false) {
          await _nav.currentState?.push(MaterialPageRoute<void>(builder: (_) => routerPage(widget.controller, r)));
        }
      } catch (e) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(tr('配對失敗：{}', [e]))));
      }
      return;
    }
    try {
      final p = await widget.controller.importLink(uri.toString());
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(tr('已導入：{}', [p.name]))));
    } catch (e) {
      _messenger.currentState?.showSnackBar(SnackBar(content: Text(tr('導入失敗：{}', [e]))));
    }
  }

  /// Colours ([Hue]) and texts ([tr]) are read while building.
  void _rebuildAll() {
    void dirty(Element e) {
      e.markNeedsBuild();
      e.visitChildren(dirty);
    }

    if (!mounted) return;
    (context as Element).visitChildren(dirty);
    setState(() {});
  }

  Lang _shown = lang;
  void _onLanguage() {
    if (_shown == lang) return;
    _shown = lang;
    _rebuildAll();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    widget.controller.systemLanguageChanged();
  }

  @override
  void didChangePlatformBrightness() {
    if (widget.brightness != null) return;
    final p = Palette.of(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    if (p == Hue.p) return;
    Hue.p = p;
    if (_native) {
      CNTabBarNative.setBrightness(isDark: p.dark).ignore();
      CNTabBarNative.setStyle(tintColor: p.accent).ignore();
    }
    _rebuildAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onLanguage);
    _links?.cancel();
    super.dispose();
  }

  static List<Dest> get _dest => [
    (icon: Icons.shield_outlined, selectedIcon: Icons.shield, label: tr('連接'), symbol: 'shield', selectedSymbol: 'shield.fill'),
    (icon: Icons.dns_outlined, selectedIcon: Icons.dns, label: tr('訂閱'), symbol: 'server.rack', selectedSymbol: 'server.rack'),
    (
      icon: Icons.admin_panel_settings_outlined,
      selectedIcon: Icons.admin_panel_settings,
      label: tr('管理'),
      symbol: 'slider.horizontal.3',
      selectedSymbol: 'slider.horizontal.3',
    ),
    (icon: Icons.tune_outlined, selectedIcon: Icons.tune, label: tr('設定'), symbol: 'gearshape', selectedSymbol: 'gearshape.fill'),
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.brightness != null) Hue.p = Palette.of(widget.brightness!);
    return MaterialApp(
      title: 'VPN-HUB',
      // For the font's Chinese glyphs.
      locale: lang.locale,
      supportedLocales: [for (final l in Lang.values) l.locale],
      localizationsDelegates: appLocalizations,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      navigatorKey: _nav,
      // Keeps the native glass controls under sheets and dialogs, and hides
      // the native tab bar while a full page is pushed.
      navigatorObservers: [CNTabBarRouteObserver(), _hider],
      theme: buildTheme(Hue.p),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Hue.p.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Stack(
          children: [
            ?child,
            if (_intro)
              Positioned.fill(
                child: Intro(
                  onDone: () {
                    setState(() => _intro = false);
                    _enableNativeBar();
                  },
                ),
              ),
          ],
        ),
      ),
      home: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720 && !_native;
          // The home page's map runs under the status bar and the tab
          // bar; it keeps its own controls clear of them.
          Widget safe(Widget page) => wide ? SafeArea(left: false, child: page) : SafeArea(bottom: false, child: page);
          final pages = [
            HomePage(controller: widget.controller, sidebar: wide),
            safe(ProfilesPage(controller: widget.controller)),
            safe(ManagePage(controller: widget.controller)),
            safe(SettingsPage(controller: widget.controller)),
          ];
          // Fade-through between tabs; pages stay alive so lists keep
          // their scroll position. The fade sits outside TickerMode so the
          // page being left can finish fading out.
          final body = Stack(
            children: [
              for (final (i, page) in pages.indexed)
                IgnorePointer(
                  ignoring: i != _tab,
                  child: AnimatedOpacity(
                    opacity: i == _tab ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    child: AnimatedSlide(
                      offset: i == _tab ? Offset.zero : const Offset(0, .012),
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: TickerMode(enabled: i == _tab, child: page),
                    ),
                  ),
                ),
            ],
          );
          void go(int i) {
            if (i == _tab) return;
            setState(() => _tab = i);
            if (_native) CNTabBarNative.setSelectedIndex(i).ignore();
          }

          if (wide) {
            // A foldable open like a book, half-folded (or with a hinge):
            // the sidebar takes the near side and the page the far side,
            // so nothing sits across the fold.
            final fold = _fold(context, box.maxWidth);
            return Scaffold(
              body: Row(
                children: [
                  SideBar(dests: _dest, index: _tab, onSelect: go, width: fold?.left ?? 212),
                  if (fold != null) SizedBox(width: fold.width),
                  Expanded(child: body),
                ],
              ),
            );
          }
          // The native bar is outside Flutter: the safe area at the bottom
          // already includes it. Until it is up (during the opening
          // animation) no bar is drawn, so it does not jump.
          final flutterBar = !_native && (!iosGlass || _nativeFailed);
          return Scaffold(
            // Pages scroll under the floating bar.
            extendBody: true,
            body: body,
            bottomNavigationBar: flutterBar ? GlassTabBar(dests: _dest, index: _tab, onSelect: go, fade: _tab != 0 || widget.controller.active == null) : null,
          );
        },
      ),
    );
  }
}

/// A fold or hinge running down the screen that content should keep off:
/// a hinge always, a fold while half open. Only when both sides have room
/// (the sidebar on one, a page on the other).
Rect? _fold(BuildContext context, double width) {
  for (final f in MediaQuery.displayFeaturesOf(context)) {
    final b = f.bounds;
    final across = f.type == DisplayFeatureType.hinge || (f.type == DisplayFeatureType.fold && f.state == DisplayFeatureState.postureHalfOpened);
    if (across && b.height > b.width && b.left >= 200 && width - b.right >= 360) return b;
  }
  return null;
}
