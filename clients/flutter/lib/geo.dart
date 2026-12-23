import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import 'i18n.dart';

/// A place by Cloudflare's trace: the country (ISO 3166) and the data
/// centre (IATA airport code) that answered.
class Spot {
  const Spot({this.country, this.colo, this.ip});
  final String? country, colo;

  /// The address Cloudflare saw. Never stored, and not part of "the same
  /// place".
  final String? ip;

  bool get known => (country ?? '').isNotEmpty || (colo ?? '').isNotEmpty;

  factory Spot.fromJson(Map<String, dynamic>? j) => Spot(country: j?['country'] as String?, colo: j?['colo'] as String?);
  Map<String, dynamic> toJson() => {'country': ?country, 'colo': ?colo};

  @override
  bool operator ==(Object other) => other is Spot && other.country == country && other.colo == colo;
  @override
  int get hashCode => Object.hash(country, colo);
}

/// Longitude and latitude in degrees.
class LatLon {
  const LatLon(this.lon, this.lat);
  final double lon, lat;
}

/// The world outline and where countries and airports are
/// (assets/map, built by tool/build_map.py from Natural Earth).
class World {
  World._(this.countries, this._places, this._airports);

  /// ISO code and its rings, each a flat [lon, lat, lon, lat …] list.
  final List<(String, List<Float32List>)> countries;

  /// Where, and the name in Traditional Chinese, Simplified Chinese and
  /// English.
  final Map<String, (LatLon, List<String>)> _places;
  final Map<String, (LatLon, String)> _airports;

  static Future<World>? _loading;

  /// Loads once; later calls get the same world.
  static Future<World> load() => _loading ??= _load();

  /// The world once [load] has finished, for code that cannot wait.
  static World? loaded;

  static Future<World> _load() async {
    final bin = await rootBundle.load('assets/map/world.bin');
    final places = jsonDecode(await rootBundle.loadString('assets/map/places.json')) as Map<String, dynamic>;
    return loaded = World._(
      _parse(bin),
      {
        for (final MapEntry(:key, :value) in (places['countries'] as Map<String, dynamic>).entries)
          key: (_at(value), [...(value as List).skip(2).cast<String>()]),
      },
      {for (final MapEntry(:key, :value) in (places['airports'] as Map<String, dynamic>).entries) key: (_at(value), value[2] as String)},
    );
  }

  static LatLon _at(dynamic v) => LatLon((v[0] as num).toDouble(), (v[1] as num).toDouble());

  static List<(String, List<Float32List>)> _parse(ByteData b) {
    if (b.lengthInBytes < 6 || String.fromCharCodes(b.buffer.asUint8List(b.offsetInBytes, 4)) != 'VHM1') {
      throw const FormatException('bad world.bin');
    }
    var o = 4;
    int u16() => b.getUint16((o += 2) - 2, Endian.little);
    int i16() => b.getInt16((o += 2) - 2, Endian.little);
    final n = u16();
    final out = <(String, List<Float32List>)>[];
    for (var c = 0; c < n; c++) {
      final code = String.fromCharCodes([b.getUint8(o), b.getUint8(o + 1)]);
      o += 2;
      final rings = <Float32List>[];
      for (var r = u16(); r > 0; r--) {
        final pts = u16();
        final ring = Float32List(pts * 2);
        for (var k = 0; k < pts * 2; k++) {
          ring[k] = i16() / 100;
        }
        rings.add(ring);
      }
      out.add((code, rings));
    }
    return out;
  }

  /// Where to put [s]: the data centre when it is in the same country (a
  /// phone in China often reaches a data centre abroad), else the country.
  LatLon? locate(Spot s) {
    final colo = s.colo == null ? null : _airports[s.colo!.toUpperCase()];
    final country = s.country == null ? null : _places[s.country!.toUpperCase()];
    if (colo != null && (country == null || colo.$2 == s.country!.toUpperCase())) return colo.$1;
    return country?.$1 ?? colo?.$1;
  }

  /// The country's name in the language in use.
  String? countryName(Spot s) {
    final code = s.country?.toUpperCase() ?? (s.colo == null ? null : _airports[s.colo!.toUpperCase()]?.$2);
    final names = _places[code]?.$2;
    if (names == null) return code;
    return switch (lang) {
      Lang.zhHant || Lang.yue => names[0],
      Lang.zhHans => names[1],
      Lang.en => names[2],
    };
  }
}

/// Reads Cloudflare's trace; null when it says nothing useful.
Spot? parseTrace(String body) {
  String? loc, colo, ip;
  for (final line in const LineSplitter().convert(body)) {
    final i = line.indexOf('=');
    if (i < 0) continue;
    final k = line.substring(0, i), v = line.substring(i + 1).trim();
    if (k == 'loc' && RegExp(r'^[A-Za-z]{2}$').hasMatch(v)) loc = v.toUpperCase();
    if (k == 'colo' && RegExp(r'^[A-Za-z]{3}$').hasMatch(v)) colo = v.toUpperCase();
    if (k == 'ip') ip = InternetAddress.tryParse(v)?.address;
  }
  final s = Spot(country: loc, colo: colo, ip: ip);
  return s.known ? s : null;
}

/// Asks Cloudflare's trace where this connection comes out. With
/// [proxyPort] the request goes through the tunnel (where the server is);
/// without it, straight out (where the phone is).
Future<Spot?> traceSpot({int? proxyPort, Duration timeout = const Duration(seconds: 8)}) async {
  final c = HttpClient()
    ..connectionTimeout = timeout
    ..userAgent = 'vpnhub-app/1.0';
  c.findProxy = (_) => proxyPort == null ? 'DIRECT' : 'PROXY 127.0.0.1:$proxyPort';
  try {
    final req = await c.getUrl(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace')).timeout(timeout);
    final resp = await req.close().timeout(timeout);
    if (resp.statusCode != 200) return null;
    final body = await resp.transform(utf8.decoder).join().timeout(timeout);
    return parseTrace(body);
  } catch (_) {
    return null;
  } finally {
    c.close(force: true);
  }
}

/// Web Mercator on a unit square (x 0..1 west to east, y 0..1 north to
/// south), cut at the latitudes of the map.
abstract final class Mercator {
  static const north = 80.0, south = -60.0;
  static final _top = _y(north), _bottom = _y(south);

  static double _y(double lat) {
    final r = lat.clamp(-85.0, 85.0) * math.pi / 180;
    return math.log(math.tan(math.pi / 4 + r / 2));
  }

  static double x(double lon) => (lon + 180) / 360;

  /// 0 at [north], 1 at [south].
  static double y(double lat) => (_top - _y(lat)) / (_top - _bottom);

  /// Height of the unit-width map.
  static double get aspect => (_top - _bottom) / (2 * math.pi);
}
