import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'app_version.dart';
import 'core/vpn_core.dart';
import 'geo.dart';
import 'models.dart';
import 'i18n.dart';

/// Talks to a VPN-HUB subscription endpoint.
///
/// Self-signed hubs are pinned by the certificate SHA-256 carried in the
/// `vpnhub://import` link, so no CA is trusted blindly. When the VPN is up
/// requests are first sent through the local proxy so a blocked hub
/// address can still be reached through the tunnel.
class HubClient {
  HubClient(this.profile, {this.proxyPort});

  final Profile profile;

  /// Local mixed (HTTP/SOCKS) port of the running core, if connected.
  final int? proxyPort;

  HttpClient _client({required bool viaProxy}) {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'vpnhub-app/${appVersion.isEmpty ? 'dev' : appVersion}';
    if (viaProxy && proxyPort != null) {
      c.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
    } else {
      c.findProxy = (_) => 'DIRECT';
    }
    final pin = profile.certSha256;
    if (pin != null) {
      c.badCertificateCallback = (X509Certificate cert, String host, int port) => sha256.convert(cert.der).toString() == pin;
    }
    return c;
  }

  Future<String> _request(String method, Uri uri, {Object? body}) async {
    Object? lastError;
    for (final viaProxy in [if (proxyPort != null) true, false]) {
      final client = _client(viaProxy: viaProxy);
      try {
        final req = await client.openUrl(method, uri).timeout(const Duration(seconds: 15));
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final resp = await req.close().timeout(const Duration(seconds: 20));
        final text = await resp.transform(utf8.decoder).join();
        if (resp.statusCode == 404) {
          throw HubException(tr('訂閱不存在或已停用（404）'));
        }
        if (resp.statusCode >= 300) {
          String? msg;
          try {
            final e = (jsonDecode(text) as Map)['error'];
            if (e is String && e.isNotEmpty) msg = e;
          } catch (_) {}
          if (msg != null) throw HubException(trAny(msg));
          throw HubException(tr('伺服器錯誤 {}: {}', [resp.statusCode, text]));
        }
        return text;
      } on HubException {
        rethrow;
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    throw HubException(tr('無法連接訂閱伺服器：{}', [lastError]));
  }

  /// Downloads the Android app [version] through the hub into [to], and
  /// goes on where an earlier try stopped. [onProgress]: 0 to 1.
  Future<void> downloadApp(String version, File to, void Function(double) onProgress) async {
    final part = File('${to.path}.part');
    final uri = Uri.parse('${profile.subUrl}/android.apk').replace(queryParameters: {'v': version});
    Object? lastError;
    // A line that breaks goes on from there; three times without a byte
    // more is enough.
    for (var idle = 0; idle < 3;) {
      final viaProxy = proxyPort != null && idle.isEven;
      final had = await part.exists() ? await part.length() : 0;
      final client = _client(viaProxy: viaProxy);
      IOSink? out;
      var got = had;
      try {
        final req = await client.getUrl(uri).timeout(const Duration(seconds: 15));
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        if (had > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$had-');
        final resp = await req.close().timeout(const Duration(seconds: 45));
        if (resp.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
          await part.delete(); // not a part of this file
          idle++;
          continue;
        }
        if (resp.statusCode != HttpStatus.ok && resp.statusCode != HttpStatus.partialContent) {
          String? msg;
          try {
            msg = (jsonDecode(await resp.transform(utf8.decoder).join()) as Map)['error'] as String?;
          } catch (_) {}
          throw HubException(msg == null ? tr('伺服器錯誤 {}: {}', [resp.statusCode, '']) : trAny(msg));
        }
        final goesOn = resp.statusCode == HttpStatus.partialContent;
        if (!goesOn) got = 0;
        final total = resp.contentLength < 0 ? null : got + resp.contentLength;
        out = part.openWrite(mode: goesOn ? FileMode.append : FileMode.write);
        await out.addStream(
          resp.timeout(const Duration(seconds: 45)).map((b) {
            got += b.length;
            if (total != null) onProgress(got / total);
            return b;
          }),
        );
        await out.close();
        out = null;
        if (total == null || got == total) {
          await part.rename(to.path);
          return;
        }
      } on HubException {
        rethrow;
      } catch (e) {
        lastError = e;
      } finally {
        try {
          await out?.close();
        } catch (_) {}
        client.close(force: true);
      }
      idle = got > had ? 0 : idle + 1;
    }
    throw HubException(tr('下載失敗：{}', [lastError ?? '']));
  }

  /// The hub's public key as a router pins it (curl's `sha256//…`), read
  /// from the certificate this profile pins; null without one.
  Future<String?> publicKeyPin() async {
    final want = profile.certSha256;
    if (want == null) return null;
    Object? lastError;
    for (final viaProxy in [if (proxyPort != null) true, false]) {
      String? pin;
      final client = _client(viaProxy: viaProxy)
        ..badCertificateCallback = (cert, _, _) {
          if (sha256.convert(cert.der).toString() != want) return false;
          pin = spkiPin(cert.der);
          return true;
        };
      try {
        final req = await client.openUrl('GET', Uri.parse('${profile.subUrl}/info')).timeout(const Duration(seconds: 15));
        final resp = await req.close().timeout(const Duration(seconds: 15));
        await resp.drain<void>();
        // Null: a certificate this device trusts by itself has taken over.
        return pin;
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    throw HubException(tr('無法連接訂閱伺服器：{}', [lastError]));
  }

  /// Downloads a full sing-box profile for this device.
  Future<String> fetchConfig({required String platform, required String mode, required bool bypassCN, required int mixedPort, required String apiSecret}) {
    final uri = Uri.parse(profile.subUrl).replace(
      queryParameters: {
        'format': 'singbox',
        'platform': platform,
        'mode': mode,
        'bypass': bypassCN ? '1' : '0',
        'port': '$mixedPort',
        'clash_api': '1',
        'secret': apiSecret,
      },
    );
    return _request('GET', uri);
  }

  /// Refreshes nodes / expiry / rotation time of the profile in place.
  Future<void> refreshInfo() async {
    final text = await _request('GET', Uri.parse('${profile.subUrl}/info'));
    final j = jsonDecode(text) as Map<String, dynamic>;
    profile
      ..name = (j['name'] as String?) ?? profile.name
      ..nodes = ((j['nodes'] as List?) ?? []).map((e) => NodeInfo.fromJson(e as Map<String, dynamic>)).toList()
      ..expiresAt = DateTime.tryParse(j['expires_at'] as String? ?? '')
      ..nextRotation = DateTime.tryParse(j['next_rotation'] as String? ?? '')
      ..updateHours = (j['update_interval_hours'] as num?)?.toInt() ?? 1
      ..location = j['location'] is Map<String, dynamic> ? Spot.fromJson(j['location'] as Map<String, dynamic>) : profile.location
      ..updatedAt = DateTime.now();
    _readHop(j['hop']);
    final a = j['app'] is Map ? j['app'] as Map : const {};
    String? entry(String key) => a[key] is String && (a[key] as String).isNotEmpty ? a[key] as String : null;
    final url = entry(ChannelCore.apple ? 'ios' : (Platform.isAndroid ? 'android' : 'desktop'));
    profile
      ..appLatest = entry('latest')
      ..appMin = entry(ChannelCore.apple ? 'min_ios' : 'min')
      ..appUrl = url != null && url.startsWith('https://') ? url : null
      ..appDirect = Platform.isAndroid && a['direct'] == true;
  }

  void _readHop(Object? h) {
    if (h is Map<String, dynamic> && h['enabled'] == true) {
      profile
        ..hopEnabled = true
        ..hopExit = h['exit'] is Map<String, dynamic> ? HopExit.fromJson(h['exit'] as Map<String, dynamic>) : null;
    } else {
      profile
        ..hopEnabled = false
        ..hopExit = null;
    }
  }

  /// Every exit this user may pick (Multi Hop).
  Future<List<HopExit>> hopExits() async {
    final j = jsonDecode(await _request('GET', Uri.parse('${profile.subUrl}/hop'))) as Map<String, dynamic>;
    _readHop(j);
    return [for (final e in (j['exits'] as List?) ?? const []) HopExit.fromJson(e as Map<String, dynamic>)];
  }

  /// Picks the exit ("" for none).
  Future<void> setHopExit(String id) async {
    final j = jsonDecode(await _request('PUT', Uri.parse('${profile.subUrl}/hop'), body: {'exit': id})) as Map<String, dynamic>;
    _readHop(j);
  }

  /// Tells the hub a node's port looks blocked. Returns true if rotated.
  /// Reports something blocked (`kind`: port, protocol or server).
  /// Returns whether the hub rotated ports in response.
  Future<bool> report({required String kind, String? proto, int port = 0, String? network, String? detail}) async {
    final text = await _request(
      'POST',
      Uri.parse('${profile.subUrl}/report'),
      body: {'kind': kind, 'proto': ?proto, if (port > 0) 'port': port, 'network': ?network, 'detail': ?detail},
    );
    final j = jsonDecode(text) as Map<String, dynamic>;
    return j['rotated'] == true;
  }
}

class HubException implements Exception {
  const HubException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// base64(SHA-256(SubjectPublicKeyInfo)) of a DER certificate.
String spkiPin(List<int> der) {
  // One element: (where its content starts, where it ends).
  (int, int) element(int at) {
    var len = der[at + 1], start = at + 2;
    if (len & 0x80 != 0) {
      final n = len & 0x7f;
      len = 0;
      for (var i = 0; i < n; i++) {
        len = len << 8 | der[start + i];
      }
      start += n;
    }
    return (start, start + len);
  }

  // Certificate > TBSCertificate > [version], serial, signature, issuer,
  // validity, subject, subjectPublicKeyInfo.
  var at = element(element(0).$1).$1;
  if (der[at] == 0xa0) at = element(at).$2;
  for (var i = 0; i < 5; i++) {
    at = element(at).$2;
  }
  return base64.encode(sha256.convert(der.sublist(at, element(at).$2)).bytes);
}
