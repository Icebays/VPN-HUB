// Renders the app's screens to PNG files for the README (desktop):
//
//   flutter test integration_test/screenshots_test.dart -d linux \
//     --dart-define=VPNHUB_LINK='vpnhub://import?...' \
//     --dart-define=PROBE_URL=https://probe.example/ \
//     --dart-define=LOCAL_PROBE_URL=http://probe.example/ \
//     --dart-define=OUT=/tmp/shots
//
// Each screen is rendered twice: at a phone size (the Android / iOS
// layout) and at a desktop window size.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/main.dart';
import 'package:vpnhub/models.dart';

const link = String.fromEnvironment('VPNHUB_LINK');
const probe = String.fromEnvironment('PROBE_URL');
const localProbe = String.fromEnvironment('LOCAL_PROBE_URL');
const out = String.fromEnvironment('OUT', defaultValue: 'build/screenshots');

final _boundary = GlobalKey();

/// Lays the app out at [size] and scales it into the test window, so taps
/// still land; the screenshot is taken at the layout size.
Widget frame(AppController c, Size size, {int tab = 0}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox.expand(
    child: FittedBox(
      alignment: Alignment.topLeft,
      child: SizedBox.fromSize(
        size: size,
        child: RepaintBoundary(key: _boundary, child: VpnHubApp(key: ValueKey('$size$tab'), controller: c, initialTab: tab)),
      ),
    ),
  ),
);

Future<void> shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(milliseconds: 600));
  final box = _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await box.toImage(pixelRatio: 2);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('$out/$name.png').writeAsBytes(png!.buffer.asUint8List());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('screenshots', (tester) async {
    if (link.isEmpty) {
      markTestSkipped('pass --dart-define=VPNHUB_LINK=vpnhub://import?...');
      return;
    }
    Directory(out).createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
    final c = AppController();
    await c.load();
    if (probe.isNotEmpty) c.probeUrl = probe;
    if (localProbe.isNotEmpty) c.localProbeUrls = [localProbe];
    c.settings.autoReport = false;
    // The China rule sets are downloaded through the proxy on first start;
    // a test hub without internet access cannot serve them.
    c.settings.bypassCN = const bool.fromEnvironment('BYPASS_CN');
    await c.importLink(link);

    const phone = Size(390, 844);
    const desk = Size(1180, 780);

    // Disconnected.
    await tester.pumpWidget(frame(c, phone));
    await shot(tester, 'phone-home-off');

    // Connected and evaluated.
    await tester.runAsync(() async {
      await c.connect();
      await c.evaluate();
    });
    expect(c.status, CoreStatus.connected, reason: c.core.lastError ?? '');
    for (final (size, prefix) in [(phone, 'phone'), (desk, 'desktop')]) {
      for (final (tab, name) in [(0, 'home'), (1, 'profiles'), (2, 'settings')]) {
        await tester.pumpWidget(frame(c, size, tab: tab));
        await tester.pump(const Duration(seconds: 1));
        await shot(tester, '$prefix-$name');
      }
    }

    await tester.runAsync(c.disconnect);
    await tester.pumpWidget(const SizedBox());
  });
}
