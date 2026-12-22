import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/core/hop.dart';

Map<String, dynamic> _profile({bool hop = true}) => {
  'dns': {
    'servers': [
      {'type': 'https', 'tag': 'remote', 'server': '1.1.1.1', 'detour': 'proxy'},
      {'type': 'udp', 'tag': 'local', 'server': '223.5.5.5'},
    ],
  },
  'outbounds': [
    {
      'type': 'selector',
      'tag': 'proxy',
      'outbounds': ['auto'],
    },
    if (hop)
      {
        'type': 'urltest',
        'tag': 'hop',
        'outbounds': ['多跳 VLESS-Reality 443'],
      },
    {'type': 'direct', 'tag': 'direct'},
  ],
  'route': {
    'rules': [
      {'action': 'sniff'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
      {'ip_is_private': true, 'outbound': 'direct'},
      {
        'rule_set': ['geosite-cn', 'geoip-cn'],
        'outbound': 'direct',
      },
    ],
    'final': 'proxy',
  },
};

Map<String, dynamic> _apply(HopMode m, List<String> d, {bool hop = true}) => jsonDecode(applyHop(jsonEncode(_profile(hop: hop)), m, d)) as Map<String, dynamic>;

void main() {
  test('all: everything through the VPN hops, DNS too', () {
    final c = _apply(HopMode.all, []);
    expect(c['route']['final'], 'hop');
    expect(c['dns']['servers'][0]['detour'], 'hop');
    expect((c['route']['rules'] as List).length, 4);
  });

  test('only: the listed domains hop, ahead of the mainland bypass', () {
    final c = _apply(HopMode.only, ['https://www.bbc.co.uk/iplayer', '*.netflix.com', 'not a domain']);
    final rules = c['route']['rules'] as List;
    expect(rules[3], {
      'domain_suffix': ['www.bbc.co.uk', 'netflix.com'],
      'outbound': 'hop',
    });
    expect(c['route']['final'], 'proxy');
    expect(c['dns']['servers'][0]['detour'], 'proxy');
  });

  test('except: all hops but the listed domains', () {
    final c = _apply(HopMode.except, ['hsbc.com.hk']);
    expect(c['route']['final'], 'hop');
    expect((c['route']['rules'] as List)[3], {
      'domain_suffix': ['hsbc.com.hk'],
      'outbound': 'proxy',
    });
  });

  test('nothing changes when off, when not allowed, or "only" with no domains', () {
    final plain = jsonEncode(_profile());
    expect(applyHop(plain, HopMode.off, ['a.com']), plain);
    expect(applyHop(plain, HopMode.only, []), plain);
    final noHop = jsonEncode(_profile(hop: false));
    expect(applyHop(noHop, HopMode.all, []), noHop);
  });

  test('domain clean-up', () {
    expect(cleanDomain(' YouTube.com '), 'youtube.com');
    expect(cleanDomain('*.example.org.'), 'example.org');
    expect(cleanDomain('https://user.example.com:8443/x'), 'user.example.com');
    expect(cleanDomain('localhost'), isNull);
    expect(cleanDomain('a b.com'), isNull);
  });

  test('exit labels', () {
    const e = HopExit(id: 'nordvpn:1', provider: 'nordvpn', country: 'JP', countryName: 'Japan', city: 'Tokyo');
    expect(hopExitLabel(e, '日本'), '日本 Tokyo');
    expect(hopExitLabel(const HopExit(id: 'wireguard:a', provider: 'wireguard', countryName: 'Proton 日本')), 'Proton 日本');
    expect(hopExitLabel(null), '未選擇');
  });
}
