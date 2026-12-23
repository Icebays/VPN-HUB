import 'dart:convert';

import '../i18n.dart';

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
    error: switch (j['error']) {
      final String e => trAny(e),
      _ => null,
    },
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
        if (s is Map && s['detour'] == 'proxy') s['detour'] = 'hop';
      }
    }
  }
  return const JsonEncoder.withIndent('  ').convert(cfg);
}

/// How an exit is named: "日本 Tokyo" (with the country's name in the app's
/// language when given), or an uploaded file's own name.
String hopExitLabel(HopExit? e, [String? countryZh]) {
  if (e == null) return tr('未選擇');
  if (e.provider == 'wireguard') return e.countryName ?? e.id;
  final c = countryZh ?? e.countryName ?? e.country ?? '';
  final city = e.city ?? '';
  return city.isEmpty || city == c ? c : '$c $city';
}

/// Where a country is, for the exit list: about 100 countries and
/// several hundred cities read better by continent. Shown through [trAny].
const hopRegions = ['亞洲', '北美洲', '歐洲', '大洋洲', '中南美洲', '非洲', '其他'];

const _regionCodes = {
  '亞洲': 'AE AF AM AZ BD BH BN BT CN CY GE HK ID IL IN IQ IR JO JP KG KH KP KR KW KZ LA LB LK MM MN MO MV MY NP OM PH PK PS QA SA SG SY TH TJ TL TM TR TW UZ VN YE',
  '歐洲': 'AD AL AT AX BA BE BG BY CH CZ DE DK EE ES FI FO FR GB GG GI GR HR HU IE IM IS IT JE LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS RU SE SI SK SM UA UK VA XK',
  '北美洲': 'BM CA GL MX PM US',
  '中南美洲': 'AG AI AR AW BB BL BO BQ BR BS BZ CL CO CR CU CW DM DO EC FK GD GF GP GT GY HN HT JM KN KY LC MF MQ MS NI PA PE PR PY SR SV SX TC TT UY VC VE VG VI',
  '非洲': 'AO BF BI BJ BW CD CF CG CI CM CV DJ DZ EG EH ER ET GA GH GM GN GQ GW KE KM LR LS LY MA MG ML MR MU MW MZ NA NE NG RE RW SC SD SH SL SN SO SS ST SZ TD TG TN TZ UG YT ZA ZM ZW',
  '大洋洲': 'AS AU CK FJ FM GU KI MH MP NC NF NR NU NZ PF PG PN PW SB TK TO TV VU WF WS',
};

final _regionOf = {
  for (final e in _regionCodes.entries)
    for (final c in e.value.split(' ')) c: e.key,
};

/// The continent of [country] (an ISO code), one of [hopRegions].
String hopRegion(String? country) => _regionOf[country?.toUpperCase()] ?? '其他';

/// Countries people near China pick most, shown first.
const hopRecommended = ['JP', 'TW', 'SG', 'HK', 'US', 'KR', 'GB'];

/// The exit to use when the user picks only a country: ready, least busy.
HopExit hopBest(List<HopExit> list) {
  int score(HopExit e) => (e.ready && e.error == null ? 0 : 1000) + (e.load ?? 50);
  return list.reduce((a, b) => score(b) < score(a) ? b : a);
}
