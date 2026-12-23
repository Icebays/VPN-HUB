import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/clash_api.dart';
import 'package:vpnhub/core/connection_info.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/models.dart';

import 'native_bridge_test.dart' show FakeCore;

class PhoneCore extends FakeCore {
  PhoneCore(this.platform);
  @override
  final String platform;
}

const answer = 'fl=1\nh=www.cloudflare.com\nip=198.51.100.24\nts=1\ncolo=LHR\nloc=GB\nwarp=off\n';

Future<(AppController, ConnectionWatch, List<int?>)> watch(String platform, {String? around}) async {
  SharedPreferences.setMockInitialValues({});
  final c = AppController(core: PhoneCore(platform))
    ..profiles.add(
      Profile(
        id: 'a',
        name: 'A',
        subUrl: 'https://203.0.113.10:8443/s/x',
        location: const Spot(country: 'HK'),
        nodes: [NodeInfo(tag: 'hy2', proto: 'hysteria2', host: '203.0.113.10', port: 20000)],
      ),
    )
    ..activeId = 'a'
    ..locate = false;
  await c.load();
  c.locate = true;
  final asked = <int?>[];
  final w = ConnectionWatch(
    c,
    trace: ({int? proxyPort}) async {
      asked.add(proxyPort);
      return proxyPort == null ? parseTrace(answer) : const Spot(country: 'KR', ip: '192.0.2.77');
    },
    direct: () async => around,
    interfaces: () async => [('tun0', '172.19.0.1'), ('rmnet0', '10.9.8.7'), ('wlan0', '192.168.1.20')],
  );
  return (c, w, asked);
}

Future<ConnectionInfo> settled(ConnectionWatch w) async {
  for (var i = 0; i < 3; i++) {
    w.poll();
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
  return w.info;
}

String way(ConnectionWatch w) => [for (final s in w.path) '${s.kind}${s.leg == null ? '' : ' ${s.leg!.name}'}'].join(' > ');

void main() {
  test('the trace gives the address and the country', () {
    final s = parseTrace(answer)!;
    expect((s.ip, s.country, s.colo), ('198.51.100.24', 'GB', 'LHR'));
    expect(s.toJson().containsKey('ip'), isFalse); // Never stored.
    expect(parseTrace('<html>login</html>'), isNull);
  });

  test('where the device is, asked around the VPN', () async {
    Future<Spot?> own(String platform, CoreStatus status, {String? around, DesktopMode mode = DesktopMode.tun}) async {
      final (c, w, _) = await watch(platform);
      (c.core as PhoneCore).s = status;
      c.settings.desktopMode = mode;
      return ownSpot(c, trace: w.trace, direct: () async => around);
    }

    expect((await own('ios', CoreStatus.connected, around: answer))?.country, 'GB');
    // Better nothing than the VPN's address.
    expect(await own('ios', CoreStatus.connected), isNull);
    expect(await own('windows', CoreStatus.connected), isNull);
    expect((await own('windows', CoreStatus.connected, mode: DesktopMode.proxy))?.country, 'GB');
    expect((await own('android', CoreStatus.connected))?.country, 'GB');
    expect((await own('ios', CoreStatus.stopped))?.country, 'GB');
  });

  test('off: the host, this network and no exit', () async {
    final (_, w, asked) = await watch('android');
    final i = await settled(w);
    w.stop();
    expect(i.host, (ip: '203.0.113.10', country: 'HK'));
    expect(i.own, (ip: '198.51.100.24', country: 'GB'));
    expect(i.exit, isNull);
    expect(i.lan, '192.168.1.20'); // Not the tunnel's or the SIM's.
    expect((i.up, i.down), (null, null));
    expect(asked, [null]); // Asked once, not on every poll.
    expect(way(w), 'device plain > network plain > web > host'); // Nothing goes to the host.
  });

  test('on: the exit is asked through the VPN', () async {
    final (c, w, asked) = await watch('android');
    (c.core as FakeCore).s = CoreStatus.connected;
    final i = await settled(w);
    w.stop();
    expect(i.exit, (ip: '192.0.2.77', country: 'KR'));
    expect(i.own.ip, '198.51.100.24');
    expect(asked.toSet(), {null, c.settings.mixedPort});
    c.selectedNode = 'hy2';
    expect(way(w), 'device sealed > network sealed > host plain > exit plain > web');
    expect(w.path[1].note, 'Hysteria2');

    // Through Multi Hop, then with the host itself as the way out.
    expect([for (final s in i.path(on: true, hopping: true)) s.leg?.name], ['sealed', 'sealed', 'hop', 'plain', null]);
    i.exit = i.host;
    expect(way(w), 'device sealed > network sealed > host plain > web');
  });

  test("iPhone: never shows the VPN's address as this network's", () async {
    final (c, w, asked) = await watch('ios');
    (c.core as FakeCore).s = CoreStatus.connected;
    expect((await settled(w)).own.ip, isNull);
    expect(asked, isNot(contains(null)));
    w.stop();

    final (c2, w2, _) = await watch('ios', around: 'HTTP/1.1 200 OK\r\nserver: x\r\n\r\n$answer');
    (c2.core as FakeCore).s = CoreStatus.connected;
    expect((await settled(w2)).own, (ip: '198.51.100.24', country: 'GB'));
    w2.stop();
  });

  test('the speed comes from the core, line by line', () async {
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      expect(r.headers.value('authorization'), 'Bearer s');
      r.response.write('{"up":0,"down":0}\n');
      await r.response.flush();
      r.response.write('${jsonEncode({'up': 79, 'down': 3000206})}\n');
      await r.response.close();
    });
    final got = await ClashApi('s', port: server.port).traffic().toList();
    await server.close(force: true);
    expect(got, [(0, 0), (79, 3000206)]);
  });
}
