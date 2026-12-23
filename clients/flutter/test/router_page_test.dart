import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/router_setup.dart';
import 'package:vpnhub/ui/router_wifi.dart';
import 'package:vpnhub/ui/settings_kit.dart';
import 'package:vpnhub/ui/theme.dart';

import 'native_bridge_test.dart' show FakeCore;
import 'router_demo.dart';

void main() {
  final log = <(String, Object?)>[];
  late AppController c;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    log.clear();
    c = AppController(core: FakeCore());
  });
  tearDown(() => RouterClient.fake = null);

  Future<void> show(WidgetTester t, Widget page) async {
    t.view
      ..physicalSize = const Size(360, 1600)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(Palette.light), home: page));
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, String row) async {
    await t.ensureVisible(find.text(row).first);
    await t.tap(find.text(row).first);
    await t.pumpAndSettle();
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('every page of a router opens', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    for (final (tab, rows) in [
      ('總覽', ['診斷網絡', 'Wi-Fi 二維碼', '通知']),
      ('一般', ['Wi-Fi', '訪客 Wi-Fi', '常用服務', '客廳電視', '細佬 Switch']),
      ('進階', ['寬頻', '端口開放', 'DDNS', '訂閱', '通知', '路由器密碼', '重設路由器']),
    ]) {
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
      for (final r in rows) {
        await open(t, r);
        expect(find.byType(BackButton), findsOneWidget, reason: r);
        expect(find.text('總覽'), findsNothing, reason: r);
        await t.pageBack();
        await t.pumpAndSettle();
      }
    }
    await leave(t);
  });

  testWidgets('Wi-Fi: one name for all bands, or each its own', (t) async {
    final answers = demoAnswers();
    fakeRouter(answers, log);
    await show(t, WifiPage(api: RouterClient(demoRouter)));
    expect(find.widgetWithText(FieldRow, '名稱'), findsOneWidget);
    expect(find.text('頻道'), findsNWidgets(2));
    await t.tap(find.text('所有頻段共用名稱'));
    await t.pumpAndSettle();
    final names = find.widgetWithText(FieldRow, '名稱');
    expect(names, findsNWidgets(2));
    await t.enterText(find.descendant(of: names.last, matching: find.byType(TextField)), 'Lok 5G');
    await t.tap(find.text('儲存'));
    await t.pumpAndSettle();
    await t.tap(find.text('更改'));
    await t.pumpAndSettle();
    final (op, body) = log.single;
    final radios = (body! as Map)['radios'] as List;
    expect(op, 'wifi');
    expect([for (final r in radios) (r['ssid'], r['channel'], r['htmode'])], [('Lok Home', '6', 'HE20'), ('Lok 5G', '36', 'HE160')]);
    await leave(t);
  });

  testWidgets('a paused device', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, RouterPage(controller: c, router: demoRouter, tab: 1));
    await open(t, '細佬 Switch');
    await open(t, '暫停上網');
    await t.tap(find.text('1 小時'));
    await t.pumpAndSettle();
    final (op, body) = log.single;
    expect((op, (body! as Map)['paused'], (body as Map)['minutes']), ('device_net', true, 60));
    await t.pump(const Duration(seconds: 2));
    await leave(t);
  });

  testWidgets('first-time setup', (t) async {
    fakeRouter(demoAnswers(setup: true), log);
    await show(t, RouterSetupPage(controller: c, router: demoRouter));
    Future<void> type(String label, String text) =>
        t.enterText(find.descendant(of: find.widgetWithText(FieldRow, label), matching: find.byType(TextField)), text);
    expect(find.text('連接寬頻'), findsOneWidget);
    await t.tap(find.text('略過'));
    await t.pumpAndSettle();
    await type('名稱', '屋企');
    await type('密碼', 'short');
    Future<void> next() async {
      await t.ensureVisible(find.text('下一步'));
      await t.tap(find.text('下一步'));
    }

    await next();
    await t.pumpAndSettle();
    expect(find.textContaining('8 至 63'), findsOneWidget);
    await type('密碼', 'long-enough');
    // A name for each band: the second one is still empty.
    await t.tap(find.text('所有頻段共用名稱'));
    await t.pumpAndSettle();
    await next();
    await t.pumpAndSettle();
    expect(find.text('請輸入 Wi-Fi 名稱'), findsOneWidget);
    Finder in5g(String label) => find.descendant(
      of: find.descendant(of: find.widgetWithText(Group, '5 GHz'), matching: find.widgetWithText(FieldRow, label)),
      matching: find.byType(TextField),
    );
    await t.enterText(in5g('名稱'), '屋企 5G');
    await t.enterText(in5g('密碼'), 'also-long-enough');
    await next();
    await t.pumpAndSettle();
    await type('路由器密碼', 'router-pw');
    await t.tap(find.text('下一步'));
    await t.pumpAndSettle();
    await t.tap(find.text('全局'));
    await t.tap(find.text('完成設定'));
    await t.pumpAndSettle();
    final (op, body) = log.single;
    final b = body! as Map;
    expect((op, b['password'], b['default_mode'], b['link']), ('setup_finish', 'router-pw', 'global', ''));
    expect(
      [for (final r in b['radios'] as List) (r['id'], r['enabled'], r['ssid'], r['key'], r['channel'], r['htmode'])],
      [('radio0', true, '屋企', 'long-enough', 'auto', 'HE20'), ('radio1', true, '屋企 5G', 'also-long-enough', 'auto', 'HE80')],
    );
    expect(find.text('設定完成'), findsOneWidget);
    await leave(t);
    // A search for the router that was under way.
    await t.pump(const Duration(seconds: 3));
  });

  test('Wi-Fi QR text', () {
    expect(wifiQrText('a;b"c', r'p\w:1', 'psk2'), r'WIFI:T:WPA;S:a\;b\"c;P:p\\w\:1;;');
    expect(wifiQrText('open', '', 'none', hidden: true), 'WIFI:T:nopass;S:open;H:true;;');
  });
}
