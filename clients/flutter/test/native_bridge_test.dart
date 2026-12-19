import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/vpn_core.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/native_bridge.dart';

class FakeCore implements VpnCore {
  CoreStatus s = CoreStatus.stopped;
  final _c = StreamController<CoreStatus>.broadcast();
  @override
  String get platform => 'ios';
  @override
  String profileMode(AppSettings s) => 'tun';
  @override
  CoreStatus get status => s;
  @override
  String? get lastError => null;
  @override
  Stream<CoreStatus> get statusStream => _c.stream;
  @override
  Future<void> start(String configJson) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> pause({DateTime? until, List<String> routerHosts = const []}) async {}
}

AppController controller() {
  final c = AppController(core: FakeCore())
    ..locate = false
    ..profiles.add(
      Profile(
        id: 'a',
        name: '香港',
        subUrl: 'https://203.0.113.10:8443/s/x',
        certSha256: 'ab',
        location: const Spot(country: 'HK', colo: 'HKG'),
        nodes: [NodeInfo(tag: 'hy2', proto: 'hysteria2', host: '203.0.113.10', port: 20000, hopEnd: 21000)],
      ),
    )
    ..activeId = 'a';
  c.delays['hy2'] = null;
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the snapshot is plain JSON with what the native screens show', () {
    final j = jsonDecode(jsonEncode(nativeSnapshot(controller()))) as Map<String, dynamic>;
    expect(j['status'], 'stopped');
    expect(j['activeId'], 'a');
    final p = (j['profiles'] as List).single as Map<String, dynamic>;
    expect(p['host'], '203.0.113.10');
    expect(p['pinned'], true);
    final n = (p['nodes'] as List).single as Map<String, dynamic>;
    expect(n['label'], 'Hysteria2');
    expect(n['portLabel'], '20000-21000');
    expect(n['network'], 'udp');
    expect(j['delays'], {'hy2': -1});
    expect(j['settings']['selection'], 'smart');
  });

  testWidgets('actions arrive over the channel', (t) async {
    SharedPreferences.setMockInitialValues({});
    final c = controller();
    final bridge = NativeBridge(c)..start();
    const codec = StandardMethodCodec();
    Future<Object?> call(String m, [Object? args]) async {
      final reply = Completer<ByteData?>();
      await t.binding.defaultBinaryMessenger.handlePlatformMessage('vpnhub/app', codec.encodeMethodCall(MethodCall(m, args)), reply.complete);
      final r = await reply.future;
      return r == null ? null : codec.decodeEnvelope(r);
    }

    await call('setSettings', {
      'values': {'preference': 'stealth', 'bypass_cn': false},
    });
    expect(c.settings.preference, Preference.stealth);
    expect(c.settings.bypassCN, false);

    final state = await call('state') as Map;
    expect(state['activeId'], 'a');

    await expectLater(call('selectProfile', {'id': 'nope'}), throwsA(isA<PlatformException>().having((e) => e.message, 'message', '找不到這個訂閱')));
    expect(bridge.snapshot()['message'], isNull);
  });
}
