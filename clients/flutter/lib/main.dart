import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'ui/home_page.dart';
import 'ui/profiles_page.dart';
import 'ui/settings_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  await controller.load();
  runApp(VpnHubApp(controller: controller));
}

class VpnHubApp extends StatefulWidget {
  const VpnHubApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<VpnHubApp> createState() => _VpnHubAppState();
}

class _VpnHubAppState extends State<VpnHubApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Uri>? _links;
  int _tab = 0;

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

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3DDC97);
    final pages = [
      HomePage(controller: widget.controller),
      ProfilesPage(controller: widget.controller),
      SettingsPage(controller: widget.controller),
    ];
    return MaterialApp(
      title: 'VPN-HUB',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      themeMode: ThemeMode.system,
      theme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: Scaffold(
        body: SafeArea(
          child: IndexedStack(index: _tab, children: pages),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.shield_outlined), selectedIcon: Icon(Icons.shield), label: '連接'),
            NavigationDestination(icon: Icon(Icons.dns_outlined), selectedIcon: Icon(Icons.dns), label: '訂閱'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: '設定'),
          ],
        ),
      ),
    );
  }
}
