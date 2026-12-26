import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'core/device_kind.dart';
import 'i18n.dart';

/// A VPN-HUB OpenWrt client router seen on the local network.
class RouterInfo {
  RouterInfo({required this.id, required this.name, required this.host, this.model = '', this.paired = false, this.configured = true, this.setup = false});

  final String id;
  final String name;

  /// Address that answered (LAN IP or the router's DNS name).
  final String host;
  final String model;
  final bool paired;
  final bool configured;

  /// In its first-time setup: open to whoever is on its setup Wi-Fi.
  final bool setup;

  factory RouterInfo.fromJson(Map<String, dynamic> j, String host) => RouterInfo(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? 'OpenWrt',
    host: host,
    model: j['model'] as String? ?? '',
    paired: j['paired'] == true,
    configured: j['configured'] != false,
    setup: j['setup'] == true,
  );
}

/// A router this device has paired with (kept in preferences).
class PairedRouter {
  PairedRouter({required this.id, required this.name, required this.host, required this.token, this.pin, DateTime? pairedAt})
    : pairedAt = pairedAt ?? DateTime.now();

  final String id;
  String name;
  String host;
  final String token;

  /// SHA-256 of the router's own HTTPS certificate, from its QR code or
  /// noted when pairing. With it, requests use HTTPS and nothing else; a
  /// router without HTTPS (or a certificate) has none.
  String? pin;
  final DateTime pairedAt;

  factory PairedRouter.fromJson(Map<String, dynamic> j) => PairedRouter(
    id: j['id'] as String,
    name: j['name'] as String? ?? 'OpenWrt',
    host: j['host'] as String,
    token: j['token'] as String,
    pin: j['pin'] as String?,
    pairedAt: DateTime.tryParse(j['paired_at'] as String? ?? ''),
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'host': host, 'token': token, 'pin': ?pin, 'paired_at': pairedAt.toIso8601String()};
}

/// `vpnhub://router?h=<lan ip>&id=<router id>&c=<one-time code>&n=<name>&p=<certificate>`,
/// shown as a QR code in LuCI, or opened by the first-time setup page.
class RouterPairLink {
  RouterPairLink(this.host, this.id, this.code, this.name, [this.pin]);
  final String host, id, code, name;
  final String? pin;

  static RouterPairLink? parse(String text) {
    final u = Uri.tryParse(text.trim());
    if (u == null || u.scheme != 'vpnhub' || u.host != 'router') return null;
    final h = u.queryParameters['h'], c = u.queryParameters['c'];
    if (h == null || h.isEmpty || c == null || c.isEmpty) return null;
    return RouterPairLink(h, u.queryParameters['id'] ?? '', c, u.queryParameters['n'] ?? 'OpenWrt', u.queryParameters['p']);
  }
}

/// How the router treats one LAN device's traffic.
enum DeviceMode {
  /// Everything through the VPN.
  global('全局', '全部經 VPN'),

  /// The router's own rules (e.g. mainland sites direct, the rest by VPN).
  split('分流', '國內網站直連，其他經 VPN'),

  /// Never through the VPN: the normal network.
  direct('直連', '不經 VPN'),

  /// Through the VPN and on to the Multi Hop exit (when the admin allows it).
  hop('多跳', '經主機再到出口國家');

  const DeviceMode(this._label, this._help);
  final String _label, _help;

  String get label => trAny(_label);
  String get help => trAny(_help);

  static DeviceMode parse(String? s) => DeviceMode.values.firstWhere((m) => m.name == s, orElse: () => DeviceMode.split);
}

/// A device on the router's LAN (from its DHCP leases and neighbour table).
class LanDevice {
  LanDevice({required this.mac, this.ip = '', this.name = '', this.hostname = '', this.mode = DeviceMode.split, this.online = false, this.raw = const {}});

  final String mac, ip, name, hostname;
  final DeviceMode mode;
  final bool online;

  /// All the router says about it: paused, paused_until, blocked, schedule,
  /// usage (3.6 or later).
  final Map<String, dynamic> raw;

  /// What it is, by its name: phone, tablet, computer, nas, tv…
  late final String kind = deviceKind('$name $hostname'.trim(), mac);

