import 'dart:convert';

/// Turns away QUIC (UDP 443) that would go through the proxy, so browsers
/// use HTTPS over TCP at once. Through hev-socks5-tunnel and the SOCKS
/// UDP relay, Chrome's QUIC to Google could start and then break
/// (ERR_QUIC_PROTOCOL_ERROR: "the webpage might be temporarily down")
/// on every line, while apps that fall back by themselves still worked.
///
/// Servers from v3.2.1 add the rule themselves; this adds it to profiles
/// from older servers. Direct traffic (private, mainland) keeps QUIC: the
/// rule goes after the rules that send it direct.
String withoutProxiedQuic(String configJson) {
  final Map<String, dynamic> cfg;
  try {
    cfg = jsonDecode(configJson) as Map<String, dynamic>;
  } catch (_) {
    return configJson;
  }
  final route = cfg['route'];
  if (route is! Map<String, dynamic>) return configJson;
  final rules = (route['rules'] as List?)?.cast<dynamic>() ?? <dynamic>[];
  if (rules.any(isQuicReject)) return configJson;
  route['rules'] = [...rules, quicReject];
  return const JsonEncoder.withIndent('  ').convert(cfg);
}

const quicReject = {
  'network': ['udp'],
  'port': [443],
  'action': 'reject',
};

bool isQuicReject(dynamic r) {
  if (r is! Map) return false;
  final net = r['network'];
  final port = r['port'];
  return r['action'] == 'reject' && (net == 'udp' || (net is List && net.contains('udp'))) && (port == 443 || (port is List && port.contains(443)));
}
