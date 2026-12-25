/// Data model of the VPN-HUB client.
library;

import 'core/hop.dart';
import 'geo.dart';

export 'core/hop.dart' show HopExit, HopMode, hopExitLabel, cleanDomain, hopRegion, hopRegions, hopRecommended, hopBest;

/// One connectable node, as reported by the hub's `/s/<token>/info`.
class NodeInfo {
  NodeInfo({required this.tag, required this.proto, required this.host, required this.port, this.hopEnd, String? network})
    : network = network ?? (const {'hysteria2', 'wireguard', 'openvpn'}.contains(proto) ? 'udp' : 'tcp');

  final String tag;
  final String proto;
  final String host;
  final int port;
  final int? hopEnd;

  /// Transport the node depends on: `tcp` or `udp`.
  final String network;

  bool get isUdp => network == 'udp';

  /// WireGuard / OpenVPN are full tunnels; the rest are proxy protocols.
  bool get isTunnel => proto == 'wireguard' || proto == 'openvpn';

  String get portLabel => hopEnd != null && hopEnd! > 0 ? '$port-$hopEnd' : '$port';

  static String protoLabel(String p) =>
      const {
        'vless-reality': 'VLESS-Reality',
        'hysteria2': 'Hysteria2',
        'shadowsocks': 'Shadowsocks',
        'vmess-ws': 'VMess-WS',
        'vless': 'VLESS',
        'vmess': 'VMess',
        'trojan': 'Trojan',
        'tuic': 'TUIC',
        'anytls': 'AnyTLS',
        'wireguard': 'WireGuard',
        'openvpn': 'OpenVPN',
      }[p] ??
      p;

  factory NodeInfo.fromJson(Map<String, dynamic> j) => NodeInfo(
    tag: j['tag'] as String,
    proto: j['proto'] as String,
    host: j['host'] as String? ?? '',
    port: (j['port'] as num?)?.toInt() ?? 0,
    hopEnd: (j['hop_end'] as num?)?.toInt(),
    network: j['network'] as String?,
  );

  Map<String, dynamic> toJson() => {'tag': tag, 'proto': proto, 'host': host, 'port': port, if (hopEnd != null) 'hop_end': hopEnd, 'network': network};
}

/// A subscription imported from a hub.
class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.subUrl,
    this.certSha256,
    this.nodes = const [],
    this.updatedAt,
    this.expiresAt,
    this.nextRotation,
    this.updateHours = 1,
    this.location,
    this.hopEnabled = false,
    this.hopExit,
    this.appLatest,
    this.appMin,
    this.appUrl,
    this.appDirect = false,
  });

  final String id;
  String name;

  /// `https://host:port/s/<token>`
  final String subUrl;

  /// SHA-256 (hex) of the hub's self-signed panel certificate, if pinned.
  final String? certSha256;

  List<NodeInfo> nodes;
  DateTime? updatedAt;
  DateTime? expiresAt;
  DateTime? nextRotation;
  int updateHours;

  /// Where the hub is: as it reports itself, or else where traffic came
  /// out last time this profile was connected.
  Spot? location;

  /// The admin allows Multi Hop for this user; [hopExit] is the exit picked.
  bool hopEnabled;
  HopExit? hopExit;

  /// From the hub: the app's newest version, the oldest that may connect,
  /// and where this device gets it.
  String? appLatest, appMin, appUrl;

  /// Android: the hub itself hands on the app, for those who cannot reach
  /// GitHub.
  bool appDirect;

  /// Parses `vpnhub://import?url=...&fp=...&name=...` or a plain https URL.
  static Profile? fromLink(String link) {
    link = link.trim();
    Uri? u = Uri.tryParse(link);
    if (u == null) return null;
    String? sub;
    String? fp;
    String name = 'VPN-HUB';
    if (u.scheme == 'vpnhub') {
      sub = u.queryParameters['url'];
      fp = u.queryParameters['fp'];
      name = u.queryParameters['name'] ?? name;
    } else if (u.scheme == 'http' || u.scheme == 'https') {
      // The panel's share page: https://host/s/open#<vpnhub link>.
      if (u.path == '/s/open' && u.fragment.isNotEmpty) {
        final inner = Uri.decodeComponent(u.fragment);
        return inner.startsWith('vpnhub://') ? fromLink(inner) : null;
      }
      sub = link.split('?').first.split('#').first;
      // A user's share link, https://host/s/<token>/open.
      if (RegExp(r'/s/[^/]+/open/?$').hasMatch(sub)) sub = sub.replaceFirst(RegExp(r'/open/?$'), '');
      name = u.host;
    }
    if (sub == null || !sub.contains('/s/')) return null;
    return Profile(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: name,
      subUrl: sub.replaceAll(RegExp(r'/+$'), ''),
      certSha256: (fp == null || fp.isEmpty) ? null : fp.toLowerCase(),
    );
  }

  NodeInfo? nodeByTag(String tag) {
    for (final n in nodes) {
      if (n.tag == tag) return n;
    }
    return null;
  }

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
    id: j['id'] as String,
    name: j['name'] as String,
    subUrl: j['sub_url'] as String,
    certSha256: j['cert_sha256'] as String?,
    nodes: ((j['nodes'] as List?) ?? []).map((e) => NodeInfo.fromJson(e as Map<String, dynamic>)).toList(),
    updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? ''),
    expiresAt: DateTime.tryParse(j['expires_at'] as String? ?? ''),
    nextRotation: DateTime.tryParse(j['next_rotation'] as String? ?? ''),
    updateHours: (j['update_hours'] as num?)?.toInt() ?? 1,
    location: j['location'] == null ? null : Spot.fromJson(j['location'] as Map<String, dynamic>),
    hopEnabled: j['hop_enabled'] as bool? ?? false,
    hopExit: j['hop_exit'] is Map<String, dynamic> ? HopExit.fromJson(j['hop_exit'] as Map<String, dynamic>) : null,
    appLatest: j['app_latest'] as String?,
    appMin: j['app_min'] as String?,
    appUrl: j['app_url'] as String?,
    appDirect: j['app_direct'] == true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sub_url': subUrl,
    'cert_sha256': certSha256,
    'nodes': nodes.map((e) => e.toJson()).toList(),
    'updated_at': updatedAt?.toIso8601String(),
    'expires_at': expiresAt?.toIso8601String(),
    'next_rotation': nextRotation?.toIso8601String(),
    'update_hours': updateHours,
    'location': ?location?.toJson(),
    if (hopEnabled) 'hop_enabled': true,
    'hop_exit': ?hopExit?.toJson(),
    'app_latest': ?appLatest,
    'app_min': ?appMin,
    'app_url': ?appUrl,
    if (appDirect) 'app_direct': true,
  };
}

