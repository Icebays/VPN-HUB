import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/clash_api.dart';
import 'package:vpnhub/core/diagnosis.dart';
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
List _lines(String cfg) => _out(cfg, 'line')['outbounds'] as List;

/// The core's controller: [dead] lines do not answer; it notes each test.
class FakeClash extends ClashApi {
  FakeClash() : super('');
  String on = 'VLESS-Reality';
  final dead = <String>{};
  final delays = <String, int>{};
  final tested = <String>[];
  int cuts = 0;
  @override
  Future<String?> now(String group) async => group == 'line' ? on : throw StateError(group);
  @override
  Future<void> select(String group, String name) async => group == 'line' ? on = name : throw StateError(group);
  @override
  Future<void> closeConnections() async => cuts++;
  @override
  Future<int?> delay(String name, {String url = ClashApi.testUrl, int timeoutMs = 6000}) async {
    tested.add(name);
    return dead.contains(name) ? null : delays[name] ?? 50;
  }
}

class QuietController extends AppController {
  QuietController(CountingCore core) : super(core: core);
  final fake = FakeClash();
  @override
  ClashApi get clash => fake;
  @override
  Future<bool> probeLocal() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  AppController make(CountingCore core) => AppController(core: core)
    ..locate = false
    ..profiles.add(_profile())
    ..activeId = 'a';