  /// On the router's Wi-Fi rather than a cable (4.0 or later).
  bool get onWifi => raw['wifi'] != null;

  bool get paused => raw['paused'] == true;

  /// Offline right now by the pause or the schedule.
  bool get blocked => raw['blocked'] == true;
  Map<String, dynamic>? get schedule => raw['schedule'] as Map<String, dynamic>?;

  /// Bytes (sent, received) today and this month.
  (int, int) usage(String span) {
    final u = (raw['usage'] as Map?)?[span] as List?;
    return u == null || u.length < 2 ? (0, 0) : ((u[0] as num).toInt(), (u[1] as num).toInt());
  }

  /// The name to show: the one given in the app, else the device's own.
  String get label => name.isNotEmpty ? name : (hostname.isNotEmpty ? hostname : mac.toUpperCase());

  factory LanDevice.fromJson(Map<String, dynamic> j) => LanDevice(
    mac: j['mac'] as String? ?? '',
    ip: j['ip'] as String? ?? '',
    name: j['name'] as String? ?? '',
    hostname: j['hostname'] as String? ?? '',
    mode: DeviceMode.parse(j['mode'] as String?),
    online: j['online'] == true,
    raw: j,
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
  const RouterException(this.message, {this.status = 0, this.code});
  final String message;
  final int status;

  /// `pin`: another certificate than the one paired with; `login`: the
  /// OpenVPN file wants a user name and a password.
  final String? code;
  @override
  String toString() => message;
}

/// Talks to the router's LAN API (`/cgi-bin/vpnhub`). Requests always go
/// straight to the LAN, never through a proxy.
class RouterClient {
  RouterClient(this.router, {this.onChanged});
  final PairedRouter router;

  /// Called when what is known about the router changed, to save it: its
  /// address, or the certificate of one paired before HTTPS was used.
  final void Function()? onChanged;

  /// Routers on their way to another address: the old one, and until when
  /// they go back to it if nobody reaches them on the new one.
  static final _moving = <String, (String, DateTime)>{};

  void _goTo(String host) {
    if (router.host == host) return;
    router.host = host;
    onChanged?.call();
  }

  void _goBack() {
    final m = _moving.remove(router.id);
    if (m != null) _goTo(m.$1);
  }

  /// The name every VPN-HUB router publishes through its DNS (dnsmasq),
  /// which reaches devices behind a second router too.
  static const dnsName = 'vpnhub-router.internal';

  /// Answers in place of a router (tests and screenshots).
  @visibleForTesting
  static Future<(int, dynamic)> Function(String method, String op, Object? body)? fake;

  /// Kept open between requests: a home router needs a good part of a
  /// second for a TLS handshake.
  static final _tls = <String, HttpClient>{};

  /// Routers that had no HTTPS when asked, so that it is asked once.
  static final _plain = <String>{};

  static HttpClient _tlsClient(String host, String? pin, void Function(String fp)? seen, Duration timeout) {
    HttpClient make() => HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 12)
      ..badCertificateCallback = (cert, _, _) {
        final fp = sha256.convert(cert.der).toString();
        seen?.call(fp);
        return pin == null || fp == pin;
      };
    return pin == null ? make() : _tls.putIfAbsent('$host $pin', make);
  }

