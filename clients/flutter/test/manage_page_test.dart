import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/server_admin.dart';
import 'package:vpnhub/ui/manage_page.dart';

import 'native_bridge_test.dart' show FakeCore, controller;

/// A server whose certificate request takes one look to finish.
class _Hub extends AppController {
  _Hub(this.tls) : super(core: FakeCore());
  Map<String, dynamic> tls;
  final sent = <String>[];
  Map<String, dynamic>? asked;

  @override
  Future<Object?> serverCall(AdminServer s, String method, String path, [Object? body]) async {
    sent.add('$method $path');
    final a = {...tls['acme'] as Map<String, dynamic>};
    if (method == 'POST') {
      asked = body as Map<String, dynamic>;
      return tls = {
        ...tls,
        'acme': {...a, 'busy': true, 'step': '正在加入 DNS 驗證記錄'},
      };
    }
    final now = tls;
    if (a['busy'] == true) {
      tls = {
        'mode': 'file',
        'cert': {
          'names': ['vpn.example.com'],
          'not_after': '2099-03-24T00:00:00Z',
        },
        'acme': {...a, 'busy': false, 'step': '', 'auto': true, 'method': 'dns', 'provider': 'aliyun'},
      };
      return tls;
    }
    return now;
  }
}

void main() {
  testWidgets('管理 lists servers and says no router is paired', (tester) async {
    final c = controller()
      ..servers.add(AdminServer(id: 's1', name: '香港 HKT', url: 'https://203.0.113.10:8443/k3v9', username: 'admin', token: 't'))
      ..servers.add(AdminServer(id: 's2', name: '東京', url: 'https://198.51.100.7:8443/x', username: 'admin', token: ''));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ManagePage(controller: c)),
      ),
    );
    expect(find.text('香港 HKT'), findsOneWidget);
    expect(find.text('admin · 203.0.113.10'), findsOneWidget);
    expect(find.text('登入已過期，按這裏重新登入'), findsOneWidget);
    expect(find.text('新增伺服器'), findsOneWidget);
    expect(find.text('未有配對路由器'), findsOneWidget);

    await tester.tap(find.text('新增伺服器'));
    await tester.pumpAndSettle();
    expect(find.text('面板網址'), findsOneWidget);
  });

  testWidgets('a certificate is requested and watched until it is in use', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    addTearDown(tester.view.reset);
    final c = _Hub({
      'mode': 'self-signed',
      'acme': {
        'auto': false,
        'busy': false,
        'domain': 'vpn.example.com',
        'ddns_provider': 'cloudflare',
        'providers': ['cloudflare', 'dnspod', 'aliyun', 'duckdns'],
      },
    });
    final s = AdminServer(id: 's1', name: 'x', url: 'https://203.0.113.10:8443/x', username: 'admin', token: 't');
    await tester.pumpWidget(
      MaterialApp(
        home: CertificatePage(controller: c, server: s),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('自簽證書'), findsOneWidget);
    expect(find.text('用 DDNS 的 Cloudflare 帳戶'), findsOneWidget); // offered first
    await tester.tap(find.text('驗證方法'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('阿里雲').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), ' LTAI ');
    await tester.enterText(find.byType(TextField).at(2), 'secret');
    await tester.tap(find.text('申請證書'));
    await tester.pump();
    await tester.pump();
    expect(c.asked, {'domain': 'vpn.example.com', 'method': 'dns', 'provider': 'aliyun', 'token': '', 'username': 'LTAI', 'password': 'secret'});
    expect(find.text('正在加入 DNS 驗證記錄'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text("Let's Encrypt"), findsOneWidget);
    expect(find.text('2099-03-24'), findsOneWidget);
    expect(find.text('重新申請'), findsOneWidget);
    expect(find.text('改回自簽證書'), findsOneWidget);
    // Nothing to watch any more.
    final n = c.sent.length;
    await tester.pump(const Duration(seconds: 10));
    expect(c.sent.length, n);
  });

  testWidgets('any newer server version can be picked', (tester) async {
    tester.view
      ..physicalSize = const Size(420, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _Updates();
    final s = AdminServer(id: 's1', name: 'x', url: 'https://203.0.113.10:8443/x', username: 'admin', token: 't');
    await tester.pumpWidget(
      MaterialApp(
        home: ServerPage(controller: c, server: s),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('在維護時段更新'), findsOneWidget);
    await tester.tap(find.text('v3.7.0（最新）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('v3.6.3').last);
    await tester.pumpAndSettle();
    // A fix has no night to wait for.
    expect(find.text('在維護時段更新'), findsNothing);
    await tester.tap(find.text('立即更新'));
    await tester.pumpAndSettle();
    expect(find.text('現在更新伺服器到 v3.6.3？'), findsOneWidget);
    await tester.tap(find.text('立即更新').last);
    await tester.pumpAndSettle();
    expect(c.applied, {'when': 'now', 'version': 'v3.6.3'});
    expect(find.text('正在下載並安裝 v3.6.3…'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}

class _Updates extends AppController {
  _Updates() : super(core: FakeCore());
  Object? applied;

  @override
  Future<Object?> serverCall(AdminServer s, String method, String path, [Object? body]) async {
    final update = <String, dynamic>{
      'current': 'v3.6.2',
      'latest': 'v3.7.0',
      'kind': 'major',
      'state': 'idle',
      'can_apply': true,
      'versions': [
        <String, dynamic>{'tag': 'v3.7.0', 'kind': 'major', 'url': 'https://example.com/370'},
        <String, dynamic>{'tag': 'v3.6.3', 'kind': 'hotfix', 'url': 'https://example.com/363'},
      ],
    };
    switch (path) {
      case '/api/update':
        return update;
      case '/api/update/apply':
        applied = body;
        return {...update, 'state': 'installing', 'target': (body! as Map)['version']};
      case '/api/users':
        return <Map<String, dynamic>>[];
      default:
        return <String, dynamic>{};
    }
  }
}
