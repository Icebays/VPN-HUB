import 'dart:async';
import 'dart:io';

import '../controller.dart';
import '../geo.dart';
import '../i18n.dart';
import '../models.dart';
import 'diagnosis.dart';
import 'vpn_core.dart';

/// Interfaces of VPN tunnels, our own among them.
final tunnelName = RegExp(r'^(tun|utun|sing|wg|ppp-vpn|vpnhub)');

/// An address and where it is: a country (ISO 3166), if known.
typedef Address = ({String? ip, String? country});

/// How traffic goes on from a stop of the path: inside the VPN's
/// encryption, on through Multi Hop, or as it is.
enum Leg { sealed, hop, plain }

/// One stop on the way of this device's traffic, first to last.
class Stop {
  const Stop(this.kind, this.title, {this.address, this.leg, this.note});

  /// `device`, `network`, `host`, `exit` or `web`.
  final String kind;
  final String title;

  /// Null where there is none to show (the internet).
  final Address? address;

  /// The way to the next stop, and what to write beside it; null at the
  /// end, and for a host traffic does not go through now.
  final Leg? leg;
  final String? note;
}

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

  /// The way the traffic goes now. While off, the host comes last, by
  /// itself: nothing goes there.
  List<Stop> path({required bool on, bool hopping = false, String? line}) {
    final device = (ip: lan, country: null);
    if (!on) {
      return [
        Stop('device', tr('這部裝置'), address: device, leg: Leg.plain),
        Stop('network', tr('本機網絡 IP'), address: own, leg: Leg.plain, note: tr('直連')),
        Stop('web', tr('互聯網')),
        Stop('host', tr('主機 IP'), address: host),
      ];
    }
    // Without an exit elsewhere, the host is where traffic comes out.
    final same = !hopping && exit?.ip != null && exit?.ip == host.ip;
    return [
      Stop('device', tr('這部裝置'), address: device, leg: Leg.sealed),
      Stop('network', tr('本機網絡 IP'), address: own, leg: Leg.sealed, note: line),
      if (same)
        Stop('host', tr('主機和出口 IP'), address: host, leg: Leg.plain)
      else ...[
        Stop('host', tr('主機 IP'), address: host, leg: hopping ? Leg.hop : Leg.plain, note: hopping ? tr('多跳') : null),
        Stop('exit', tr('出口 IP'), address: exit, leg: Leg.plain),
      ],
      Stop('web', tr('互聯網')),
    ];
  }

  Map<String, Object?> toJson(List<Stop> path) => {
    'path': [
      for (final s in path)
        {
          'kind': s.kind,
          'title': s.title,
          'ip': s.address?.ip,
          'country': s.address?.country,
          'place': placeName(s.address?.country),
          'leg': s.leg?.name,
          'note': s.note,
        },
    ],
    'up': up,
    'down': down,
    'loading': loading,
  };
}

/// The country's name in the language in use, once the map is loaded.
String? placeName(String? country) => country == null ? null : World.loaded?.countryName(Spot(country: country)) ?? country;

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

  /// The way traffic goes now, for the card.
  List<Stop> get path {
    final line = _node;
    return info.path(on: c.connected, hopping: c.hopping, line: line == null ? null : NodeInfo.protoLabel(line.proto));
  }

  /// The line in use.
  NodeInfo? get _node {
    final tag = c.selectedNode == null || c.selectedNode == 'auto' ? c.autoNode : c.selectedNode;
    return c.active?.nodes.where((n) => n.tag == tag).firstOrNull;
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
    final node = _node ?? p?.nodes.firstOrNull;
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
    final s = await _looking(() => ownSpot(c, trace: trace, direct: direct));
    if (s != null && key == _ownKey) info.own = (ip: s.ip, country: s.country);
  }
}

/// Where this network is, asked around the VPN; null when that is not
/// possible: better nothing than the VPN's address.
Future<Spot?> ownSpot(
  AppController c, {
  Future<Spot?> Function({int? proxyPort}) trace = traceSpot,
  Future<String?> Function() direct = ChannelCore.directTrace,
}) async {
  // With Apple's tunnel the app's own traffic goes through it, so the
  // native side asks on the Wi-Fi or mobile connection itself.
  final around = await direct();
  if (around != null) return parseTrace(around);
  final inside = switch (c.core.platform) {
    'ios' || 'macos' when c.core.platform == 'ios' || ChannelCore.macTunnel => c.status != CoreStatus.stopped && c.status != CoreStatus.error,
    'android' => false, // The app is left out of its own VPN.
    _ => c.connected && c.settings.desktopMode == DesktopMode.tun,
  };
  return inside ? null : trace();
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
