import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vpnhub/server_admin.dart';
import 'package:vpnhub/ui/manage_page.dart';

import 'native_bridge_test.dart' show controller;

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
}
