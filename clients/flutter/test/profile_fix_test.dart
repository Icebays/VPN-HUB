import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/core/profile_fix.dart';

void main() {
  test('adds the QUIC reject rule after the direct rules', () {
    final cfg = jsonEncode({
      'route': {
        'rules': [
          {'action': 'sniff'},
          {'protocol': 'dns', 'action': 'hijack-dns'},
          {'ip_is_private': true, 'outbound': 'direct'},
        ],
        'final': 'proxy',
      },
    });
    final out = jsonDecode(withoutProxiedQuic(cfg)) as Map<String, dynamic>;
    final rules = (out['route'] as Map)['rules'] as List;
    expect(rules, hasLength(4));
    expect(isQuicReject(rules.last), isTrue);
    expect((out['route'] as Map)['final'], 'proxy');
  });

  test('leaves a profile that already has it, or is not JSON, as it is', () {
    final cfg = jsonEncode({
      'route': {
        'rules': [
          {'network': 'udp', 'port': 443, 'action': 'reject'},
        ],
      },
    });
    expect(withoutProxiedQuic(cfg), cfg);
    expect(withoutProxiedQuic('not json'), 'not json');
  });
}
