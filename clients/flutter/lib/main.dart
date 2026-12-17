import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'ui/home_page.dart';
import 'ui/profiles_page.dart';
import 'ui/settings_page.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  await controller.load();
  runApp(VpnHubApp(controller: controller));
}

class VpnHubApp extends StatefulWidget {
  const VpnHubApp({super.key, required this.controller, this.initialTab = 0});
  final AppController controller;

  /// 0 = connect, 1 = subscriptions, 2 = settings.
  final int initialTab;

  @override
  State<VpnHubApp> createState() => _VpnHubAppState();
}

class _VpnHubAppState extends State<VpnHubApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Uri>? _links;
  late int _tab = widget.initialTab;

  @override
  void initState() {
    super.initState();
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
  void dispose() {
    _links?.cancel();
    super.dispose();
  }

  static const _dest = [(Icons.shield_outlined, Icons.shield, '連接'), (Icons.dns_outlined, Icons.dns, '訂閱'), (Icons.tune_outlined, Icons.tune, '設定')];

  @override
  Widget build(BuildContext context) {
    final pages = [HomePage(controller: widget.controller), ProfilesPage(controller: widget.controller), SettingsPage(controller: widget.controller)];
    return MaterialApp(
      title: 'VPN-HUB',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      theme: buildTheme(),
      home: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          // Fade-through between tabs; pages stay alive so lists keep
          // their scroll position.
          final body = Stack(
            children: [
              for (final (i, page) in pages.indexed)
                IgnorePointer(
                  ignoring: i != _tab,
                  child: TickerMode(
                    enabled: i == _tab,
                    child: AnimatedOpacity(
                      opacity: i == _tab ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: AnimatedSlide(
                        offset: i == _tab ? Offset.zero : const Offset(0, .015),
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        child: page,
                      ),
                    ),
                  ),
                ),
            ],
          );
          void go(int i) => setState(() => _tab = i);
          if (wide) {
            return Scaffold(
              body: SafeArea(
                child: Row(
                  children: [
                    NavigationRail(
                      selectedIndex: _tab,
                      onDestinationSelected: go,
                      labelType: NavigationRailLabelType.all,
                      leading: const Padding(padding: EdgeInsets.fromLTRB(0, 8, 0, 20), child: BrandMark(size: 32)),
                      destinations: [for (final d in _dest) NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3))],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                ),
              ),
            );
          }
          return Scaffold(
            body: SafeArea(child: body),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: go,
              height: 66,
              destinations: [for (final d in _dest) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3)],
            ),
          );
        },
      ),
    );
  }
}
