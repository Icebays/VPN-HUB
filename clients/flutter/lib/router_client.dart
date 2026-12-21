import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A VPN-HUB OpenWrt client router seen on the local network.
class RouterInfo {
  RouterInfo({required this.id, required this.name, required this.host, this.model = '', this.paired = false, this.configured = true});

  final String id;
  final String name;

  /// Address that answered (LAN IP or the router's DNS name).
  final String host;
  final String model;
  final bool paired;
  final bool configured;

  factory RouterInfo.fromJson(Map<String, dynamic> j, String host) => RouterInfo(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? 'OpenWrt',
    host: host,
    model: j['model'] as String? ?? '',
    paired: j['paired'] == true,
    configured: j['configured'] != false,
  );
}

/// A router this device has paired with (kept in preferences).
class PairedRouter {
  PairedRouter({required this.id, required this.name, required this.host, required this.token, DateTime? pairedAt}) : pairedAt = pairedAt ?? DateTime.now();

  final String id;
  String name;
  String host;
  final String token;
  final DateTime pairedAt;

  factory PairedRouter.fromJson(Map<String, dynamic> j) => PairedRouter(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'OpenWrt',
    host: j['host'] as String,
    token: j['token'] as String,
    pairedAt: DateTime.tryParse(j['paired_at'] as String? ?? ''),
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'host': host, 'token': token, 'paired_at': pairedAt.toIso8601String()};
}

/// `vpnhub://router?h=<lan ip>&id=<router id>&c=<one-time code>&n=<name>`,
/// shown as a QR code in LuCI.
class RouterPairLink {
  RouterPairLink(this.host, this.id, this.code, this.name);
  final String host, id, code, name;

  static RouterPairLink? parse(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.scheme != 'vpnhub' || u.host != 'router') return null;
    final h = u.queryParameters['h'], c = u.queryParameters['c'];
    if (h == null || h.isEmpty || c == null || c.isEmpty) return null;
    return RouterPairLink(h, u.queryParameters['id'] ?? '', c, u.queryParameters['n'] ?? 'OpenWrt');
  }
}

/// How the router treats one LAN device's traffic.
enum DeviceMode {
  /// Everything through the VPN.
  global('全局', '所有流量都經 VPN'),

  /// The router's own rules (e.g. mainland sites direct, the rest by VPN).
  split('分流', '跟路由器的分流規則'),

  /// Never through the VPN: the normal network.
  direct('直連', '不經 VPN，走普通網絡'),

  /// Through the VPN and on to the Multi Hop exit (when the admin allows it).
  hop('多跳', '經主機再到多跳出口國家');

  const DeviceMode(this.label, this.help);
  final String label, help;

  static DeviceMode parse(String? s) => DeviceMode.values.firstWhere((m) => m.name == s, orElse: () => DeviceMode.split);
}

/// A device on the router's LAN (from its DHCP leases and neighbour table).
class LanDevice {
  LanDevice({required this.mac, this.ip = '', this.name = '', this.hostname = '', this.mode = DeviceMode.split, this.online = false});

  final String mac, ip, name, hostname;
  final DeviceMode mode;
  final bool online;

  /// The name to show: the one given in the app, else the device's own.
  String get label => name.isNotEmpty ? name : (hostname.isNotEmpty ? hostname : mac.toUpperCase());

  factory LanDevice.fromJson(Map<String, dynamic> j) => LanDevice(
    mac: j['mac'] as String? ?? '',
    ip: j['ip'] as String? ?? '',
    name: j['name'] as String? ?? '',
    hostname: j['hostname'] as String? ?? '',
    mode: DeviceMode.parse(j['mode'] as String?),
    online: j['online'] == true,
  );
}

/// Custom rules: domains (and IPs / CIDRs) always or never through the
/// VPN, or on to the Multi Hop exit.
class DomainRules {
  const DomainRules({this.proxy = const [], this.direct = const [], this.hop = const [], this.multiHop = false});
  final List<String> proxy, direct, hop;

  /// The router's subscription allows Multi Hop.
  final bool multiHop;

