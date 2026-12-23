import '../models.dart';

/// Latency samples of one node, measured through the running core.
class NodeProbe {
  NodeProbe(this.node, this.samples);

  final NodeInfo node;

  /// Round-trip times in ms; null = that attempt failed.
  final List<int?> samples;

  List<int> get _ok => samples.whereType<int>().toList()..sort();
  int get successes => _ok.length;
  double get successRate => samples.isEmpty ? 0 : successes / samples.length;
  bool get reachable => successes > 0;

  int? get median {
    final ok = _ok;
    return ok.isEmpty ? null : ok[ok.length ~/ 2];
  }

  /// Spread of the successful samples (max - min).
  int get jitter {
    final ok = _ok;
    return ok.length < 2 ? 0 : ok.last - ok.first;
  }
}

/// What the client's current network looks like from the probes.
enum NetCondition {
  /// Nothing measured yet.
  unknown,

  /// Everything as expected (maybe with some blocked ports).
  normal,

  /// The device itself has no working internet: never blame the server.
  offline,

  /// Every UDP node fails while TCP nodes work: the local network drops or
  /// throttles UDP (common on some carriers / office networks).
  udpRestricted,

  /// Nothing on the server answers although the local network works:
  /// the server IP is probably blocked (or the server is down).
  serverUnreachable,
}

/// Something that looks blocked, to report to the hub.
enum FindingKind { port, protocol, server }

class Finding {
  const Finding(this.kind, {this.node, this.detail = ''});

  final FindingKind kind;
  final NodeInfo? node;
  final String detail;

  /// Identity across evaluation rounds (a finding is only acted on after
  /// it was seen twice in a row).
  String get key => '${kind.name}|${node?.proto ?? ''}|${kind == FindingKind.port ? node?.port : ''}';

  @override
  String toString() => key;
}

class Diagnosis {
  Diagnosis({required this.condition, required this.findings, required this.scores, this.best});

  final NetCondition condition;
  final List<Finding> findings;

  /// Lower is better; absent = not usable.
  final Map<String, double> scores;

  /// Tag of the node smart selection should use.
  final String? best;
}

/// Extra "cost" in ms per protocol, by preference. Stealthier protocols are
/// favoured unless the user optimises for speed; WireGuard/OpenVPN are
/// easy to fingerprint, so they are a last resort.
const _bias = {
  Preference.balanced: {'vless-reality': 0, 'hysteria2': 10, 'shadowsocks': 40, 'vmess-ws': 50, 'wireguard': 90, 'openvpn': 150},
  Preference.speed: {'vless-reality': 0, 'hysteria2': 0, 'shadowsocks': 10, 'vmess-ws': 20, 'wireguard': 0, 'openvpn': 60},
  Preference.stealth: {'vless-reality': 0, 'hysteria2': 60, 'shadowsocks': 150, 'vmess-ws': 200, 'wireguard': 600, 'openvpn': 800},
};

/// The cost of [proto] under [preference]; lines are tried in this order.
int protoBias(String? proto, Preference preference) => _bias[preference]![proto] ?? 100;

/// A node needs at least this share of successful probes to be selected.
const minSuccessRate = 0.6;

/// Classifies probe results and picks the best node.
///
/// [localOk] is whether the device reaches the internet directly (probed
/// with a plain HTTP request), so a dead Wi-Fi is never
/// reported as a blocked server. [current] is the node in use; it is kept
/// unless another is clearly better, to avoid flapping.
Diagnosis diagnose({required List<NodeProbe> probes, required bool localOk, String? current, Preference preference = Preference.balanced}) {
  if (probes.isEmpty) {
    return Diagnosis(condition: NetCondition.unknown, findings: const [], scores: const {});
  }
  if (!localOk) {
    return Diagnosis(condition: NetCondition.offline, findings: const [], scores: const {});
  }
  final ok = probes.where((p) => p.reachable).toList();
  if (ok.isEmpty) {
    return Diagnosis(
      condition: NetCondition.serverUnreachable,
      findings: const [Finding(FindingKind.server, detail: 'all nodes fail, local network ok')],
      scores: const {},
    );
  }

  final tcpOk = ok.any((p) => !p.node.isUdp);
  final udpNodes = probes.where((p) => p.node.isUdp).toList();
  final udpRestricted = tcpOk && udpNodes.isNotEmpty && udpNodes.every((p) => !p.reachable);

  final findings = <Finding>[];
  final byProto = <String, List<NodeProbe>>{};
  for (final p in probes) {
    byProto.putIfAbsent(p.node.proto, () => []).add(p);
  }
  for (final entry in byProto.entries) {
    final list = entry.value;
    final failed = list.where((p) => !p.reachable).toList();
    if (failed.isEmpty) continue;
    final isUdp = list.first.node.isUdp;
    if (udpRestricted && isUdp) continue; // the local network, not the server
    if (failed.length < list.length) {
      // Same protocol works on another port: these ports are blocked.
      for (final f in failed) {
        findings.add(Finding(FindingKind.port, node: f.node, detail: 'port fails, other ${f.node.proto} ports work'));
      }
    } else {
      // Every port of this protocol fails while other protocols work.
      findings.add(Finding(FindingKind.protocol, node: list.first.node, detail: 'all ${list.length} ${entry.key} ports fail, others work'));
    }
  }

  final bias = _bias[preference]!;
  final scores = <String, double>{};
  for (final p in ok) {
    if (p.successRate < minSuccessRate) continue;
    scores[p.node.tag] = p.median! + 0.5 * p.jitter + (1 - p.successRate) * 600 + (bias[p.node.proto] ?? 100);
  }
  String? best;
  if (scores.isNotEmpty) {
    best = scores.entries.reduce((a, b) => a.value <= b.value ? a : b).key;
    final cur = current == null ? null : scores[current];
    // Hysteresis: stay unless the best is clearly (20% + 30 ms) better.
    if (cur != null && cur <= scores[best]! * 1.2 + 30) best = current;
  } else {
    // Only flaky nodes: take the one that answered most often.
    best = (ok.toList()..sort((a, b) => b.successRate.compareTo(a.successRate))).first.node.tag;
  }

  return Diagnosis(
    condition: udpRestricted ? NetCondition.udpRestricted : NetCondition.normal,
    findings: findings,
    scores: scores,
    best: best,
  );
}

/// The line with the lowest delay, or [current] when that is about as fast.
String? lowestDelay(List<NodeProbe> probes, String? current) {
  final ok = probes.where((p) => p.reachable && p.successRate >= minSuccessRate).toList()..sort((a, b) => a.median!.compareTo(b.median!));
  if (ok.isEmpty) return null;
  final cur = ok.where((p) => p.node.tag == current).firstOrNull;
  return cur != null && cur.median! <= ok.first.median! * 1.2 + 30 ? current : ok.first.node.tag;
}

/// Classifies a network interface name.
String networkTypeOf(Iterable<String> interfaceNames) {
  final names = interfaceNames.map((e) => e.toLowerCase()).toList();
  bool any(List<String> prefixes) => names.any((n) => prefixes.any(n.startsWith));
  if (any(['wlan', 'wl', 'wifi', 'ap', 'en0'])) return 'wifi';
  if (any(['rmnet', 'ccmni', 'pdp_ip', 'wwan', 'ppp', 'v4-rmnet'])) return 'cellular';
  if (any(['eth', 'en', 'ethernet'])) return 'ethernet';
  return names.isEmpty ? 'none' : 'other';
}