  test('the line picked is where the core starts, with the others behind it, never a way around the VPN', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Shadowsocks'
      ..settings.nodeProto = 'shadowsocks';
    final cfg = c.withNode(jsonEncode(_cfg), c.active!);
    expect(_out(cfg, 'proxy'), {'type': 'keep', 'tag': 'proxy', 'outbound': 'line', 'default': 'Shadowsocks', 'url': 'https://www.gstatic.com/generate_204'});
    expect(_out(cfg, 'line')['type'], 'selector');
    expect(_lines(cfg), ['Shadowsocks', 'VLESS-Reality', 'Hysteria2 20443']);
    expect(c.withNode(cfg, c.active!), cfg, reason: 'done twice, the same');
  });

  Map full() {
    final j = jsonDecode(jsonEncode(_cfg)) as Map;
    ((j['outbounds'] as List).first as Map)['outbounds'] = ['auto', 'VLESS-Reality', 'Hysteria2 20443', 'Shadowsocks', 'WireGuard', 'OpenVPN', 'direct'];
    (j['outbounds'] as List).addAll([
      {
        'type': 'urltest',
        'tag': 'auto',
        'outbounds': ['VLESS-Reality', 'Hysteria2 20443', 'Shadowsocks'],
        'interval': '30s',
        'url': 'https://example.com/204',
      },
      {
        'type': 'urltest',
        'tag': 'hop',
        'outbounds': ['多跳 Shadowsocks', '多跳 VLESS-Reality', '多跳 Hysteria2 20443'],
        'interval': '30s',
      },
    ]);
    j['endpoints'] = [
      {
        'type': 'wireguard',
        'tag': 'WireGuard',
        'peers': [<String, dynamic>{}],
      },
      {'type': 'openvpn-client', 'tag': 'OpenVPN'},
    ];
    j['http_clients'] = [
      {'tag': 'via-proxy', 'detour': 'auto'},
    ];
    return j;
  }

  AppController withTunnels() {
    final c = make(CountingCore());
    c.active!.nodes.addAll([
      NodeInfo(tag: 'WireGuard', proto: 'wireguard', host: 'h', port: 51820),
      NodeInfo(tag: 'OpenVPN', proto: 'openvpn', host: 'h', port: 1194),
    ]);
    return c;
  }

  test('nothing in the profile tests lines on its own, and no tunnel starts unasked', () {
    final c = withTunnels();
    final cfg = c.withNode(jsonEncode(full()), c.active!);
    expect(cfg, isNot(contains('urltest')));
    expect(_out(cfg, 'proxy')['url'], 'https://example.com/204');
    expect(_lines(cfg), ['VLESS-Reality', 'Hysteria2 20443', 'Shadowsocks']);
    expect(_out(cfg, 'hop')['default'], '多跳 VLESS-Reality');
    expect(_out(cfg, 'hop-line')['outbounds'], ['多跳 VLESS-Reality', '多跳 Hysteria2 20443', '多跳 Shadowsocks']);
    expect((jsonDecode(cfg) as Map)['endpoints'], isEmpty);
    expect((jsonDecode(cfg) as Map)['http_clients'][0]['detour'], 'proxy');
  });

  test('a tunnel picked by hand is the only one there; the rule lists do not wait for it', () {
    final c = withTunnels()
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'WireGuard'
      ..settings.nodeProto = 'wireguard';
    final j = jsonDecode(c.withNode(jsonEncode(full()), c.active!)) as Map;
    expect(_lines(jsonEncode(j)).first, 'WireGuard');
    expect([for (final e in j['endpoints'] as List) e['tag']], ['WireGuard']);
    expect(j['endpoints'][0]['peers'][0]['persistent_keepalive_interval'], 25);
    expect(j['http_clients'][0]['detour'], 'VLESS-Reality');
  });

  test('a rotation renamed the line: the same protocol is used', () {
    final c = make(CountingCore())
      ..settings.selection = SelectionMode.manual
      ..settings.node = 'Hysteria2 30000'
      ..settings.nodeProto = 'hysteria2';
    expect(_lines(c.withNode(jsonEncode(_cfg), c.active!)).first, 'Hysteria2 20443');
  });

  test('auto and smart start on the line hardest to spot', () {
    final c = make(CountingCore());
    for (final m in [SelectionMode.auto, SelectionMode.smart]) {
      c.settings.selection = m;
      expect(_out(c.withNode(jsonEncode(_cfg), c.active!), 'proxy')['default'], 'VLESS-Reality');
    }
  });

  group('testing', () {
    late QuietController c;
    late CountingCore core;
    Future<void> up([void Function()? set]) async {
      core = CountingCore();
      c = QuietController(core)
        ..locate = false
        ..profiles.add(_profile())
        ..activeId = 'a';
      set?.call();
      c.running = c.withNode(jsonEncode(_cfg), c.active!);
      core.s = CoreStatus.connected;
    }

    test('a line that works: it alone is tested, once', () async {
      await up();
      await c.evaluate(full: false);
      expect(c.fake.tested, ['VLESS-Reality']);
      expect(c.delays, {'VLESS-Reality': 50});
      expect(c.diagnosis?.condition, NetCondition.normal);
    });

    test('the list opened: each line in turn, and not again right after', () async {
      await up();
      await c.linesShown();
      expect(c.fake.tested.toSet().toList(), ['VLESS-Reality', 'Hysteria2 20443', 'Shadowsocks']);
      expect(c.fake.tested.length, 9);
      await c.linesShown();
      expect(c.fake.tested.length, 9);
    });

    test('the line in use dead: the others are tried and the next one is used', () async {
      await up();
      c.fake.dead.add('VLESS-Reality');
      await c.evaluate(full: false);
      expect(c.fake.on, 'Hysteria2 20443');
      expect(c.fake.cuts, 1);
      expect(c.selectedNode, 'Hysteria2 20443');
    });

    test('a line picked by hand comes back once it works again', () async {
      await up(() {
        c.settings
          ..selection = SelectionMode.manual
          ..node = 'Shadowsocks'
          ..nodeProto = 'shadowsocks';
      });
      c.fake
        ..on = 'Shadowsocks'
        ..dead.add('Shadowsocks');
      await c.evaluate(full: false);
      expect(c.fake.on, 'VLESS-Reality');
      await c.evaluate(full: false); // the block is confirmed
      expect(c.fake.on, 'VLESS-Reality');
      c.fake.dead.clear();
      c.fake.tested.clear();
      await c.evaluate(full: false);
      expect(c.fake.on, 'Shadowsocks');
      expect(c.fake.tested, ['VLESS-Reality', 'Shadowsocks']);
    });

    test('lowest delay: the fastest line, and stays when another is about as fast', () async {
      await up(() => c.settings.selection = SelectionMode.auto);
      c.fake.delays.addAll({'VLESS-Reality': 300, 'Hysteria2 20443': 90, 'Shadowsocks': 200});
      await c.evaluate();
      expect(c.fake.on, 'Hysteria2 20443');
      c.fake.delays['Shadowsocks'] = 80;
      await c.evaluate();
      expect(c.fake.on, 'Hysteria2 20443');
    });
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