  static List<String> _list(Object? v) => [...((v as List?) ?? const []).cast<String>()];

  factory DomainRules.fromJson(Map<String, dynamic>? j) =>
      DomainRules(proxy: _list(j?['proxy']), direct: _list(j?['direct']), hop: _list(j?['hop']), multiHop: j?['multi_hop'] == true);

  /// Without [d] on any list.
  DomainRules without(String d) => DomainRules(
    proxy: proxy.where((x) => x != d).toList(),
    direct: direct.where((x) => x != d).toList(),
    hop: hop.where((x) => x != d).toList(),
    multiHop: multiHop,
  );

  Map<String, dynamic> toJson() => {'proxy': proxy, 'direct': direct, 'hop': hop, 'multi_hop': multiHop};
}

class RouterException implements Exception {
  const RouterException(this.message, {this.status = 0});
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Talks to the router's LAN API (`/cgi-bin/vpnhub`). Requests always go
/// straight to the LAN, never through a proxy.
class RouterClient {
  RouterClient(this.router);
  final PairedRouter router;

  /// The name every VPN-HUB router publishes through its DNS (dnsmasq),
  /// which reaches devices behind a second router too.
  static const dnsName = 'vpnhub-router.internal';

  static Uri _uri(String host, String op) => Uri(scheme: 'http', host: host, path: '/cgi-bin/vpnhub', queryParameters: {'op': op});

