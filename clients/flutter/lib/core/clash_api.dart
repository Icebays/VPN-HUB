import 'dart:convert';
import 'dart:io';

/// Minimal client for sing-box's Clash-compatible controller
/// (`experimental.clash_api`), used for latency tests and node selection.
class ClashApi {
  ClashApi(this.secret, {this.port = 9090});

  static const testUrl = 'https://www.gstatic.com/generate_204';

  final String secret;
  final int port;

  Future<dynamic> _call(String method, String path, {Object? body, Duration timeout = const Duration(seconds: 8)}) async {
    final c = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final req = await c.openUrl(method, Uri.parse('http://127.0.0.1:$port$path')).timeout(timeout);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final resp = await req.close().timeout(timeout);
      final text = await resp.transform(utf8.decoder).join();
      if (resp.statusCode >= 300) throw HttpException('clash api ${resp.statusCode}: $text');
      return text.isEmpty ? null : jsonDecode(text);
    } finally {
      c.close(force: true);
    }
  }

  /// Currently selected member of a selector / urltest group.
  Future<String?> now(String group) async {
    final j = await _call('GET', '/proxies/${Uri.encodeComponent(group)}') as Map<String, dynamic>;
    return j['now'] as String?;
  }

  Future<void> select(String group, String name) => _call('PUT', '/proxies/${Uri.encodeComponent(group)}', body: {'name': name});

  /// Bytes sent and received a second through the core, once a second.
  Stream<(int up, int down)> traffic() async* {
    final c = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final req = await c.getUrl(Uri.parse('http://127.0.0.1:$port/traffic')).timeout(const Duration(seconds: 5));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
      final resp = await req.close().timeout(const Duration(seconds: 5));
      if (resp.statusCode != 200) throw HttpException('clash api ${resp.statusCode}');
      await for (final line in resp.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.trim().isEmpty) continue;
        final j = jsonDecode(line) as Map<String, dynamic>;
        yield ((j['up'] as num?)?.toInt() ?? 0, (j['down'] as num?)?.toInt() ?? 0);
      }
    } finally {
      c.close(force: true);
    }
  }

  /// Ends every open connection; apps open new ones through the current
  /// line. A failure is ignored: the line has changed all the same.
  Future<void> closeConnections() async {
    try {
      await _call('DELETE', '/connections');
    } catch (_) {}
  }

  /// Round-trip delay through a node in ms, or null when it failed.
  ///
  /// [url] must be https: sing-box silently replaces http URLs with its
  /// default test URL.
  Future<int?> delay(String name, {String url = testUrl, int timeoutMs = 6000}) async {
    try {
      final j = await _call(
        'GET',
        '/proxies/${Uri.encodeComponent(name)}/delay?timeout=$timeoutMs&url=${Uri.encodeComponent(url)}',
        timeout: Duration(milliseconds: timeoutMs + 3000),
      ) as Map<String, dynamic>;
      final d = (j['delay'] as num?)?.toInt();
      return (d == null || d <= 0) ? null : d;
    } catch (_) {
      return null;
    }
  }
}