/// How traffic is captured on desktop platforms.
enum DesktopMode {
  /// Set the OS system proxy (no admin rights needed).
  proxy,

  /// Full-device TUN (needs administrator / root).
  tun,
}

/// How the app picks the node traffic goes through.
enum SelectionMode {
  /// Score every node on success rate, latency, jitter, transport and
  /// protocol stealth; re-evaluate on network changes.
  smart,

  /// sing-box url-test: lowest latency.
  auto,

  /// The user's choice.
  manual,
}

/// What smart selection optimises for.
enum Preference { balanced, speed, stealth }

class AppSettings {
  AppSettings({
    this.desktopMode = DesktopMode.proxy,
    this.bypassCN = true,
    this.autoReport = true,
    this.mixedPort = 2080,
    this.selection = SelectionMode.smart,
    this.preference = Preference.balanced,
    this.autoPauseOnRouter = true,
    this.hopMode = HopMode.all,
    List<String>? hopDomains,
    this.node,
    this.nodeProto,
    this.language = '',
  }) : hopDomains = hopDomains ?? [];

  DesktopMode desktopMode;
  SelectionMode selection;
  Preference preference;
  bool bypassCN;

  /// Report nodes that fail health checks so the hub rotates their ports.
  bool autoReport;
  int mixedPort;

  /// Pause this device's VPN while on the network of a VPN-HUB router
  /// (the whole LAN is already proxied there).
  bool autoPauseOnRouter;

  /// Multi Hop on this device (when the profile allows it), and the
  /// domains [HopMode.only] / [HopMode.except] name.
  HopMode hopMode;
  List<String> hopDomains;

  /// The line the user picked ([SelectionMode.manual]), and its protocol:
  /// a port rotation can rename the line, the protocol finds it again.
  String? node;
  String? nodeProto;

  /// A code of [Lang]; empty follows the system.
  String language;

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    desktopMode: j['desktop_mode'] == 'tun' ? DesktopMode.tun : DesktopMode.proxy,
    bypassCN: j['bypass_cn'] as bool? ?? true,
    autoReport: j['auto_report'] as bool? ?? true,
    mixedPort: (j['mixed_port'] as num?)?.toInt() ?? 2080,
    selection: SelectionMode.values.firstWhere((v) => v.name == j['selection'], orElse: () => SelectionMode.smart),
    preference: Preference.values.firstWhere((v) => v.name == j['preference'], orElse: () => Preference.balanced),
    autoPauseOnRouter: j['auto_pause_on_router'] as bool? ?? true,
    hopMode: HopMode.values.firstWhere((v) => v.name == j['hop_mode'], orElse: () => HopMode.all),
    hopDomains: [for (final d in (j['hop_domains'] as List?) ?? const []) d as String],
    node: j['node'] as String?,
    nodeProto: j['node_proto'] as String?,
    language: j['language'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {
    'desktop_mode': desktopMode.name,
    'bypass_cn': bypassCN,
    'auto_report': autoReport,
    'mixed_port': mixedPort,
    'selection': selection.name,
    'preference': preference.name,
    'auto_pause_on_router': autoPauseOnRouter,
    'hop_mode': hopMode.name,
    'hop_domains': hopDomains,
    'language': language,
    'node': node,
    'node_proto': nodeProto,
  };
}

/// `paused`: the core is stopped on purpose and will come back by itself
/// (a timed pause, or leaving a VPN-HUB router's network).
enum CoreStatus { stopped, connecting, connected, stopping, error, paused }
