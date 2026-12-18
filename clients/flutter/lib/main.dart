import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'ui/home_page.dart';
import 'ui/intro.dart';
import 'ui/nav.dart';
import 'ui/profiles_page.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Hue.p = Palette.of(WidgetsBinding.instance.platformDispatcher.platformBrightness);
  final controller = AppController();
  await controller.load();
  runApp(VpnHubApp(controller: controller));
}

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
  StreamSubscription<Uri>? _links;
  late int _tab = widget.initialTab;
  late bool _intro = widget.intro;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // vpnhub://import?... deep links (QR codes from the admin panel).
    try {
      _links = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
    } catch (_) {}
  }

  Future<void> _onLink(Uri uri) async {
    if (uri.scheme != 'vpnhub') return;
    if (uri.host == 'router') {
      // QR code from the router's LuCI page, scanned with the phone camera.
      try {
        final r = await widget.controller.pairRouterLink(uri.toString());
        _messenger.currentState?.showSnackBar(SnackBar(content: Text('已和路由器「${r.name}」配對')));
      } catch (e) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text('配對失敗：$e')));
      }
      return;
    }
    try {
      final p = await widget.controller.importLink(uri.toString());
      _messenger.currentState?.showSnackBar(SnackBar(content: Text('已導入：${p.name}')));
    } catch (e) {
      _messenger.currentState?.showSnackBar(SnackBar(content: Text('導入失敗：$e')));
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (widget.brightness != null) return;
    final p = Palette.of(WidgetsBinding.instance.platformDispatcher.platformBrightness);
    if (p == Hue.p) return;
    Hue.p = p;
    // Colours are read from [Hue] while building, so rebuild everything.
    void dirty(Element e) {
      e.markNeedsBuild();
      e.visitChildren(dirty);
    }

    if (mounted) (context as Element).visitChildren(dirty);
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    super.dispose();
  }

  static const List<Dest> _dest = [
    (icon: Icons.shield_outlined, selectedIcon: Icons.shield, label: '連接', symbol: 'shield', selectedSymbol: 'shield.fill'),
    (icon: Icons.dns_outlined, selectedIcon: Icons.dns, label: '訂閱', symbol: 'server.rack', selectedSymbol: 'server.rack'),
    (icon: Icons.tune_outlined, selectedIcon: Icons.tune, label: '設定', symbol: 'gearshape', selectedSymbol: 'gearshape.fill'),
  ];

  @override
  Widget build(BuildContext context) {
    if (widget.brightness != null) Hue.p = Palette.of(widget.brightness!);
    return MaterialApp(
      title: 'VPN-HUB',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(Hue.p),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Hue.p.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Stack(
          children: [
            ?child,
            if (_intro) Positioned.fill(child: Intro(onDone: () => setState(() => _intro = false))),
          ],
        ),
      ),
      home: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          final pages = [
            HomePage(controller: widget.controller, sidebar: wide),
            ProfilesPage(controller: widget.controller),
            SettingsPage(controller: widget.controller),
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
            if (i != _tab) setState(() => _tab = i);
          }

          if (wide) {
            return Scaffold(
              body: Row(
                children: [
                  SideBar(dests: _dest, index: _tab, onSelect: go),
                  Expanded(child: SafeArea(left: false, child: body)),
                ],
              ),
            );
          }
          final glass = GlassTabBar(dests: _dest, index: _tab, onSelect: go);
          return Scaffold(
            // Pages scroll under the floating bar.
            extendBody: true,
            body: SafeArea(bottom: false, child: body),
            bottomNavigationBar: nativeGlassTabBar ? NativeTabBar(dests: _dest, index: _tab, onSelect: go, fallback: glass) : glass,
          );
        },
      ),
    );
  }
}
