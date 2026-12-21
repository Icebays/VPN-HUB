import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/vpn_core.dart';
import 'package:vpnhub/models.dart';

class CountingCore implements VpnCore {
  CoreStatus s = CoreStatus.stopped;
  int starts = 0;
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
  Future<void> start(String configJson) async => starts++;
  @override
  Future<void> stop() async {}
  @override
  Future<void> pause({DateTime? until, List<String> routerHosts = const []}) async {}
}

const _cfg = {
  'outbounds': [
    {
      'type': 'selector',
      'tag': 'proxy',
      'outbounds': ['auto', 'VLESS-Reality', 'Hysteria2 20443', 'Shadowsocks', 'direct'],
      'default': 'auto',
    },
  ],
};

Profile _profile() => Profile(
  id: 'a',
  name: 'hk',
  subUrl: 'https://203.0.113.10/s/x',
  nodes: [
    NodeInfo(tag: 'VLESS-Reality', proto: 'vless-reality', host: 'h', port: 10443),
    NodeInfo(tag: 'Hysteria2 20443', proto: 'hysteria2', host: 'h', port: 20443),
    NodeInfo(tag: 'Shadowsocks', proto: 'shadowsocks', host: 'h', port: 18388),
  ],
);

String? _default(String cfg) => ((jsonDecode(cfg) as Map)['outbounds'] as List).first['default'] as String?;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  AppController make(CountingCore core) => AppController(core: core)
    ..locate = false
    ..profiles.add(_profile())
    ..activeId = 'a';

  test('the line picked is where the core starts, not VLESS-Reality', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Shadowsocks'
      ..settings.nodeProto = 'shadowsocks';
    expect(_default(c.withNode(jsonEncode(_cfg), c.active!)), 'Shadowsocks');
  });

  test('a rotation renamed the line: the same protocol is used', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Hysteria2 30000'
      ..settings.nodeProto = 'hysteria2';
    expect(_default(c.withNode(jsonEncode(_cfg), c.active!)), 'Hysteria2 20443');
  });

  test('auto and smart start on auto', () {
    final c = make(CountingCore())..settings.selection = SelectionMode.auto;
    expect(_default(c.withNode(jsonEncode(_cfg), c.active!)), 'auto');
    c.settings.selection = SelectionMode.smart;
    expect(_default(c.withNode(jsonEncode(_cfg), c.active!)), 'auto');
  });

  test('picking a line before connecting is kept for the connection', () async {
    final core = CountingCore();
    final c = make(core);
    await c.selectNode('Shadowsocks');
    expect(c.settings.selection, SelectionMode.manual);
    expect(c.settings.node, 'Shadowsocks');
    expect(c.settings.nodeProto, 'shadowsocks');
    expect(c.selectedNode, 'Shadowsocks');
    expect(core.starts, 0, reason: 'not connected: nothing starts');
    final saved = AppSettings.fromJson(c.settings.toJson());
    expect(saved.node, 'Shadowsocks');
    expect(saved.nodeProto, 'shadowsocks');
  });
}
