// Renders the state chip on the map, closed and grown into its card, with
// made-up data:
//
//   flutter test integration_test/status_shots_test.dart -d linux --dart-define=OUT=/tmp/shots
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/connection_info.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/i18n.dart';
import 'package:vpnhub/main.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/home_page.dart';
import 'package:vpnhub/ui/plat.dart';
import 'package:vpnhub/ui/status_card.dart';

import '../test/connection_info_test.dart' show PhoneCore;
import 'screenshots_test.dart' show chrome, screenshotMode;

const out = String.fromEnvironment('OUT', defaultValue: 'build/screenshots');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('state card', (t) async {
    Directory(out).createSync(recursive: true);
    Plat.override = Os.android;
    await t.runAsync(World.load);
    // The core's answer about speed.
    final core = await t.runAsync(() => HttpServer.bind('127.0.0.1', 9090));
    core!.listen((r) async {
      if (r.uri.path == '/traffic') {
        r.response.bufferOutput = false;
        for (var i = 0; i < 100; i++) {
          r.response.write('{"up":222208,"down":2411724}\n');
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        await r.response.close();
      } else {
        r.response.write('{}');
        await r.response.close();
      }
    });
    final key = GlobalKey();
    // PART picks some, to run a few at the same time; `readme` are the
    // pictures of the README.
    const part = String.fromEnvironment('PART');
    for (final (name, on, hop, mode, language, size) in [
      ('on', true, false, Brightness.light, 'yue', const Size(400, 860)),
      ('on-dark', true, true, Brightness.dark, 'en', const Size(400, 860)),
      ('off', false, false, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('hop', true, true, Brightness.light, 'yue', const Size(400, 860)),
      ('small', true, true, Brightness.light, 'zh-Hant', const Size(360, 640)),
      ('small-en', true, true, Brightness.light, 'en', const Size(360, 640)),
      ('wide', true, true, Brightness.light, 'en', const Size(1180, 820)),
      ('fold', true, true, Brightness.light, 'zh-Hans', const Size(840, 900)),
      ('restricted', false, false, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('restricted-yue', false, true, Brightness.dark, 'yue', const Size(360, 640)),
      ('update-new', false, false, Brightness.light, 'yue', const Size(400, 860)),
      ('update-old', false, false, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('update-en', false, false, Brightness.light, 'en', const Size(1180, 820)),
      ('readme-dark', true, true, Brightness.dark, 'zh-Hant', const Size(400, 860)),
      ('readme', true, true, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('readme-paused', false, false, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('readme-router', false, false, Brightness.light, 'zh-Hant', const Size(400, 860)),
      ('readme-outer', true, false, Brightness.light, 'zh-Hant', const Size(411, 923)),
      ('readme-landscape', true, true, Brightness.light, 'zh-Hant', const Size(923, 822)),
      ('readme-fold', true, true, Brightness.light, 'zh-Hant', const Size(840, 900)),
    ]) {
      final readme = name.startsWith('readme');
      if (part.isEmpty ? readme : !RegExp('^($part)\$').hasMatch(name)) continue;
      SharedPreferences.setMockInitialValues({});
      final c = AppController(core: PhoneCore('android'))
        ..locate = false
        ..profiles.add(
          Profile(
            id: 'a',
            name: 'HKT',
            subUrl: 'https://203.0.113.10:8443/s/x',
            location: const Spot(country: 'HK', colo: 'HKG'),
            nodes: [
              NodeInfo(tag: 'hy2', proto: 'hysteria2', host: '203.0.113.10', port: 20000),
              if (readme) NodeInfo(tag: 'vless', proto: 'vless', host: '203.0.113.10', port: 443),
              if (readme) NodeInfo(tag: 'tuic', proto: 'tuic', host: '203.0.113.10', port: 21000),
            ],
            hopEnabled: hop,
            hopExit: hop ? HopExit.fromJson({'id': 'kr', 'provider': 'NordVPN', 'label': '首爾', 'country': 'KR', 'city': 'Seoul', 'ready': true}) : null,
          ),
        )
        ..activeId = 'a';
      await t.runAsync(c.load);
      c
        ..me = const Spot(country: 'TH', colo: 'BKK')
        ..settings.language = language;
      setLanguage(language);
      if (name.startsWith('restricted') || name.startsWith('update')) {
        c.active!.nodes = [
          for (final (i, x) in const ['wireguard', 'vless-reality', 'vmess-ws', 'hysteria2', 'openvpn', 'shadowsocks'].indexed)
            NodeInfo(tag: x, proto: x, host: '203.0.113.10', port: 20000 + i),
        ];
      }
      if (name.startsWith('restricted')) c.me = const Spot(country: 'CN', colo: 'HKG');
      if (name.startsWith('update')) {
        c.version = '3.6.1';
        c.active!
          ..appLatest = '3.7.0'
          ..appMin = name == 'update-new' ? null : '3.7.0'
          ..appUrl = 'https://github.com/icebays/vpn-hub/releases';
      }
      if (on) {
        (c.core as PhoneCore).s = CoreStatus.connected;
        c.selectedNode = 'hy2';
        c.connectedSince = DateTime.now().subtract(const Duration(minutes: 47));
      }
      c
        ..locate = true
        ..watch = ConnectionWatch(
          c,
          trace: ({int? proxyPort}) async => proxyPort == null
              ? const Spot(country: 'TH', ip: '198.51.100.24')
              : hop
              ? const Spot(country: 'KR', ip: '2001:db8:4a1c:77f0:9b2e:11ff:fe23:1056')
              : const Spot(country: 'HK', ip: '203.0.113.10'),
          direct: () async => null,
          interfaces: () async => [('wlan0', '192.168.1.20')],
        );
      screenshotMode = mode;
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
                  child: chrome(Os.android, size, VpnHubApp(key: UniqueKey(), controller: c, brightness: mode, intro: false)),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 120));
        }
      }

      Future<void> shot(String n) async {
        for (var i = 0; i < 3; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
          await t.pump(const Duration(milliseconds: 700));
        }
        await t.runAsync(() async {
          final img = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$out/status-$n.png').writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      if (name == 'readme-paused') c.pausedUntil = DateTime(2026, 1, 1, 10, 11);
      if (name == 'readme-router') {
        // The scan has found no router by now; say that it did.
        await shot('$name-closed');
        c
          ..lanRouter = RouterInfo(id: 'r1', name: '客廳', host: '192.168.1.1')
          ..autoPaused = true
          ..message = null;
        c.saveSettings().ignore();
      }
      await shot('$name-closed');
      if (name.startsWith('restricted') || name.startsWith('update')) {
        if (name == 'restricted') {
          unawaited(showLinePicker(t.element(find.text(tr('主機')).first), c));
          await settle();
          await shot('$name-lines');
        }
        c.dispose();
        continue;
      }
      if (const ['readme-paused', 'readme-router', 'readme-outer'].contains(name)) continue;
      final icon = find.descendant(of: find.byType(StatusCard), matching: find.byType(InkWell)).first;
      await t.tap(icon);
      await shot('$name-open');
      expect(find.text('192.168.1.20'), findsOneWidget);
      expect(find.descendant(of: find.byType(StatusCard), matching: find.text(tr('多跳'))), hop ? findsOneWidget : findsNothing);
      // A touch elsewhere on the map closes it.
      await t.tapAt(t.getTopRight(find.descendant(of: find.byType(StatusCard), matching: find.byType(AnimatedContainer)).first) + const Offset(8, 60));
      await settle();
      expect(find.text('192.168.1.20'), findsNothing);
      // The panel, pulled up and down.
      if (size.width < 720) {
        await t.fling(find.text(tr(on ? '已受保護' : '未受保護')).first, const Offset(0, -300), 1500);
        await settle();
        await shot('$name-large');
        await t.fling(find.text(tr(on ? '已受保護' : '未受保護')).first, const Offset(0, 500), 3000);
        await settle();
        await shot('$name-small');
      }
    }
    unawaited(core.close(force: true));
  });
}