  static Future<(int, dynamic)> _request(
    String method,
    String host,
    String op, {
    Object? body,
    String? token,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final c = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = timeout;
    try {
      final req = await c.openUrl(method, _uri(host, op)).timeout(timeout);
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        // CGI needs Content-Length; HttpClient would otherwise send chunked.
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.contentLength = bytes.length;
        req.add(bytes);
      } else if (method == 'POST') {
        req.contentLength = 0;
      }
      final resp = await req.close().timeout(timeout);
      final text = await resp.transform(utf8.decoder).join().timeout(timeout);
      dynamic data;
      try {
        data = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {
        data = null;
      }
      return (resp.statusCode, data);
    } finally {
      c.close(force: true);
    }
  }

  static String _error(int status, dynamic data) {
    final e = data is Map ? data['error'] as String? : null;
    return switch (e) {
      'wrong password' => '密碼不正確',
      'invalid or expired code' => '二維碼已過期或已使用，請在路由器重新產生',
      'not paired' => '這部裝置尚未配對，或已被路由器取消配對',
      'too many attempts, try again in 10 minutes' => '嘗試次數過多，請 10 分鐘後再試',
      'unknown op' => '路由器的 VPN-HUB 版本太舊，請先更新',
      final String s when s.startsWith('usage: vpnhub-client device') => '裝置地址無效',
      null => '路由器回應 $status',
      _ => e,
    };
  }

  /// Is a VPN-HUB router answering at [host]?
  static Future<RouterInfo?> hello(String host, {String? token, Duration timeout = const Duration(milliseconds: 1500)}) async {
    try {
      final (status, data) = await _request('GET', host, 'hello', token: token, timeout: timeout);
      if (status == 200 && data is Map<String, dynamic> && data['vpnhub_router'] == 1) {
        return RouterInfo.fromJson(data, host);
      }
    } catch (_) {}
    return null;
  }

  /// Pairs with the router's admin (root) password or a one-time code.
  static Future<PairedRouter> pair(String host, {String? password, String? code, required String device}) async {
    final (status, data) = await _request('POST', host, 'pair', body: {'password': ?password, 'code': ?code, 'device': device});
    if (status != 200 || data is! Map || data['token'] is! String) {
      throw RouterException(_error(status, data), status: status);
    }
    return PairedRouter(id: data['id'] as String? ?? '', name: data['name'] as String? ?? 'OpenWrt', host: host, token: data['token'] as String);
  }

  Future<dynamic> _call(String method, String op, [Object? body, Duration timeout = const Duration(seconds: 6)]) async {
    final (status, data) = await _request(method, router.host, op, body: body, token: router.token, timeout: timeout);
    if (status >= 300) throw RouterException(_error(status, data), status: status);
    return data;
  }

  /// `vpnhub-client status --json` of the router.
  Future<Map<String, dynamic>> status() async => (await _call('GET', 'status')) as Map<String, dynamic>;
  Future<void> check() => _call('POST', 'check');
  Future<void> update() => _call('POST', 'update');
  Future<void> select(String node) => _call('POST', 'select', {'node': node});
  Future<void> settings(Map<String, Object> values) => _call('POST', 'settings', values);
  Future<void> unpair() => _call('POST', 'unpair');

  /// LAN devices with their mode, and the custom domain rules.
  Future<(List<LanDevice>, DomainRules)> lan() async {
    final data = (await _call('GET', 'lan')) as Map<String, dynamic>;
    final devices = ((data['devices'] as List?) ?? const []).cast<Map<String, dynamic>>().map(LanDevice.fromJson).toList();
    return (devices, DomainRules.fromJson(data['rules'] as Map<String, dynamic>?));
  }

  Future<void> setDevice(String mac, DeviceMode mode, {String? name}) => _call('POST', 'device', {'mac': mac, 'mode': mode.name, 'name': ?name});

  /// Replaces both lists; returns them as the router saved them (normalised).
  Future<DomainRules> setDomains(DomainRules rules) async => DomainRules.fromJson((await _call('POST', 'domains', rules.toJson())) as Map<String, dynamic>?);

  /// Multi Hop of the router's hub user: {enabled, exit, exits}. The router
  /// asks the hub, so this can take a while.
  Future<Map<String, dynamic>> hop() async => (await _call('GET', 'hop', null, const Duration(seconds: 50))) as Map<String, dynamic>;

  /// Picks the router's exit ("" = none); the router reloads its profile.
  Future<Map<String, dynamic>> setHop(String exit) async => (await _call('POST', 'hop', {'exit': exit}, const Duration(seconds: 50))) as Map<String, dynamic>;

  /// The router's VPN-HUB version and the latest release:
  /// {current, latest, available, state: idle|installing, error}.
  Future<Map<String, dynamic>> upgradeStatus() async => (await _call('GET', 'upgrade', null, const Duration(seconds: 30))) as Map<String, dynamic>;

  /// The same without asking GitHub (to follow an update).
  Future<Map<String, dynamic>> upgradeState() async => (await _call('GET', 'upgrade_state')) as Map<String, dynamic>;

  /// Installs the latest release on the router (in the background).
  Future<Map<String, dynamic>> upgrade() async => (await _call('POST', 'upgrade', null, const Duration(seconds: 30))) as Map<String, dynamic>;

  /// Addresses worth asking: known routers, the router DNS name, and the
  /// usual gateway (.1) of each local network.
  static Future<List<String>> candidates({Iterable<String> known = const []}) async {
    final out = <String>{...known};
    try {
      final addrs = await InternetAddress.lookup(dnsName, type: InternetAddressType.IPv4).timeout(const Duration(seconds: 2));
      out.addAll(addrs.map((a) => a.address));
    } catch (_) {}
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        if (RegExp(r'^(tun|utun|sing|wg|ppp|vpnhub)').hasMatch(i.name)) continue;
        for (final a in i.addresses) {
          final b = a.rawAddress;
          final private = b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168);
          if (!private || (b[0] == 172 && b[1] == 19)) continue; // 172.19.0.0/30 is our own TUN
          out.add('${b[0]}.${b[1]}.${b[2]}.1');
        }
      }
    } catch (_) {}
    return out.toList();
  }

  /// Finds a VPN-HUB router on the current network, preferring one this
  /// device has paired with.
  static Future<RouterInfo?> discover({List<PairedRouter> paired = const []}) async {
    final hosts = await candidates(known: paired.map((p) => p.host));
    if (hosts.isEmpty) return null;
    final found = (await Future.wait(hosts.map((h) => hello(h)))).whereType<RouterInfo>().toList();
    if (found.isEmpty) return null;
    final ids = paired.map((p) => p.id).toSet();
    return found.where((r) => ids.contains(r.id)).firstOrNull ?? found.first;
  }
}
