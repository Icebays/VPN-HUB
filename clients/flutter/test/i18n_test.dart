import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/i18n.dart';
import 'package:vpnhub/router_client.dart';
import 'package:vpnhub/ui/localizations.dart';
import 'package:vpnhub/ui/manage_page.dart';
import 'package:vpnhub/ui/router_more.dart';
import 'package:vpnhub/ui/router_net.dart';
import 'package:vpnhub/ui/router_page.dart';
import 'package:vpnhub/ui/router_setup.dart';
import 'package:vpnhub/ui/router_wifi.dart';
import 'package:vpnhub/ui/settings_page.dart';
import 'package:vpnhub/ui/theme.dart';

import 'native_bridge_test.dart' show FakeCore;
import 'router_demo.dart';

final _han = RegExp('[\u3400-\u9fff]');

/// Names people gave, and the languages' own names.
const _names = ['NAS 網頁', '客廳電視', '客廳', '媽媽', '細佬', '爸爸', '掃地', '繁體中文', '简体中文', '廣東話'];

void main() {
  tearDown(() {
    setLanguage('zh-Hant');
    RouterClient.fake = null;
  });

  test('the best language for the system', () {
    Lang of(List<Locale> l) => Lang.forSystem(l);
    const zh = Locale('zh');
    expect(of([const Locale('yue', 'HK')]), Lang.yue);
    expect(of([const Locale('zh', 'HK')]), Lang.zhHant);
    expect(of([const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')]), Lang.zhHant);
    expect(of([const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans', countryCode: 'HK')]), Lang.zhHans);
    expect(of([zh]), Lang.zhHans);
    expect(of([const Locale('ja'), const Locale('zh', 'TW')]), Lang.zhHant);
    expect(of([const Locale('fr')]), Lang.en);
  });

  test('values, and texts made elsewhere', () {
    setLanguage('en');
    expect(tr('{} 位用戶，{} 位在線', [5, 2]), '5 users, 2 online');
    expect(trAny('路由器「客廳」'), 'Router “客廳”');
    expect(trAny('端口 443 已經有規則「電視」'), 'Port 443 already has the rule “電視”');
    expect(trAny('路由器未連上寬頻，已還原舊訂閱'), 'The router has no broadband yet. The old subscription is back.');
    expect(trAny('媽媽 iPhone'), '媽媽 iPhone');
    setLanguage('yue');
    expect(tr('中南美洲'), '中南美洲');
    expect(trAny('Wi-Fi「Lok」已啟用'), 'Wi-Fi「Lok」開咗');
    setLanguage('zh-Hans');
    expect(tr('二維碼'), '二維碼', reason: 'not a text of the app');
    expect(tr('重新啟動路由器'), '重启路由器');
  });

  for (final l in Lang.values) {
    testWidgets('every page fits in ${l.label}', (t) async {
      SharedPreferences.setMockInitialValues({});
      setLanguage(l.code);
      final c = AppController(core: FakeCore())..settings.language = l.code;
      final api = RouterClient(demoRouter);
      t.view
        ..physicalSize = const Size(360, 1800)
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      for (final (name, setup, page) in <(String, bool, Widget)>[
        ('overview', false, RouterPage(key: const ValueKey(0), controller: c, router: demoRouter, tab: 0)),
        ('general', false, RouterPage(key: const ValueKey(1), controller: c, router: demoRouter, tab: 1)),
        ('advanced', false, RouterPage(key: const ValueKey(2), controller: c, router: demoRouter, tab: 2)),
        ('wifi', false, WifiPage(api: api)),
        ('guest', false, GuestPage(api: api)),
        ('qr', false, WifiQrPage(api: api)),
        ('wan', false, WanPage(api: api)),
        ('services', false, ServicesPage(api: api, multiHop: true)),
        ('ports', false, PortsPage(api: api, devices: const [])),
        ('ddns', false, DdnsPage(api: api)),
        ('lan', false, LanPage(api: api, devices: const [])),
        ('routes', false, RoutesPage(api: api)),
        ('clock', false, ClockPage(api: api)),
        ('notices', false, NoticesPage(api: api)),
        ('diagnose', false, DiagnosePage(api: api)),
        ('reset', false, ResetPage(controller: c, router: demoRouter)),
        ('setup', true, RouterSetupPage(controller: c, router: demoRouter)),
        ('manage', false, ManagePage(controller: c)),
        ('settings', false, SettingsPage(controller: c)),
      ]) {
        fakeRouter(demoAnswers(setup: setup));
        await t.pumpWidget(
          MaterialApp(
            key: ValueKey(name),
            theme: buildTheme(Palette.light),
            locale: l.locale,
            supportedLocales: [for (final x in Lang.values) x.locale],
            localizationsDelegates: appLocalizations,
            home: Scaffold(body: page),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(t.takeException(), isNull, reason: name);
        final texts = [for (final w in t.widgetList<RichText>(find.byType(RichText))) w.text.toPlainText()];
        expect(texts, isNotEmpty);
        if (l == Lang.en) {
          final left = {
            for (final s in texts)
              if (_han.hasMatch(_names.fold(s, (v, n) => v.replaceAll(n, '')))) s,
          };
          expect(left, isEmpty, reason: '$name still has Chinese');
        }
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
