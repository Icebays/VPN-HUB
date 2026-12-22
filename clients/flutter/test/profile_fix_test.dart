import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/core/profile_fix.dart';

void main() {
  test('adds IPv4-only DNS and the QUIC reject rule after the direct rules', () {
    final cfg = jsonEncode({
      'dns': {'final': 'remote'},
      'route': {
        'rules': [
          {'action': 'sniff'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
          {'ip_is_private': true, 'outbound': 'direct'},
        ],
        'final': 'proxy',
      },
    });
    final out = jsonDecode(fixProfile(cfg)) as Map<String, dynamic>;
    expect((out['dns'] as Map)['strategy'], 'ipv4_only');
    final rules = (out['route'] as Map)['rules'] as List;
    expect(rules, hasLength(4));
    expect(isQuicReject(rules.last), isTrue);
    expect((out['route'] as Map)['final'], 'proxy');
  });

  test('leaves a profile that has both, or is not JSON, as it is', () {
    final cfg = jsonEncode({
      'dns': {'strategy': 'prefer_ipv4'},
      'route': {
        'rules': [
          {'network': 'udp', 'port': 443, 'action': 'reject'},
        ],
      },
    });
    expect(fixProfile(cfg), cfg);
    expect(fixProfile('not json'), 'not json');
  });

  group('DNS backup', () {
    Map<String, dynamic> dnsOf(Map<String, dynamic> remote) =>
        (jsonDecode(
              fixProfile(
                jsonEncode({
                  'dns': {
                    'servers': [remote],
                    'rules': <dynamic>[],
                    'final': 'remote',
                  },
                }),
              ),
            ) as Map)['dns']
            as Map<String, dynamic>;

    test('1.1.1.1 is asked together with another server, then the hub', () {
      final dns = dnsOf({'type': 'https', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'proxy'});
      expect([for (final s in dns['servers'] as List) s['tag']], ['remote', 'remote-2', 'remote-hub']);
      expect((dns['servers'] as List).every((s) => s['detour'] == 'proxy'), isTrue, reason: 'never outside the tunnel');
      expect(
        [
          for (final r in dns['rules'] as List)
            if (r['action'] == 'evaluate') r['server'],
        ],
        ['remote', 'remote-2'],
      );
      expect(dns['final'], 'remote-hub');
      final again = jsonEncode({'dns': dns});
      expect(fixProfile(again), again, reason: 'added once');
    });

    test("the admin's own DNS server is not raced by another", () {
      final dns = dnsOf({'type': 'https', 'tag': 'remote', 'server': '9.9.9.9', 'detour': 'proxy'});
      expect([for (final s in dns['servers'] as List) s['tag']], ['remote', 'remote-hub']);
    });
  });

  group('directToHub', () {
    String cfg() => jsonEncode({
      'outbounds': [
        {'type': 'selector', 'tag': 'proxy'},
        {'type': 'direct', 'tag': 'direct'},
      ],
      'route': {
        'rules': [
          {'action': 'sniff'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
          {'ip_is_private': true, 'outbound': 'direct'},
        ],
        'final': 'proxy',
      },
    });
    List rules(String c) => (jsonDecode(c) as Map)['route']['rules'] as List;

    test('the hub by IP goes direct, after sniffing', () {
      final out = directToHub(cfg(), 'https://203.0.113.10:8443/s/abc');
      final r = rules(out);
      expect(r[2], {
        'ip_cidr': ['203.0.113.10/32'],
        'port': [8443],
        'action': 'route',
        'outbound': 'direct',
      });
      expect(r.length, 4);
      expect(directToHub(out, 'https://203.0.113.10:8443/s/abc'), out, reason: 'added once');
    });

    test('the hub by name, default port', () {
      final r = rules(directToHub(cfg(), 'https://VPN.example.com/s/abc'));
      expect(r[2]['domain'], ['vpn.example.com']);
      expect(r[2]['port'], [443]);
    });

    test('nothing to do without a direct outbound or a route', () {
      expect(directToHub('{"outbounds":[]}', 'https://h/s/x'), '{"outbounds":[]}');
      expect(directToHub('nope', 'https://h/s/x'), 'nope');
    });
  });
}
