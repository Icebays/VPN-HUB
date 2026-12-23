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

Map _out(String cfg, String tag) => ((jsonDecode(cfg) as Map)['outbounds'] as List).firstWhere((o) => o['tag'] == tag) as Map;
String? _default(String cfg) => _out(cfg, 'proxy')['default'] as String?;
List _pick(String cfg) => _out(cfg, 'pick')['outbounds'] as List;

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
    final cfg = c.withNode(jsonEncode(_cfg), c.active!);
    expect(_default(cfg), 'pick');
    expect(_pick(cfg).first, 'Shadowsocks');
  });

  test('the line picked has the others behind it, never a way around the VPN', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Shadowsocks'
      ..settings.nodeProto = 'shadowsocks';
    final cfg = c.withNode(jsonEncode(_cfg), c.active!);
    expect(_pick(cfg), ['Shadowsocks', 'VLESS-Reality', 'Hysteria2 20443']);
    expect(_out(cfg, 'pick')['type'], 'urltest');
    expect(_out(cfg, 'proxy')['outbounds'], contains('pick'));
    expect(_pick(c.withNode(cfg, c.active!)), _pick(cfg), reason: 'done twice, the same');
  });

  test('the rule lists do not wait for the picked tunnel', () {
    final c = make(CountingCore())..settings.selection = SelectionMode.manual;
    final j = jsonDecode(jsonEncode(_cfg)) as Map;
    (j['outbounds'] as List).add({
      'type': 'urltest',
      'tag': 'auto',
      'outbounds': ['VLESS-Reality'],
      'interval': '3m',
      'idle_timeout': '30m',
    });
    j['http_clients'] = [
      {'tag': 'via-proxy', 'detour': 'proxy'},
    ];
    final cfg = c.withNode(jsonEncode(j), c.active!);
    expect((jsonDecode(cfg) as Map)['http_clients'][0]['detour'], 'auto');
    expect(_out(cfg, 'auto')['interval'], '30s');
  });

  test('a rotation renamed the line: the same protocol is used', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Hysteria2 30000'
      ..settings.nodeProto = 'hysteria2';
    expect(_pick(c.withNode(jsonEncode(_cfg), c.active!)).first, 'Hysteria2 20443');
  });

  test('auto starts on auto, smart on the preferred line', () {
    final c = make(CountingCore())..settings.selection = SelectionMode.auto;
    expect(_default(c.withNode(jsonEncode(_cfg), c.active!)), 'auto');
    c.settings.selection = SelectionMode.smart;
    final cfg = c.withNode(jsonEncode(_cfg), c.active!);
    expect(_default(cfg), 'pick');
    expect(_pick(cfg).first, 'VLESS-Reality');
  });

  test('without an exit picked nothing hops, though Multi Hop is allowed', () {
    final c = make(CountingCore());
    final p = c.active!..hopEnabled = true;
    expect(c.settings.hopMode, HopMode.all);
    expect(c.hopModeFor(p), HopMode.off);
    p.hopExit = HopExit.fromJson({'id': 'surfshark:jp-tok', 'provider': 'surfshark', 'country': 'JP', 'ready': false});
    expect(c.hopModeFor(p), HopMode.all, reason: 'an exit that is not ready must not leave from the hub');
    p.hopEnabled = false;
    expect(c.hopModeFor(p), HopMode.off);
  });

  test('another line first is the same profile, another port is not', () {
    final c = make(CountingCore());
    final a = c.withNode(jsonEncode(_cfg), c.active!);
    c.selectedNode = 'Shadowsocks';
    final b = c.withNode(jsonEncode(_cfg), c.active!);
    expect(a, isNot(b));
    expect(AppController.sameProfile(a, b), isTrue);
    expect(AppController.sameProfile(a, b.replaceAll('Shadowsocks', 'Shadowsocks 2')), isFalse);
    expect(AppController.sameProfile(a, null), isFalse);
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
