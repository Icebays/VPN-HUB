// End-to-end test of the client against a running hub (desktop):
//
//   flutter test integration_test -d linux \
//     --dart-define=VPNHUB_LINK='vpnhub://import?...' \
//     --dart-define=TEST_URL=http://example.com/ [--dart-define=BYPASS_CN=false]
//
// Imports the profile, connects (proxy mode), sends traffic through every
// node and disconnects.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/models.dart';

const link = String.fromEnvironment('VPNHUB_LINK');
const target = String.fromEnvironment('TEST_URL', defaultValue: 'http://www.gstatic.com/generate_204');

Future<bool> fetchViaProxy(int port) async {
  final c = HttpClient()
    ..findProxy = ((_) => 'PROXY 127.0.0.1:$port')
    ..connectionTimeout = const Duration(seconds: 8);
  try {
    final resp = await (await c.getUrl(Uri.parse(target))).close().timeout(const Duration(seconds: 10));
    await resp.drain<void>();
    return resp.statusCode < 400;
  } catch (_) {
    return false;
  } finally {
    c.close(force: true);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('import, connect, traffic through each node, disconnect', (tester) async {
    if (link.isEmpty) {
      markTestSkipped('pass --dart-define=VPNHUB_LINK=vpnhub://import?...');
      return;
    }
    SharedPreferences.setMockInitialValues({});
    final c = AppController();
    await c.load();
    c.settings.autoReport = false;
    c.settings.bypassCN = const bool.fromEnvironment('BYPASS_CN', defaultValue: true); // needs GitHub

    final profile = await c.importLink(link);
    expect(profile.nodes, isNotEmpty, reason: 'hub /info returned no nodes');

    await c.connect();
    expect(c.message, isNull);
    expect(c.status, CoreStatus.connected, reason: c.core.lastError ?? '');
    expect(await fetchViaProxy(c.settings.mixedPort), isTrue, reason: 'traffic via auto');

    final results = <String, bool>{};
    for (final n in profile.nodes) {
      await c.selectNode(n.tag);
      expect(c.selectedNode, n.tag, reason: c.message ?? '');
      results['${n.proto}:${n.portLabel}'] = await fetchViaProxy(c.settings.mixedPort);
    }
    // ignore: avoid_print
    print('per-node results: $results');
    expect(results.values.where((ok) => ok).length, greaterThanOrEqualTo(3));

    await c.disconnect();
    expect(c.status, CoreStatus.stopped);
  });
}