  /// One request. [pin]: over HTTPS, to the router with this certificate
  /// only. [seen]: over HTTPS to any certificate, which it is told.
  static Future<(int, dynamic)> _request(
    String method,
    String host,
    String op, {
    Object? body,
    String? token,
    String? pin,
    void Function(String fp)? seen,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (fake != null) return fake!(method, op, body);
    final tls = pin != null || seen != null;
    String? shown;
    final c = tls
        ? _tlsClient(host, pin, (fp) {
            shown = fp;
            seen?.call(fp);
          }, timeout)
        : (HttpClient()
            ..findProxy = ((_) => 'DIRECT')
            ..connectionTimeout = timeout);
    var keep = false;
    try {
      final req = await c
          .openUrl(method, Uri(scheme: tls ? 'https' : 'http', host: host, path: '/cgi-bin/vpnhub', queryParameters: {'op': op}))
          .timeout(timeout);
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
      keep = pin != null;
      return (resp.statusCode, data);
    } on HandshakeException {
      if (pin != null && shown != null && shown != pin) {
        throw RouterException(tr('路由器的安全證書和配對時不同，可能重裝過系統，或者這不是你的路由器。請取消配對再重新配對。'), code: 'pin');
      }
      rethrow;
    } finally {
      if (!keep) {
        c.close(force: true);
        if (pin != null) _tls.remove('$host $pin');
      }
    }
  }

  static String _error(int status, dynamic data) {
    final e = data is Map ? data['error'] as String? : null;
    return switch (e) {
      'wrong password' => tr('密碼不正確'),
      'invalid or expired code' => tr('二維碼已過期或已使用，請在路由器重新產生'),
      'not paired' => tr('這部裝置尚未配對，或已被路由器取消配對'),
      'too many attempts, try again in 10 minutes' => tr('嘗試次數過多，請 10 分鐘後再試'),
      'unknown op' => tr('路由器的 VPN-HUB 版本太舊，請先更新'),
      final String s when s.startsWith('usage: vpnhub-client device') => tr('裝置地址無效'),
      null => tr('路由器回應 {}', [status]),
      _ => trAny(e),
    };
  }

  static RouterInfo? _info(int status, dynamic data, String host) =>
      status == 200 && data is Map<String, dynamic> && data['vpnhub_router'] == 1 ? RouterInfo.fromJson(data, host) : null;

  /// Is a VPN-HUB router answering at [host]? (Asks nothing secret, so
  /// plain HTTP first; a router may send that on to HTTPS.)
  static Future<RouterInfo?> hello(String host, {Duration timeout = const Duration(milliseconds: 1500)}) async {
    try {
      final (status, data) = await _request('GET', host, 'hello', timeout: timeout);
      final r = _info(status, data, host);
      if (r != null) return r;
    } on SocketException {
      return null;
    } on TimeoutException {
      return null;
    } catch (_) {}
    try {
      final (status, data) = await _request('GET', host, 'hello', seen: (_) {}, timeout: timeout * 2);
      return _info(status, data, host);
    } catch (_) {
      return null;
    }
  }

  /// Pairs with the router's admin (root) password or a one-time code, or
  /// ([claim]) with neither while it is in its first-time setup. Notes the
  /// router's certificate; [pin] is the one its QR code named.
  static Future<PairedRouter> pair(String host, {String? password, String? code, bool claim = false, String? pin, required String device}) async {
    final op = claim ? 'setup_claim' : 'pair';
    final body = {'password': ?password, 'code': ?code, 'device': device};
    var fp = pin;
    late int status;
    dynamic data;
    if (pin == null) {
      try {
        // First whether it speaks HTTPS, so that the password is sent once.
        String? seen;
        final (st, hello) = await _request('GET', host, 'hello', seen: (v) => seen = v, timeout: const Duration(seconds: 4));
        if (_info(st, hello, host) != null) fp = seen;
      } catch (_) {}
    }
    (status, data) = await _request('POST', host, op, body: body, pin: fp, timeout: const Duration(seconds: 15));
    if (status != 200 || data is! Map || data['token'] is! String) {
      throw RouterException(_error(status, data), status: status);
    }
    return PairedRouter(id: data['id'] as String? ?? '', name: data['name'] as String? ?? 'OpenWrt', host: host, token: data['token'] as String, pin: fp);
  }

  /// Notes the certificate of a router paired by an older app, so that
  /// from now on nothing goes over the network in clear.
  Future<void> _upgradeToTls() async {
    if (router.pin != null || _plain.contains(router.id)) return;
    try {
      String? seen;
      final (st, data) = await _request('GET', router.host, 'hello', seen: (v) => seen = v, timeout: const Duration(seconds: 3));
      final r = _info(st, data, router.host);
      if (r == null || r.id != router.id || seen == null) return;
      router.pin = seen;
      onChanged?.call();
    } on HandshakeException {
      _plain.add(router.id);
    } catch (_) {}
  }

  Future<dynamic> _call(String method, String op, [Object? body, Duration timeout = const Duration(seconds: 6)]) async {
    await _upgradeToTls();
    late int status;
    dynamic data;
    try {
      (status, data) = await _request(method, router.host, op, body: body, token: router.token, pin: router.pin, timeout: timeout);
    } catch (_) {
      if (_moving[router.id]?.$2.isBefore(DateTime.now()) ?? false) _goBack();
      rethrow;
    }
    if (op == 'confirm') status == 410 ? _goBack() : _moving.remove(router.id);
    // By its name the router is found on the new address too.
    if (method == 'POST' && op == 'lan_net' && status == 200 && data is Map && data['pending'] is Map && router.host != dnsName) {
      final left = Duration(seconds: ((data['pending'] as Map)['seconds'] as num? ?? 300).toInt());
      _moving[router.id] = (router.host, DateTime.now().add(left));
      _goTo(data['ip'] as String);
    }
    if (status >= 300) throw RouterException(_error(status, data), status: status, code: data is Map ? data['need'] as String? : null);
    return const {'services', 'diagnose', 'notices', 'ddns', 'import', 'upgrade', 'hop', 'system', 'vpn'}.contains(op) ? _words(data) : data;
  }

  /// The router writes in Traditional Chinese: its own texts in the
  /// language in use (not the names people gave).
  static dynamic _words(dynamic v, [String? key]) => switch (v) {
    final Map<String, dynamic> m => {
      for (final e in m.entries) e.key: _words(e.value, e.key == 'name' && !m.containsKey('target') && !m.containsKey('ok') ? null : e.key),
    },
    final List<dynamic> l => [for (final e in l) _words(e, key)],
    final String s when const {'name', 'title', 'text', 'detail', 'error', 'message'}.contains(key) => trAny(s),
    _ => v,
  };

  /// The router page's own calls (see clients/openwrt/files/router.uc),
  /// with the JSON as the router sends it.
  static const ops = {
    ...{
      'system',
      'mode',
      'wifi',
      'guest',
      'confirm',
      'device_net',
      'default_mode',
      'services',
      'ports',
      'ddns',
      'diagnose',
      'fix',
      'reboot',
      'backup',
      'restore',
      'notices',
    },
    ...{'lan_net', 'dmz', 'upnp', 'routes', 'sys', 'log'},
    ...{'password', 'reset', 'import', 'vpn', 'setup', 'setup_wan', 'setup_finish'},
  };

  Future<Map<String, dynamic>> get(String op) async => (await _call('GET', op, null, const Duration(seconds: 20))) as Map<String, dynamic>;
  Future<Map<String, dynamic>> post(String op, [Map<String, Object?> body = const {}]) async =>
      // The router pushes to the phone in the app's language.
      (await _call('POST', op, op == 'notices' ? {...body, 'lang': lang.code} : body, const Duration(seconds: 40))) as Map<String, dynamic>;

  /// `vpnhub-client status --json` of the router.
  Future<Map<String, dynamic>> status() async => (await _call('GET', 'status')) as Map<String, dynamic>;
  Future<void> check() => _call('POST', 'check');

  /// Is there a VPN on this router: a hub's, or one of its own?
  static bool hasVpn(Map<String, dynamic>? s) => s?['configured'] as bool? ?? (s?['hub'] as String? ?? '').isNotEmpty;

  /// Is this router a VPN-HUB server? It is that or a client, one at a time.
  static bool isServer(Map<String, dynamic>? s) => s?['mode'] == 'server';

  /// Makes it the other one and waits until it is. [host] and [password]
  /// set a new server up.
  Future<void> become(String mode, {String? host, String? password}) async {
    var j = await post('mode', {'mode': mode, 'host': ?host, 'password': ?password});
    for (var i = 0; i < 60 && j['state'] == 'running'; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        j = await get('mode');
      } on RouterException {
        rethrow;
      } catch (_) {
        // The router's network restarts with the VPN.
      }
    }
    if (j['state'] != 'done') throw RouterException((j['error'] as String?)?.isNotEmpty == true ? j['error'] as String : tr('更改未完成，請稍後再看'));
  }

