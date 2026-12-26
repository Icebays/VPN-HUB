// Renders the router pages with made-up data (no router needed):
//
//   flutter test integration_test/router_shots_test.dart -d linux --dart-define=OUT=/tmp/shots
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/plat.dart';
import 'package:vpnhub/ui/router_map.dart';
import 'package:vpnhub/ui/router_mode.dart';
import 'package:vpnhub/ui/router_more.dart';
import 'package:vpnhub/ui/router_net.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/router_setup.dart';
import 'package:vpnhub/ui/router_vpn.dart';
import 'package:vpnhub/ui/router_wifi.dart';
import 'package:vpnhub/ui/settings_kit.dart';
import 'package:vpnhub/ui/theme.dart';
import 'package:vpnhub/i18n.dart';

import '../test/native_bridge_test.dart' show FakeCore;
import '../test/router_demo.dart';
import 'screenshots_test.dart' show chrome, screenshotMode;

const out = String.fromEnvironment('OUT', defaultValue: 'build/screenshots');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('router pages', (t) async {
    SharedPreferences.setMockInitialValues({});
    Directory(out).createSync(recursive: true);
    Plat.override = Os.android;
    final c = AppController(core: FakeCore());
    final api = RouterClient(demoRouter);
    final key = GlobalKey();

    Future<void> shot(
      String name,
      Widget page, {
      double height = 860,
      bool setup = false,
      String vpn = 'hub',
      String mode = 'client',
      Future<void> Function()? then,
    }) async {
      fakeRouter(demoAnswers(setup: setup, vpn: vpn, mode: mode, region: vpn == 'own' ? 'HK' : 'CN'));
      for (final look in Brightness.values) {
        screenshotMode = look;
        final size = Size(400, height);
        await t.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox.expand(
              child: FittedBox(
                alignment: Alignment.topLeft,
                child: SizedBox.fromSize(
                  size: size,
                  child: RepaintBoundary(
                    key: key,
                    child: chrome(
                      Os.android,
                      size,
                      MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: buildTheme(Hue.p = Palette.of(look)), home: page),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pump(const Duration(milliseconds: 600));
        await t.pump(const Duration(milliseconds: 600));
        await then?.call();
        await t.pump(const Duration(milliseconds: 600));
        await t.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/$name-${look.name}.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }

    for (final (i, n) in ['overview', 'general', 'advanced'].indexed) {
      await shot('router-$n', RouterPage(key: ValueKey(n), controller: c, router: demoRouter, tab: i));
    }
    for (final spot in [MapSpot.devices, MapSpot.internet]) {
      await shot('router-${spot.name}', RouterPage(key: ValueKey(spot), controller: c, router: demoRouter, spot: spot));
    }
    await shot(
      'router-none',
      RouterPage(controller: c, router: demoRouter),
      vpn: '',
    );
    await shot(
      'router-own',
      RouterPage(controller: c, router: demoRouter),
      vpn: 'own',
    );
    await shot(
      'router-own-advanced',
      RouterPage(controller: c, router: demoRouter, tab: 2),
      vpn: 'own',
    );
    await shot(
      'router-server',
      RouterPage(controller: c, router: demoRouter),
      vpn: '',
      mode: 'server',
    );
    await shot(
      'router-mode',
      RouterModePage(api: api),
      then: () async {
        await t.tap(find.text('伺服器'));
        await t.pump(const Duration(milliseconds: 300));
      },
    );
    await shot(
      'router-vpns',
      RouterVpnPage(controller: c, api: api, status: const {}),
      vpn: 'own',
    );
    await shot('router-add', AddVpnPage(controller: c, api: api));
    await shot('router-wifi', WifiPage(api: api));
    await shot('router-wan', WanPage(api: api));
    await shot('router-ports', PortsPage(api: api, devices: const []), height: 1100);
    await shot('router-lan', LanPage(api: api, devices: const []), height: 1100);
    await shot('router-routes', RoutesPage(api: api));
    await shot('router-clock', ClockPage(api: api), height: 1100);
    await shot('router-log', LogPage(api: api));
    await shot('router-diagnose', DiagnosePage(api: api));
    await shot('router-qr', WifiQrPage(api: api));
    await shot('router-notices', NoticesPage(api: api));
    await shot(
      'router-device',
      RouterPage(controller: c, router: demoRouter, tab: 1),
      then: () async {
        await t.tap(find.text('細佬 Switch'));
        await t.pump(const Duration(milliseconds: 100));
        await t.pump(const Duration(milliseconds: 600));
      },
    );
    Finder field(String label, [int i = 0]) => find.descendant(of: find.widgetWithText(FieldRow, tr(label)).at(i), matching: find.byType(TextField));
    for (final l in [Lang.yue, Lang.en]) {
      setLanguage(l.code);
      for (var step = 0; step < 6; step++) {
        // 1 to 5, and the Wi-Fi with a name for each band.
        final each = step == 5, name = 'router-setup-${l.code}-${each ? '2-each' : step + 1}';
        await shot(
          name,
          RouterSetupPage(controller: c, router: demoRouter),
          setup: true,
          then: () async {
            Future<void> tap(String text) async {
              FocusManager.instance.primaryFocus?.unfocus();
              await t.pump(const Duration(milliseconds: 300));
              await t.ensureVisible(find.text(tr(text)));
              await t.tap(find.text(tr(text)));
              for (var i = 0; i < 4; i++) {
                await t.pump(const Duration(milliseconds: 200));
              }
            }

            if (step == 0) return;
            await tap('略過');
            await t.enterText(field('名稱'), 'Lok Home');
            await t.enterText(field('密碼'), 'coffee-2026');
            if (each) {
              await tap('所有頻段共用名稱');
              await t.enterText(field('名稱', 1), 'Lok Home 5G');
              await t.enterText(field('密碼', 1), 'coffee-2026');
              FocusManager.instance.primaryFocus?.unfocus();
              await t.pump(const Duration(milliseconds: 300));
              await t.drag(find.byType(Scrollable).first, const Offset(0, 1200));
            }
            if (step == 1 || each) return FocusManager.instance.primaryFocus?.unfocus();
            await tap('下一步');
            await t.enterText(field('路由器密碼'), 'router-admin');
            if (step == 2) return FocusManager.instance.primaryFocus?.unfocus();
            await tap('下一步');
            if (step == 4) await tap('完成設定');
          },
        );
      }
    }
    await t.pumpWidget(const SizedBox());
  });
}
