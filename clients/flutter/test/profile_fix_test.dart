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
}