  /// Known to be outside mainland China, where the rules for its sites are
  /// of no use.
  static bool abroad(Map<String, dynamic>? s) => !const {'', 'CN'}.contains(s?['region'] as String? ?? '');

  /// Sends a change of the router's VPN ([op] `import` or `vpn`) and waits
  /// until the router has tried it. It keeps the old one when it fails.
  Future<void> changeVpn(String op, Map<String, Object?> body) async {
    var j = await post(op, body);
    if (op == 'vpn') j = {'state': 'running'};
    for (var i = 0; i < 60 && j['state'] == 'running'; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        j = await get('import');
      } on RouterException {
        rethrow;
      } catch (_) {
        // The router's network restarts with the VPN.
      }
    }
    if (j['state'] != 'done') throw RouterException((j['error'] as String?)?.isNotEmpty == true ? j['error'] as String : tr('導入未完成，請稍後再看'));
  }

  /// The places of the router's own VPN [id], or of a provider ("surfshark",
  /// "nordvpn") before there is one.
  Future<List<Map<String, dynamic>>> vpnPlaces(String id) async => ((await post('vpn', {'places': id}))['places'] as List).cast<Map<String, dynamic>>();
  Future<void> update() => _call('POST', 'update');
  Future<void> select(String node) => _call('POST', 'select', {'node': node});
  Future<void> settings(Map<String, Object> values) => _call('POST', 'settings', values);
  Future<void> unpair() => _call('POST', 'unpair');

  /// LAN devices with their mode, and the custom domain rules.
  Future<(List<LanDevice>, DomainRules, DeviceMode?)> lan() async {
    final data = (await _call('GET', 'lan')) as Map<String, dynamic>;
    final devices = ((data['devices'] as List?) ?? const []).cast<Map<String, dynamic>>().map(LanDevice.fromJson).toList();
    final mode = data['default_mode'] as String?;
    return (devices, DomainRules.fromJson(data['rules'] as Map<String, dynamic>?), mode == null ? null : DeviceMode.parse(mode));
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

/// Copies of a router's settings, kept in this app's own folder. They hold
/// the Wi-Fi password, so they never leave it.
class RouterBackups {
  RouterBackups([this.folder]);

  /// For tests; the app's support folder otherwise.
  final Directory? folder;
  static const keep = 10;

  Future<Directory> _dir() async {
    final base = folder ?? await getApplicationSupportDirectory();
    return Directory('${base.path}/router_backups').create(recursive: true);
  }

  static final _name = RegExp(r'^([0-9a-zA-Z_-]+)-([0-9]+)\.json$');

  /// Newest first: {id, router, name, model, time}.
  Future<List<Map<String, Object?>>> list() async {
    final out = <Map<String, Object?>>[];
    await for (final f in (await _dir()).list()) {
      final m = _name.firstMatch(f.uri.pathSegments.last);
      if (f is! File || m == null) continue;
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        out.add({'id': f.uri.pathSegments.last, 'router': m[1], 'name': j['name'], 'model': j['model'], 'time': int.parse(m[2]!)});
      } catch (_) {}
    }
    return out..sort((a, b) => (b['time']! as int).compareTo(a['time']! as int));
  }

  Future<void> add(String routerId, Map<String, dynamic> backup, {DateTime? at}) async {
    final d = await _dir();
    final ms = (at ?? DateTime.now()).millisecondsSinceEpoch;
    await File('${d.path}/$routerId-$ms.json').writeAsString(jsonEncode(backup), flush: true);
    for (final old in (await list()).where((b) => b['router'] == routerId).skip(keep)) {
      await remove(old['id']! as String);
    }
  }

  Future<File> _file(String id) async {
    if (!_name.hasMatch(id)) throw RouterException(tr('找不到這個備份'));
    return File('${(await _dir()).path}/$id');
  }

  Future<Map<String, dynamic>> read(String id) async {
    final f = await _file(id);
    if (!f.existsSync()) throw RouterException(tr('找不到這個備份'));
    return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
  }

  Future<void> remove(String id) async {
    final f = await _file(id);
    if (f.existsSync()) await f.delete();
  }
}
