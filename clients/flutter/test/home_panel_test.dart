import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/i18n.dart';
import 'package:vpnhub/main.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/ui/nav.dart';
import 'package:vpnhub/ui/plat.dart';

import 'connection_info_test.dart' show PhoneCore;

Future<AppController> home(WidgetTester t, Size size, {bool on = true}) async {
  SharedPreferences.setMockInitialValues({});
  Plat.override = Os.android;
  addTearDown(() => Plat.override = null);
  t.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final c = AppController(core: PhoneCore('android'))
    ..locate = false
    ..profiles.add(
      Profile(
        id: 'a',
        name: 'HKT',
        subUrl: 'https://203.0.113.10:8443/s/x',
        location: const Spot(country: 'HK'),
        nodes: [for (var i = 0; i < 6; i++) NodeInfo(tag: 'n$i', proto: 'hysteria2', host: '203.0.113.10', port: 20000 + i)],
      ),
    )
    ..activeId = 'a';
  await t.runAsync(c.load);
  c.settings.language = 'zh-Hant';
  setLanguage('zh-Hant');
  if (on) (c.core as PhoneCore).s = CoreStatus.connected;
  await t.pumpWidget(VpnHubApp(controller: c, brightness: Brightness.light, intro: false));
  await settle(t);
  return c;
}

/// The clock and the map's dots never stop, so pumpAndSettle would not end.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final title = find.text('已受保護'), host = find.text('HKT'), off = find.text('斷開'), network = find.text('網絡');
  final bar = find.byType(GlassTabBar);

  void buttonsAboveBar(WidgetTester t) => expect(t.getRect(off).bottom, lessThan(t.getRect(find.byType(InkResponse).last).top + 60));

  testWidgets('the panel is pulled up for more and down for the map', (t) async {
    await home(t, const Size(400, 860));
    final medium = t.getTopLeft(title).dy, buttons = t.getTopLeft(off).dy;
    expect(host.hitTestable(), findsOneWidget);
    expect(network.hitTestable(), findsNothing);

    await t.fling(title, const Offset(0, -300), 1500);
    await settle(t);
    final large = t.getTopLeft(title).dy;
    expect(large, lessThan(medium - 150));
    expect(large, greaterThan(60)); // Clear of the two buttons at the top.
    expect(t.getTopLeft(off).dy, closeTo(buttons, 1)); // The buttons stay.
    expect(network.hitTestable(), findsOneWidget);

    // The list scrolls inside, and at its top pulls the panel down.
    await t.drag(network, const Offset(0, -200));
    await settle(t);
    expect(t.getTopLeft(title).dy, closeTo(large, 1));
    expect(host.hitTestable(), findsNothing);
    await t.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, 260));
    await settle(t);
    await t.fling(host.hitTestable(), const Offset(0, 150), 900);
    await settle(t);
    expect(t.getTopLeft(title).dy, greaterThan(large + 100));

    await t.fling(title, const Offset(0, 200), 1500);
    await settle(t);
    expect(t.getTopLeft(title).dy, greaterThan(medium + 40));
    expect(host.hitTestable(), findsNothing);
    expect(t.getTopLeft(off).dy, closeTo(buttons, 1));
    expect(off.hitTestable(), findsOneWidget);
    buttonsAboveBar(t);
    expect(bar, findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  for (final size in const [Size(320, 568), Size(360, 640), Size(700, 360), Size(412, 915)]) {
    testWidgets('nothing overflows at ${size.width.round()}x${size.height.round()}', (t) async {
      await home(t, size);
      expect(off.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
