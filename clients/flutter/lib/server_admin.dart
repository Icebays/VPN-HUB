import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'i18n.dart';

/// A VPN-HUB server (Linux, Docker or OpenWrt) the app manages with the
/// admin's user name and password, through the same API as its panel.
///
/// Only the sign-in token is kept, never the password: the server gives
/// the app a 90-day token (older servers 12 hours), and changing the admin
/// password ends it.
class AdminServer {
  AdminServer({required this.id, required this.name, required this.url, required this.username, required this.token, this.expires, this.certSha256});

  final String id;
  String name;

  /// The panel's address, e.g. `https://203.0.113.10:8443/abc123`.
  final String url;
  String username;
  String token;
  DateTime? expires;

  /// SHA-256 (hex) of a self-signed panel certificate the user trusted.
  String? certSha256;

  bool get expired => expires != null && DateTime.now().isAfter(expires!);

  factory AdminServer.fromJson(Map<String, dynamic> j) => AdminServer(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    url: j['url'] as String,
    username: j['username'] as String? ?? '',
    token: j['token'] as String? ?? '',
    expires: DateTime.tryParse(j['expires'] as String? ?? ''),
    certSha256: j['cert'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'username': username,
    'token': token,
    'expires': ?expires?.toIso8601String(),
    'cert': ?certSha256,
  };

  /// A stable id for a panel address.
  static String idFor(String url) => sha256.convert(utf8.encode(url)).toString().substring(0, 16);
}

class AdminException implements Exception {
  const AdminException(this.message, {this.code, this.fingerprint, this.passkeyUrl});
  final String message;

  /// `expired`: sign in again; `untrusted`: a certificate to confirm;
  /// `passkey`: the password was right, now the passkey in the browser.
  final String? code;

  /// With `untrusted`: the certificate's SHA-256 (hex).
  final String? fingerprint;

  /// With `passkey`: the panel's passkey page to open in the browser
  /// (its `#ticket=` is what [AdminClient.waitPasskey] waits on).
  final String? passkeyUrl;

  /// The ticket in [passkeyUrl].
  String? get ticket => passkeyUrl == null ? null : Uri.splitQueryString(Uri.parse(passkeyUrl!).fragment)['ticket'];

  /// What the native side gets as the error's details.
  String? get details => fingerprint ?? passkeyUrl;

  @override
  String toString() => message;
}

class AdminClient {
  AdminClient(this.server, {this.proxyPort});

  final AdminServer server;

  /// Local mixed port of the running core, if connected: the panel may be
  /// blocked where the device is.
  final int? proxyPort;

