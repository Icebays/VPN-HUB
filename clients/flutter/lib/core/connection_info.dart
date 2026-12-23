import 'dart:async';
import 'dart:io';

import '../controller.dart';
import '../geo.dart';
import '../models.dart';
import 'diagnosis.dart';
import 'vpn_core.dart';

/// Interfaces of VPN tunnels, our own among them.
final tunnelName = RegExp(r'^(tun|utun|sing|wg|ppp-vpn|vpnhub)');

/// An address and where it is: a country (ISO 3166), if known.
typedef Address = ({String? ip, String? country});

/// What the card behind the state chip on the map shows.
class ConnectionInfo {
  /// The server in use, the address websites see (null while off), and
  /// this network's own public address.
  Address host = (ip: null, country: null);
  Address? exit;
  Address own = (ip: null, country: null);

  /// This device's address on its own network (Wi-Fi, cable).
  String? lan;

  /// Bytes a second through the VPN; null while off.
  int? up, down;

  /// Still looking addresses up.
  bool loading = false;

  Map<String, Object?> toJson() {
    Map<String, Object?>? address(Address? a) =>
        a == null ? null : {'ip': a.ip, 'country': a.country, 'place': a.country == null ? null : World.loaded?.countryName(Spot(country: a.country))};
    return {'host': address(host), 'exit': address(exit), 'own': address(own), 'lan': lan, 'up': up, 'down': down, 'loading': loading};
  }
}

/// Keeps a [ConnectionInfo] while something asks for it: call [poll] about
/// every second; it stops by itself a few seconds after the last call.
class ConnectionWatch {
  ConnectionWatch(this.c, {this.trace = traceSpot, this.direct = ChannelCore.directTrace, this.interfaces = _interfaces});
  final AppController c;

  // Overridable for tests.
  final Future<Spot?> Function({int? proxyPort}) trace;
  final Future<String?> Function() direct;
  final Future<List<(String, String)>> Function() interfaces;

  final info = ConnectionInfo();
  Timer? _idle;
  StreamSubscription<(int, int)>? _traffic;
  DateTime? _lanAt, _exitTry, _ownTry;
  String? _hostName, _exitKey, _ownKey;
  int _busy = 0;

  static Future<List<(String, String)>> _interfaces() async => [
    for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
      for (final a in i.addresses) (i.name, a.address),
  ];

  ConnectionInfo poll() {
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 4), stop);
    _watchTraffic();
    unawaited(_refresh());
    return info;
  }

  void stop() {
    _idle?.cancel();
    _traffic?.cancel().ignore();
    _traffic = null;
    info
      ..up = null
      ..down = null;
  }

  void _watchTraffic() {
    if (!c.connected) {
      _traffic?.cancel().ignore();
      _traffic = null;
      info
        ..up = null
        ..down = null;
      return;
    }
    if (_traffic != null) return;
    void ended() => _traffic = null; // The next poll starts it again.
    _traffic = c.clash.traffic().listen(
      (t) => info
        ..up = t.$1
        ..down = t.$2,
      onError: (_) => ended(),
      onDone: ended,
      cancelOnError: true,
    );
  }

  static bool _due(DateTime? last, int seconds) => last == null || DateTime.now().difference(last) >= Duration(seconds: seconds);

  Future<void> _refresh() async {
    if (_due(_lanAt, 5)) {
      _lanAt = DateTime.now();
      try {
        info.lan = lanAddress(await interfaces());
      } catch (_) {}
    }
    unawaited(_host());
    if (!c.locate) return;
    unawaited(_exit());
    unawaited(_own());
  }

  Future<T> _looking<T>(Future<T> Function() f) async {
    info.loading = ++_busy > 0;
    try {
      return await f();
    } finally {
      info.loading = --_busy > 0;
    }
  }

  /// The address of the line in use: servers may be behind a name.
  Future<void> _host() async {
    final p = c.active;
    final tag = c.selectedNode == null || c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    final node = p?.nodes.where((n) => n.tag == tag).firstOrNull ?? p?.nodes.firstOrNull;
    final name = node?.host ?? (p == null ? null : Uri.tryParse(p.subUrl)?.host);
    final country = p?.location?.country;
    if (name == _hostName) {
      info.host = (ip: info.host.ip, country: country);
      return;
    }
    _hostName = name;
    final plain = name == null ? null : InternetAddress.tryParse(name);
    info.host = (ip: plain?.address, country: country);
    if (name == null || plain != null) return;
    await _looking(() async {
      try {
        final found = await InternetAddress.lookup(name).timeout(const Duration(seconds: 6));
        if (_hostName == name) info.host = (ip: found.first.address, country: country);
      } catch (_) {
        if (_hostName == name) _hostName = null; // Try again.
      }
    });
  }

  /// Where the traffic comes out, asked through the VPN.
  Future<void> _exit() async {
    final key = c.connected ? '${c.activeId}|${c.active?.hopExit?.id}|${c.settings.hopMode.name}|${c.connectedSince}' : null;
    if (key != _exitKey) {
      _exitKey = key;
      _exitTry = null;
      info.exit = key == null ? null : (ip: null, country: null);
    }
    if (key == null || !_due(_exitTry, info.exit?.ip == null ? 8 : 120)) return;
    _exitTry = DateTime.now();
    final s = await _looking(() => trace(proxyPort: c.settings.mixedPort));
    if (s != null && key == _exitKey) info.exit = (ip: s.ip, country: s.country);
  }

  /// This network's own public address, asked around the VPN.
  Future<void> _own() async {
    final key = info.lan ?? 'mobile';
    if (key != _ownKey) {
      _ownKey = key;
      _ownTry = null;
      info.own = (ip: null, country: null);
    }
    if (!_due(_ownTry, info.own.ip == null ? 8 : 120)) return;
    _ownTry = DateTime.now();
    final s = await _looking(() async {
      // On iPhone the app's own traffic goes through the tunnel, so the
      // native side asks on the Wi-Fi or mobile connection itself.
      final around = await direct();
      if (around != null) return parseTrace(around);
      final inside = switch (c.core.platform) {
        'ios' => c.status != CoreStatus.stopped && c.status != CoreStatus.error,
        'android' => false, // The app is left out of its own VPN.
        _ => c.connected && c.settings.desktopMode == DesktopMode.tun,
      };
      // Better nothing than the VPN's address.
      return inside ? null : trace();
    });
    if (s != null && key == _ownKey) info.own = (ip: s.ip, country: s.country);
  }
}

/// The device's own address among [list] (interface name and address): not
/// a tunnel's or the SIM's, and a private one first.
String? lanAddress(List<(String, String)> list) {
  final own = [
    for (final (name, address) in list)
      if (!tunnelName.hasMatch(name) && networkTypeOf([name]) != 'cellular' && !address.startsWith('169.254.')) address,
  ];
  final private = RegExp(r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)');
  return own.where(private.hasMatch).firstOrNull ?? own.firstOrNull;
}
