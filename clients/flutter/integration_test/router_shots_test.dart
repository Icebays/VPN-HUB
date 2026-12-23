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
import 'package:vpnhub/ui/router_more.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/router_setup.dart';
import 'package:vpnhub/ui/router_wifi.dart';
import 'package:vpnhub/ui/theme.dart';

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

    Future<void> shot(String name, Widget page, {double height = 860, bool setup = false, Future<void> Function()? then}) async {
      fakeRouter(demoAnswers(setup: setup));
      for (final mode in Brightness.values) {
        screenshotMode = mode;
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
                      MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: buildTheme(Hue.p = Palette.of(mode)), home: page),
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
          File('$out/$name-${mode.name}.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }

    for (final (i, n) in ['overview', 'general', 'advanced'].indexed) {
      await shot('router-$n', RouterPage(key: ValueKey(n), controller: c, router: demoRouter, tab: i));
    }
    await shot('router-wifi', WifiPage(api: api));
    await shot('router-wan', WanPage(api: api));
    await shot('router-ports', PortsPage(api: api, devices: const []));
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
    await shot('router-setup', RouterSetupPage(controller: c, router: demoRouter), setup: true);
    await t.pumpWidget(const SizedBox());
  });
}
