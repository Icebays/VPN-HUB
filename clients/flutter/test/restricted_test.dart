import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/app_version.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/core/diagnosis.dart';
import 'package:vpnhub/core/vpn_core.dart';
import 'package:vpnhub/geo.dart';
import 'package:vpnhub/i18n.dart';
import 'package:vpnhub/models.dart';

import 'connection_info_test.dart' show PhoneCore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppController c;
  late PhoneCore core;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    core = PhoneCore('android');
    c = AppController(core: core)
      ..locate = false
      ..profiles.add(
        Profile(
          id: 'a',
          name: 'hk',
          subUrl: 'https://203.0.113.10/s/x',
          nodes: [
            for (final p in ['wireguard', 'vless-reality', 'vmess-ws', 'hysteria2', 'openvpn', 'shadowsocks'])
              NodeInfo(tag: p, proto: p, host: 'h', port: 1, network: p == 'hysteria2' || p == 'wireguard' ? 'udp' : 'tcp'),
          ],
        ),
      )
      ..activeId = 'a';
  });
  List<String> listed() => [for (final n in c.listed(c.active!.nodes)) '${c.unfit(n) ? '-' : ''}${n.tag}'];

  test('in a country that blocks VPNs, the disguised lines come first', () {
    c.me = const Spot(country: 'HK');
    expect(c.restricted, isFalse);
    expect(listed(), ['wireguard', 'vless-reality', 'vmess-ws', 'hysteria2', 'openvpn', 'shadowsocks']);
    c.me = const Spot(country: 'CN', colo: 'HKG');
    expect(c.restricted, isTrue);
    expect(listed(), ['vless-reality', 'hysteria2', 'shadowsocks', '-wireguard', '-vmess-ws', '-openvpn']);
  });

  test('where only UDP is blocked, the UDP lines come last', () {
    c.me = const Spot(country: 'HK');
    c.diagnosis = Diagnosis(condition: NetCondition.udpRestricted, findings: const [], scores: const {});
    expect(c.restricted, isFalse); // seen on an earlier connection
    core.s = CoreStatus.connected;
    expect(c.restricted, isTrue);
    expect(listed(), ['vless-reality', 'vmess-ws', 'openvpn', 'shadowsocks', '-wireguard', '-hysteria2']);
  });

  test('versions', () {
    expect(olderThan('3.6.1', '3.10.0'), isTrue);
    expect(olderThan('v3.6.1', '3.6.1'), isFalse);
    expect(olderThan('', '3.6.1'), isFalse);
    expect(olderThan('3.6.1', null), isFalse);
  });

  test('a new version is told until closed', () async {
    final p = c.active!;
    c.version = '3.6.1';
    p.appLatest = '3.6.2';
    expect(c.appUpdate, isNull); // nowhere to get it (iPhone without a store address)
    p.appUrl = 'https://example.com';
    expect(c.appUpdate!.tooOld, isFalse);
    await c.closeUpdate();
    expect(c.appUpdate, isNull);
    p.appLatest = '3.6.3';
    expect(c.appUpdate!.wanted, '3.6.3');
    c.version = ''; // a development build
    expect(c.appUpdate, isNull);
  });

  test('too old to connect: half an hour a day for the update', () async {
    c
      ..version = '3.6.1'
      ..active!.appMin = '3.7.0';
    expect((c.appUpdate!.tooOld, c.appUpdate!.mayConnect, c.appUpdate!.until), (true, true, null));
    await c.connectToUpdate();
    expect((c.appUpdate!.mayConnect, c.appUpdate!.until != null), (false, true));

    // Used up an hour ago; tomorrow again.
    for (final (hours, may) in [(1, false), (25, true)]) {
      SharedPreferences.setMockInitialValues({'update_until': DateTime.now().subtract(Duration(hours: hours)).millisecondsSinceEpoch});
      final d = AppController(core: PhoneCore('android'))..locate = false;
      await d.load();
      d
        ..profiles.add(c.active!)
        ..activeId = 'a'
        ..version = '3.6.1';
      expect((d.appUpdate!.mayConnect, d.appUpdate!.until), (may, null));
      d.dispose();
    }
  });

  test('why the iPhone tunnel ended', () {
    setLanguage('zh-Hant');
    final notes = AppController.deathNotes(
      jsonEncode([
        {'at': DateTime(2026, 12, 23, 9, 5).millisecondsSinceEpoch, 'minutes': 190, 'mem': 41, 'peak': 49, 'reason': -1, 'crash': ''},
        {'at': DateTime(2026, 12, 23, 9, 5).millisecondsSinceEpoch, 'minutes': 2, 'mem': 20, 'peak': 21, 'reason': -1, 'crash': 'fatal error: x'},
      ]),
    );
    expect(notes[0], 'VPN 在 12/23 09:05 左右意外停止，已自動重新連接。原因不明；運行了 190 分鐘，記憶體 41 MB（最高 49 MB）。');
    expect(notes[1], contains('核心錯誤：fatal error: x'));
    expect(AppController.deathNotes('?'), isEmpty);
    expect(ChannelCore.errorText('system:12'), contains('（iPhone 系統代號 12）'));
    expect(ChannelCore.errorText('start:3'), startsWith('VPN 啟動失敗'));
  });
}