  /// The panel address from what the user typed or pasted: adds https://,
  /// drops a trailing slash, the page's `#…` part and a pasted `/api/…`.
  static String normalize(String input) {
    var t = input.trim();
    if (t.isEmpty) throw AdminException(tr('請輸入面板網址'));
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || (u.scheme != 'http' && u.scheme != 'https')) {
      throw AdminException(tr('面板網址不正確，例如 https://203.0.113.10:8443/xxxx/'));
    }
    var path = u.path;
    final api = path.indexOf('/api/');
    if (api >= 0) path = path.substring(0, api);
    if (path.endsWith('/index.html')) path = path.substring(0, path.length - '/index.html'.length);
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: path).toString();
  }

  /// Signs in and returns the server to keep. [pin]: a certificate the
  /// user trusted (or the one from an imported subscription). Throws
  /// `passkey` when the panel wants its passkey next.
  static Future<AdminServer> login(String url, String username, String password, {String? pin, int? proxyPort}) async {
    final c = _draft(url, username, pin, proxyPort);
    final j = await c._send('POST', '/api/login', body: {'username': username.trim(), 'password': password, 'app': true}, auth: false) as Map<String, dynamic>;
    return c._signedIn(j);
  }

  /// Signs in with a one-time code: an "add to the app" link from the
  /// panel, or the code the passkey page returns.
  static Future<AdminServer> codeLogin(String url, String code, {String? pin, int? proxyPort}) async {
    final c = _draft(url, '', pin, proxyPort);
    final j = await c._send('POST', '/api/login/code', body: {'code': code}, auth: false) as Map<String, dynamic>;
    return c._signedIn(j);
  }

  /// Waits while the browser checks the passkey for [ticket], then signs in.
  static Future<AdminServer> waitPasskey(String url, String ticket, {String? pin, int? proxyPort, Duration timeout = const Duration(minutes: 5)}) async {
    final c = _draft(url, '', pin, proxyPort);
    final end = DateTime.now().add(timeout);
    while (true) {
      final j = await c._send('POST', '/api/login/poll', body: {'ticket': ticket}, auth: false) as Map<String, dynamic>;
      if (j['pending'] != true) return c._signedIn(j);
      if (DateTime.now().isAfter(end)) throw AdminException(tr('等候通行密鑰逾時，請再登入一次'));
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  static AdminClient _draft(String url, String username, String? pin, int? proxyPort) {
    final base = normalize(url);
    final draft = AdminServer(id: AdminServer.idFor(base), name: Uri.parse(base).host, url: base, username: username.trim(), token: '', certSha256: pin);
    return AdminClient(draft, proxyPort: proxyPort);
  }

  Future<AdminServer> _signedIn(Map<String, dynamic> j) async {
    final draft = server;
    if (j['passkey_required'] == true) {
      throw AdminException(tr('請用通行密鑰確認身份'), code: 'passkey', passkeyUrl: j['passkey_url'] as String?);
    }
    draft
      ..token = j['token'] as String? ?? ''
      ..expires = DateTime.tryParse(j['expires'] as String? ?? '');
    final user = j['user'] as String?;
    if (user != null && user.isNotEmpty) draft.username = user;
    if (draft.token.isEmpty) throw AdminException(tr('伺服器沒有回應登入資料，請確認這是 VPN-HUB 面板網址'));
    try {
      final st = await call('GET', '/api/status') as Map<String, dynamic>;
      final name = (st['name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) draft.name = name;
    } catch (_) {}
    return draft;
  }

  /// Set when the server handed a fresh token (it renews them while the
  /// app uses them): the caller saves the server.
  bool renewed = false;

  /// Calls the panel API; returns the decoded JSON.
  Future<Object?> call(String method, String path, [Object? body]) async {
    final r = await _send(method, path, body: body);
    return path.startsWith('/api/tls') ? _said(r) : r;
  }

  /// What the server says about its certificate, in the app's language.
  static Object? _said(Object? v, [String key = '']) => switch (v) {
    final Map<String, dynamic> m => {for (final e in m.entries) e.key: _said(e.value, e.key)},
    final String s when const {'step', 'error', 'why', 'warning'}.contains(key) => trAny(s),
    _ => v,
  };

  /// A PNG (QR codes).
  Future<Uint8List> bytes(String path) async => await _send('GET', path, raw: true) as Uint8List;

  HttpClient _client({required bool viaProxy, required void Function(String fp) seen}) {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..userAgent = 'vpnhub-app/1.0';
    c.findProxy = (_) => viaProxy && proxyPort != null ? 'PROXY 127.0.0.1:$proxyPort' : 'DIRECT';
    c.badCertificateCallback = (X509Certificate cert, String host, int port) {
      final fp = sha256.convert(cert.der).toString();
      seen(fp);
      return server.certSha256 != null && fp == server.certSha256;
    };
    return c;
  }

  Future<Object?> _send(String method, String path, {Object? body, bool auth = true, bool raw = false}) async {
    if (auth && server.token.isEmpty) throw AdminException(tr('請先登入'), code: 'expired');
    final uri = Uri.parse('${server.url}$path');
    Object? lastError;
    String? untrusted;
    for (final viaProxy in [if (proxyPort != null) true, false]) {
      final client = _client(viaProxy: viaProxy, seen: (fp) => untrusted = fp);
      try {
        final req = await client.openUrl(method, uri).timeout(const Duration(seconds: 15));
        if (auth) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${server.token}');
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final resp = await req.close().timeout(const Duration(seconds: 25));
        final data = await resp.fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d)).timeout(const Duration(seconds: 25));
        final bytes = data.takeBytes();
        final fresh = resp.headers.value('x-vh-token');
        if (fresh != null && fresh.isNotEmpty && auth) {
          server
            ..token = fresh
            ..expires = DateTime.tryParse(resp.headers.value('x-vh-expires') ?? '') ?? server.expires;
          renewed = true;
        }
        if (resp.statusCode >= 300) {
          String? msg;
          try {
            msg = (jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)['error'] as String?;
          } catch (_) {}
          if (resp.statusCode == 401 && auth) {
            throw AdminException(tr('登入已過期或管理員密碼已更改，請再輸入密碼'), code: 'expired');
          }
          if (resp.statusCode == 401 && path.startsWith('/api/login/')) {
            throw AdminException(_chinese(msg) ?? tr('連結已失效，請在面板再產生一個'));
          }
          if (resp.statusCode == 404 && path.startsWith('/api/login')) {
            throw AdminException(tr('找不到面板：請貼上完整的面板網址（包括最後那段隨機路徑）'));
          }
          throw AdminException(_chinese(msg) ?? tr('伺服器錯誤 {}', [resp.statusCode]));
        }
        if (raw) return bytes;
        if (bytes.isEmpty) return null;
        try {
          return jsonDecode(utf8.decode(bytes));
        } on FormatException {
          throw AdminException(tr('這不是 VPN-HUB 面板的回應，請確認網址'));
        }
      } on AdminException {
        rethrow;
      } on HandshakeException catch (e) {
        if (untrusted != null && server.certSha256 != untrusted) {
          throw AdminException(tr('這部伺服器使用自簽憑證。確認指紋與安裝時顯示的相同才信任。'), code: 'untrusted', fingerprint: untrusted);
        }
        lastError = e;
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    throw AdminException(tr('無法連接伺服器：{}', [_short(lastError)]));
  }

  static String _short(Object? e) {
    final s = '$e';
    if (s.contains('timed out') || e is TimeoutException) return tr('連線逾時');
    if (s.contains('Connection refused')) return tr('連線被拒絕（端口或防火牆）');
    if (s.contains('Failed host lookup')) return tr('找不到這個網址');
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  /// The server's English errors the user can act on.
  static String? _chinese(String? m) {
    if (m == null) return null;
    final map = {
      'wrong username or password': tr('用戶名或密碼錯誤'),
      'too many attempts, try later': tr('嘗試次數太多，請稍後再試'),
      'new password must be at least 8 characters': tr('新密碼最少 8 個字元'),
      'current password is wrong': tr('目前的密碼錯誤'),
      'name is required': tr('請輸入名稱'),
      'updates are not available': tr('這個安裝方式不能在面板更新'),
      'link expired': tr('連結已失效或已用過，請在面板再產生一個'),
      'sign-in expired': tr('登入已逾時，請再輸入一次密碼'),
      'add a passkey first': tr('請先新增通行密鑰'),
      'passkey not found': tr('找不到這個通行密鑰'),
      '需要網域': tr('需要網域和有效憑證'),
    };
    for (final MapEntry(:key, :value) in map.entries) {
      if (m.startsWith(key)) return value;
    }
    if (m.contains('already exists')) return tr('已有同名用戶');
    return trAny(m);
  }
}
