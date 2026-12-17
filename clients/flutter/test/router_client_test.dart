import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/router_client.dart';

/// Pair-link parsing always runs; the live part runs against a real router
/// when `VPNHUB_ROUTER` (LAN IP) and `VPNHUB_ROUTER_PASS` are set.
void main() {
  test('pair link', () {
    final l = RouterPairLink.parse('vpnhub://router?h=192.168.8.1&id=ab12&c=ff00&n=Home%20AP')!;
    expect((l.host, l.id, l.code, l.name), ('192.168.8.1', 'ab12', 'ff00', 'Home AP'));
    expect(RouterPairLink.parse('vpnhub://import?url=x'), isNull);
    expect(RouterPairLink.parse('vpnhub://router?id=1'), isNull);
  });

  final host = Platform.environment['VPNHUB_ROUTER'];
  final pass = Platform.environment['VPNHUB_ROUTER_PASS'];
  test('live router', () async {
    final hello = await RouterClient.hello(host!);
    expect(hello, isNotNull);
    await expectLater(RouterClient.pair(host, password: 'wrong-$pass', device: 'test'), throwsA(isA<RouterException>()));
    final r = await RouterClient.pair(host, password: pass, device: 'flutter test');
    expect(r.token.length, 48);
    final api = RouterClient(r);
    final s = await api.status();
    expect(s['router_id'], hello!.id);
    await api.settings({'preference': 'speed'});
    expect((await api.status())['preference'], 'speed');
    expect((await RouterClient.hello(host, token: r.token))!.paired, isTrue);
    await api.unpair();
    await expectLater(api.status(), throwsA(isA<RouterException>()));
  }, skip: host == null || pass == null);
}
