import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/core/diagnosis.dart';
import 'package:vpnhub/models.dart';

NodeInfo n(String proto, int port) => NodeInfo(tag: '$proto $port', proto: proto, host: 'h', port: port);
NodeProbe ok(NodeInfo node, int ms) => NodeProbe(node, [ms, ms + 5, ms + 10]);
NodeProbe dead(NodeInfo node) => NodeProbe(node, [null, null, null]);

void main() {
  final vless1 = n('vless-reality', 20001), vless2 = n('vless-reality', 20002);
  final ss1 = n('shadowsocks', 30001), ss2 = n('shadowsocks', 30002);
  final hy = n('hysteria2', 40000), wg = n('wireguard', 50000);

  test('offline device never blames the server', () {
    final d = diagnose(probes: [dead(vless1), dead(ss1)], localOk: false);
    expect(d.condition, NetCondition.offline);
    expect(d.findings, isEmpty);
  });

  test('everything down with working local network = server unreachable', () {
    final d = diagnose(probes: [dead(vless1), dead(ss1), dead(hy)], localOk: true);
    expect(d.condition, NetCondition.serverUnreachable);
    expect(d.findings.single.kind, FindingKind.server);
  });

  test('one port of a protocol fails = port blocked', () {
    final d = diagnose(probes: [ok(vless1, 100), dead(vless2), ok(ss1, 90), ok(ss2, 95)], localOk: true);
    expect(d.condition, NetCondition.normal);
    expect(d.findings.single.kind, FindingKind.port);
    expect(d.findings.single.node, vless2);
  });

  test('all ports of one protocol fail = protocol blocked', () {
    final d = diagnose(probes: [ok(vless1, 100), dead(ss1), dead(ss2)], localOk: true);
    expect(d.findings.single.kind, FindingKind.protocol);
    expect(d.findings.single.node!.proto, 'shadowsocks');
    expect(d.best, vless1.tag);
  });

  test('all UDP nodes fail while TCP works = UDP restricted, nothing reported', () {
    final d = diagnose(probes: [ok(vless1, 100), ok(ss1, 90), dead(hy), dead(wg)], localOk: true);
    expect(d.condition, NetCondition.udpRestricted);
    expect(d.findings, isEmpty);
    expect(d.scores.keys, isNot(contains(hy.tag)));
  });

  test('prefers stealthy protocols unless much slower', () {
    final d = diagnose(probes: [ok(vless1, 120), ok(ss1, 100), ok(wg, 90)], localOk: true);
    expect(d.best, vless1.tag);
    final fast = diagnose(probes: [ok(vless1, 400), ok(ss1, 100)], localOk: true);
    expect(fast.best, ss1.tag);
    final speed = diagnose(probes: [ok(vless1, 120), ok(wg, 60)], localOk: true, preference: Preference.speed);
    expect(speed.best, wg.tag);
  });

  test('lossy node loses against a stable one', () {
    final lossy = NodeProbe(hy, [40, null, 45]);
    final d = diagnose(probes: [lossy, ok(ss1, 150)], localOk: true);
    expect(d.best, ss1.tag);
  });

  test('hysteresis keeps the current node unless clearly worse', () {
    final d = diagnose(probes: [ok(vless1, 100), ok(vless2, 90)], localOk: true, current: vless1.tag);
    expect(d.best, vless1.tag);
    final d2 = diagnose(probes: [ok(vless1, 300), ok(vless2, 90)], localOk: true, current: vless1.tag);
    expect(d2.best, vless2.tag);
  });

  test('finding keys are stable across rounds', () {
    expect(const Finding(FindingKind.server).key, 'server||');
    expect(Finding(FindingKind.port, node: vless2).key, 'port|vless-reality|20002');
  });

  test('network type from interface names', () {
    expect(networkTypeOf(['lo', 'wlan0']), 'wifi');
    expect(networkTypeOf(['rmnet_data0']), 'cellular');
    expect(networkTypeOf(['eth0']), 'ethernet');
  });
}
