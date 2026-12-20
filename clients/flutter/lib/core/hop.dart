import 'dart:convert';

/// Multi Hop: traffic goes to the hub, then on through an exit in another
/// country (the admin's NordVPN, Surfshark or a WireGuard server). The
/// hub's profile carries a `hop` group of nodes for that; this device
/// decides what goes through it.
enum HopMode {
  /// Nothing hops on this device.
  off,

  /// All traffic that goes through the VPN hops.
  all,

  /// Only the listed domains hop.
  only,

  /// Everything hops except the listed domains.
  except,
}

/// One exit a user can pick.
class HopExit {
  const HopExit({
    required this.id,
    required this.provider,
    this.country,
    this.countryName,
    this.city,
    this.lat,
    this.lon,
    this.load,
    this.ready = false,
    this.server,
    this.error,
  });

  final String id;

  /// nordvpn, surfshark or wireguard.
  final String provider;
  final String? country, countryName, city, server, error;
  final double? lat, lon;
  final int? load;

  /// The hub has a server for it and can send traffic there.
  final bool ready;

  String get providerLabel => const {'nordvpn': 'NordVPN', 'surfshark': 'Surfshark', 'wireguard': 'WireGuard'}[provider] ?? provider;

  factory HopExit.fromJson(Map<String, dynamic> j) => HopExit(
    id: j['id'] as String,
    provider: j['provider'] as String? ?? '',
    country: (j['country'] as String?)?.toUpperCase(),
    countryName: j['country_name'] as String?,
    city: j['city'] as String?,
    lat: (j['lat'] as num?)?.toDouble(),
    lon: (j['lon'] as num?)?.toDouble(),
    load: (j['load'] as num?)?.toInt(),
    ready: j['ready'] as bool? ?? false,
    server: j['server'] as String?,
    error: j['error'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'country': ?country,
    'country_name': ?countryName,
    'city': ?city,
    'lat': ?lat,
    'lon': ?lon,
    'load': ?load,
    'ready': ready,
    'server': ?server,
    'error': ?error,
  };
}

/// A domain list entry as the user typed it: "youtube.com", "*.bbc.co.uk",
/// or a URL, reduced to a domain suffix. Null if it is not a domain.
String? cleanDomain(String s) {
  var d = s.trim().toLowerCase();
  if (d.contains('://')) d = Uri.tryParse(d)?.host ?? '';
  d = d.split('/').first.split(':').first;
  while (d.startsWith('*.') || d.startsWith('.')) {
    d = d.substring(d.startsWith('*.') ? 2 : 1);
  }
  if (d.endsWith('.')) d = d.substring(0, d.length - 1);
  const label = r'[a-z0-9\u0080-\uffff]([a-z0-9\u0080-\uffff-]*[a-z0-9\u0080-\uffff])?';
  return RegExp('^$label(\\.$label)+\$').hasMatch(d) ? d : null;
}

/// Sends this device's traffic through the profile's `hop` group as [mode]
/// says. Profiles without the group (Multi Hop not allowed) are left as
/// they are.
String applyHop(String configJson, HopMode mode, List<String> domains) {
  if (mode == HopMode.off) return configJson;
  final Map<String, dynamic> cfg;
  try {
    cfg = jsonDecode(configJson) as Map<String, dynamic>;
  } catch (_) {
    return configJson;
  }
  final outs = (cfg['outbounds'] as List?) ?? const [];
  if (!outs.any((o) => o is Map && o['tag'] == 'hop')) return configJson;
  final route = cfg['route'];
  if (route is! Map<String, dynamic>) return configJson;
  final rules = [...((route['rules'] as List?) ?? const [])];
  final list = [for (final d in domains) ?cleanDomain(d)];
  if ((mode == HopMode.only || mode == HopMode.except) && list.isEmpty) {
    // "Only these" with none listed hops nothing; "all but these" with
    // none listed hops everything.
    if (mode == HopMode.only) return configJson;
    mode = HopMode.all;
  }
  // After the rules that keep traffic off the tunnel (sniff, DNS,
  // private addresses), before mainland bypass and the rest: the user's
  // list wins.
  var at = 0;
  for (var i = 0; i < rules.length; i++) {
    final r = rules[i];
    if (r is Map && (r['action'] == 'sniff' || r['action'] == 'hijack-dns' || r['ip_is_private'] == true)) at = i + 1;
  }
  switch (mode) {
    case HopMode.all:
      route['final'] = 'hop';
    case HopMode.only:
      rules.insert(at, {'domain_suffix': list, 'outbound': 'hop'});
    case HopMode.except:
      route['final'] = 'hop';
      rules.insert(at, {'domain_suffix': list, 'outbound': 'proxy'});
    case HopMode.off:
      break;
  }
  route['rules'] = rules;
  // Names resolve where the traffic comes out, so sites see one country.
  if (mode != HopMode.only) {
    final dns = cfg['dns'];
    if (dns is Map<String, dynamic>) {
      for (final s in (dns['servers'] as List?) ?? const []) {
        if (s is Map && s['tag'] == 'remote' && s['detour'] == 'proxy') s['detour'] = 'hop';
      }
    }
  }
  return const JsonEncoder.withIndent('  ').convert(cfg);
}

/// How an exit is named: "日本 Tokyo" (with the country's Chinese name
/// when given), or an uploaded file's own name.
String hopExitLabel(HopExit? e, [String? countryZh]) {
  if (e == null) return '未選擇';
  if (e.provider == 'wireguard') return e.countryName ?? e.id;
  final c = countryZh ?? e.countryName ?? e.country ?? '';
  final city = e.city ?? '';
  return city.isEmpty || city == c ? c : '$c $city';
}
