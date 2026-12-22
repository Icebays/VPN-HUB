import 'dart:convert';
import 'dart:io';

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
  if (dns is Map<String, dynamic> && _addDnsBackup(dns)) changed = true;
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

/// Keeps names resolving when the hub cannot reach the remote DNS server,
/// as the hub's own profiles do (dnsBackup in gen/client.go, which explains
/// it). Profiles that already have it are left as they are.
bool _addDnsBackup(Map<String, dynamic> dns) {
  final servers = (dns['servers'] as List?)?.whereType<Map>().toList() ?? const [];
  final remote = servers.where((s) => s['tag'] == 'remote').firstOrNull;
  if (remote == null || dns['final'] != 'remote' || servers.any((s) => s['tag'] == 'remote-hub')) return false;
  final detour = remote['detour'];
  if (detour == null) return false;
  final byDefault = remote['type'] == 'https' && remote['server'] == '1.1.1.1' && remote['path'] == null;
  final tags = ['remote', if (byDefault) 'remote-2'];
  dns['servers'] = [
    ...servers,
    if (byDefault) {'type': 'https', 'tag': 'remote-2', 'server': '8.8.8.8', 'detour': detour},
    {'type': 'tcp', 'tag': 'remote-hub', 'server': '8.8.8.8', 'detour': detour},
  ];
  dns['rules'] = [
    ...(dns['rules'] as List?) ?? const [],
    for (final t in tags) {'action': 'evaluate', 'tag': t, 'server': t, 'timeout': '3s'},
    for (final t in tags)
      for (final code in ['NOERROR', 'NXDOMAIN']) {'match_response': t, 'response_rcode': code, 'action': 'respond', 'race': true},
  ];
  dns['final'] = 'remote-hub';
  return true;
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

/// Sends this device's connections to the hub's own panel and
/// subscription ([subUrl]'s host and port) straight to the hub, as with
/// the VPN off, rather than through the tunnel and back into the hub.
/// Managing the hub while connected to it failed, while it worked with the
/// VPN off or through a Multi Hop exit.
String directToHub(String configJson, String subUrl) {
  final u = Uri.tryParse(subUrl);
  if (u == null || u.host.isEmpty) return configJson;
  final Map<String, dynamic> cfg;
  try {
    cfg = jsonDecode(configJson) as Map<String, dynamic>;
  } catch (_) {
    return configJson;
  }
  final route = cfg['route'];
  if (route is! Map<String, dynamic>) return configJson;
  final outs = [
    for (final o in (cfg['outbounds'] as List? ?? const []))
      if (o is Map) o['tag'],
  ];
  if (!outs.contains('direct')) return configJson;
  final host = u.host.toLowerCase();
  final port = u.hasPort ? u.port : (u.scheme == 'http' ? 80 : 443);
  final ip = InternetAddress.tryParse(host);
  final rule = <String, dynamic>{
    if (ip != null) 'ip_cidr': ['${ip.address}/${ip.type == InternetAddressType.IPv4 ? 32 : 128}'] else 'domain': [host],
    'port': [port],
    'action': 'route',
    'outbound': 'direct',
  };
  final rules = (route['rules'] as List?)?.cast<dynamic>() ?? <dynamic>[];
  final key = jsonEncode([rule['domain'], rule['ip_cidr'], rule['port']]);
  if (rules.any((r) => r is Map && r['outbound'] == 'direct' && jsonEncode([r['domain'], r['ip_cidr'], r['port']]) == key)) return configJson;
  // After sniffing (the domain comes from it) and the DNS hijack.
  var at = 0;
  while (at < rules.length && rules[at] is Map && (rules[at]['action'] == 'sniff' || rules[at]['action'] == 'hijack-dns')) {
    at++;
  }
  route['rules'] = [...rules.take(at), rule, ...rules.skip(at)];
  return const JsonEncoder.withIndent('  ').convert(cfg);
}
