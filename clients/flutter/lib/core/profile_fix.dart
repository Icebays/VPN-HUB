import 'dart:convert';

/// Fixes a downloaded profile for the phone's tunnel. Servers from v3.2.2
/// write both settings themselves; this adds them to profiles from older
/// servers. The Android service does the same to a saved profile
/// (HubVpnService.fixProfile).
///
///  * DNS answers IPv4 addresses only. Phones often have IPv6 while many
///    servers (Docker ones included) do not: an app given an IPv6 address
///    connects to the tunnel at once, then the server cannot reach that
///    address and the connection closes. Chrome showed
///    ERR_CONNECTION_CLOSED / ERR_QUIC_PROTOCOL_ERROR on every line.
///  * QUIC (UDP 443) through the proxy is turned away, so browsers use
///    HTTPS over TCP at once. Direct traffic (private, mainland) keeps it:
///    the rule goes after the rules that send it direct.
String fixProfile(String configJson) {
  final Map<String, dynamic> cfg;
  try {
    cfg = jsonDecode(configJson) as Map<String, dynamic>;
  } catch (_) {
    return configJson;
  }
  var changed = false;
  final dns = cfg['dns'];
  if (dns is Map<String, dynamic> && dns['strategy'] == null) {
    dns['strategy'] = 'ipv4_only';
    changed = true;
  }
  final route = cfg['route'];
  if (route is Map<String, dynamic>) {
    final rules = (route['rules'] as List?)?.cast<dynamic>() ?? <dynamic>[];
    if (!rules.any(isQuicReject)) {
      route['rules'] = [...rules, quicReject];
      changed = true;
    }
  }
  return changed ? const JsonEncoder.withIndent('  ').convert(cfg) : configJson;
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
