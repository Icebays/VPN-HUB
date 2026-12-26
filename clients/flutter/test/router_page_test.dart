import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/core/device_kind.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/router_more.dart';
import 'package:vpnhub/ui/router_net.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/router_setup.dart';
import 'package:vpnhub/ui/router_vpn.dart';
import 'package:vpnhub/ui/router_wifi.dart';
import 'package:vpnhub/ui/settings_kit.dart';
import 'package:vpnhub/ui/theme.dart';

import 'native_bridge_test.dart' show FakeCore;
import 'router_demo.dart';

void main() {
  final log = <(String, Object?)>[];
  late AppController c;

  // Outside the tests' own clock, in which it would never finish.
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    return World.load();
  });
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
      ('總覽', ['Wi-Fi 二維碼', '通知', '主機']),
      ('一般', ['Wi-Fi', '訪客 Wi-Fi', '常用服務', '客廳電視', '細佬 Switch']),
      ('進階', ['寬頻', '內網', '端口開放', 'DDNS', '靜態路由', '時間和定時重啟', '系統日誌', '這部路由器的 VPN', '通知', '路由器密碼', '重設路由器']),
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

  testWidgets('the map: devices, router, internet', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    expect(find.text('4 部在線'), findsOneWidget);
    await open(t, '互聯網');
    expect(find.text('203.0.113.24'), findsOneWidget);
    await open(t, '診斷網絡');
    await t.pageBack();
    await t.pumpAndSettle();
    await open(t, '裝置');
    // Around the router, one offline too; pressing one opens it.
    await open(t, '客廳電視');
    expect(find.text('上網方式'), findsOneWidget);
    await leave(t);
  });

  testWidgets('without a VPN there is one way to add it, and nothing else about it', (t) async {
    fakeRouter(demoAnswers(vpn: ''), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    expect(find.text('加入 VPN'), findsOneWidget);
    for (final x in ['線路', '主機', '狀態']) {
      expect(find.text(x), findsNothing, reason: x);
    }
    await open(t, '一般');
    for (final x in ['線路', '網域規則', '常用服務', '多跳出口', '新裝置', '分流', '全局']) {
      expect(find.text(x), findsNothing, reason: x);
    }
    await open(t, '客廳電視');
    expect(find.text('上網方式'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await open(t, '進階');
    expect(find.text('國內網站直連'), findsNothing);
    await leave(t);
  });

  testWidgets('client or server: one at a time', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    await open(t, '進階');
    await open(t, '這部路由器用作');
    expect(find.text('更改'), findsNothing);
    await open(t, '伺服器');
    await t.tap(find.text('更改'));
    await t.pumpAndSettle();
    expect(find.text('管理密碼最少 8 個字'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'a password');
    await t.tap(find.text('更改'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('更改')));
    await t.pumpAndSettle();
    expect(log.last.$1, 'mode');
    expect(log.last.$2, {'mode': 'server', 'host': 'home.example.com', 'password': 'a password'});
    expect(find.text('這部路由器現在是伺服器'), findsOneWidget);
    await leave(t);

    // A server: its own card, nothing about a VPN; back to a client.
    log.clear();
    fakeRouter(demoAnswers(vpn: '', mode: 'server'), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    for (final x in ['home.example.com', '管理面板', '運行中']) {
      expect(find.text(x), findsOneWidget, reason: x);
    }
    expect(find.text('加入 VPN'), findsNothing);
    await open(t, '進階');
    await open(t, '這部路由器用作');
    await open(t, '客戶端');
    expect(find.byType(TextField), findsNothing);
    await t.tap(find.text('更改'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('更改')));
    await t.pumpAndSettle();
    expect(log.last.$2, {'mode': 'client'});
    await leave(t);
  });

  testWidgets('a VPN of its own: added, moved to another place, used, removed', (t) async {
    fakeRouter(demoAnswers(vpn: 'own', region: 'HK'), log);
    await show(t, RouterPage(controller: c, router: demoRouter));
    Future<void> tried() async {
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
    }

    await open(t, '地點');
    await open(t, '香港');
    await tried();
    expect(
      jsonEncode([log.last.$1, log.last.$2]),
      jsonEncode([
        'vpn',
        {'id': 's1', 'place': 'hk-hkg.example'},
      ]),
    );
    await open(t, 'Surfshark');
    await open(t, 'VPN-HUB');
    await tried();
    expect(
      jsonEncode([log.last.$1, log.last.$2]),
      jsonEncode([
        'vpn',
        {'use': 'hub'},
      ]),
    );
    await open(t, '加入 VPN');
    await open(t, 'Surfshark');
    await open(t, '加入');
    expect(find.text('請貼上私鑰'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'KEY=');
    // Where to go out is picked before there is a VPN.
    await open(t, '地點');
    await t.enterText(find.byType(TextField), 'tokyo');
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Tokyo').last);
    await t.pumpAndSettle();
    expect(find.textContaining('Tokyo'), findsOneWidget);
    await open(t, '加入');
    await tried();
    expect(
      jsonEncode([log.last.$1, log.last.$2]),
      jsonEncode([
        'vpn',
        {
          'add': {'kind': 'surfshark', 'text': 'KEY=', 'name': '', 'place': 'jp-tok.example'},
        },
      ]),
    );
    await t.tap(find.byIcon(Icons.more_vert).last);
    await t.pumpAndSettle();
    await open(t, '移除');
    await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('移除')));
    await t.pumpAndSettle();
    expect(
      jsonEncode([log.last.$1, log.last.$2]),
      jsonEncode([
        'vpn',
        {'remove': 'w1'},
      ]),
    );
    await t.pageBack();
    await t.pumpAndSettle();
    // Outside China the switch for its sites is off and stays off.
    await open(t, '進階');
    expect(find.text('你不處於中國境內'), findsOneWidget);
    final n = log.length;
    await open(t, '國內網站直連');
    expect(log.length, n);
    expect(find.text('自動回報封鎖'), findsNothing);
    await leave(t);
  });

  testWidgets('an OpenVPN file that wants a login', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, AddVpnPage(controller: c, api: RouterClient(demoRouter)));
    await open(t, 'WireGuard 或 OpenVPN 檔案');
    await t.enterText(find.byType(TextField).first, 'client\nremote a.example 1194\nauth-user-pass\n');
    await t.pumpAndSettle();
    await t.enterText(find.descendant(of: find.widgetWithText(FieldRow, '用戶名'), matching: find.byType(TextField)), 'me');
    await open(t, '加入');
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect((log.last.$2! as Map)['add']['username'], 'me');
    await leave(t);
  });

  test('what a device is', () {
    for (final (name, mac, kind) in [
      ('媽媽 iPhone', '02:00:00:00:00:01', 'phone'),
      ('客廳電視', '02:00:00:00:00:02', 'tv'),
      ('NAS', '00:00:00:00:00:01', 'nas'),
      ('', 'b8:27:eb:00:00:01', 'computer'),
      ('', '02:00:00:00:00:01', 'phone'),
      ('x', '00:00:00:00:00:01', 'other'),
    ]) {
      expect(deviceKind(name, mac), kind, reason: name);
    }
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

  List<String> sent() => [for (final (op, body) in log) '$op ${jsonEncode(body)}'];

  testWidgets('the router moves to another address, and the app with it', (t) async {
    final r = PairedRouter(id: 'r9', name: 'R', host: '192.168.1.1', token: 't', pin: 'ab');
    final answers = demoAnswers();
    answers['lan_net'] = {
      ...answers['lan_net']! as Map<String, Object?>,
      'pending': {'id': 'x', 'seconds': 300},
    };
    fakeRouter(answers, log);
    await show(t, LanPage(api: c.routerClient(r), devices: const []));
    await t.enterText(find.widgetWithText(TextField, '192.168.1.1'), '192.168.8.1');
    // The answer holds the address the router moves to.
    answers['lan_net'] = {...answers['lan_net']! as Map<String, Object?>, 'ip': '192.168.8.1'};
    fakeRouter(answers, log);
    await open(t, '儲存');
    await open(t, '更改');
    expect(sent().where((e) => e.startsWith('lan_net')).last, 'lan_net {"ip":"192.168.8.1","netmask":"255.255.255.0"}');
    expect(r.host, '192.168.8.1');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(sent().any((e) => e.startsWith('confirm')), isTrue);
    expect(find.text('內網 IP 已改為 192.168.8.1'), findsOneWidget);
    await leave(t);
  });

  testWidgets('DMZ asks first; DHCP sends only what changed', (t) async {
    fakeRouter(demoAnswers(), log);
    await show(t, LanPage(api: c.routerClient(demoRouter), devices: const []));
    await t.enterText(find.widgetWithText(TextField, '192.168.1.249'), '192.168.1.200');
    await open(t, '儲存');
    expect(sent().where((e) => e.startsWith('lan_net')).last, 'lan_net {"dhcp":{"end":"192.168.1.200"}}');
    await leave(t);
    await show(
      t,
      PortsPage(
        api: c.routerClient(demoRouter),
        devices: [LanDevice(mac: '02:00:00:00:00:05', ip: '192.168.1.10', name: 'NAS')],
      ),
    );
    expect(find.text('UDP 3074'), findsOneWidget);
    await open(t, '關閉');
    await open(t, 'NAS  192.168.1.10');
    expect(sent().any((e) => e.startsWith('dmz')), isFalse);
    await t.tap(find.widgetWithText(TextButton, '開啟'));
    await t.pumpAndSettle();
    expect(sent().where((e) => e.startsWith('dmz')).last, contains('"ip":"192.168.1.10","mac":"02:00:00:00:00:05"'));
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
