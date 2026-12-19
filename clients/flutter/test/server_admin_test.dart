import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/server_admin.dart';

/// A panel on localhost: /p/api/login and /p/api/status.
Future<HttpServer> fakePanel() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    final res = req.response..headers.contentType = ContentType.json;
    if (req.uri.path == '/p/api/login') {
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (j['username'] == 'admin' && j['password'] == 'secret-pass' && j['app'] == true) {
        res.write(jsonEncode({'token': 'tok', 'expires': DateTime.now().add(const Duration(days: 90)).toUtc().toIso8601String()}));
      } else {
        res.statusCode = 401;
        res.write(jsonEncode({'error': 'wrong username or password'}));
      }
    } else if (req.uri.path == '/p/api/status') {
      if (req.headers.value('authorization') == 'Bearer tok') {
        res.write(jsonEncode({'name': '香港 HKT', 'version': 'v3.2.0'}));
      } else {
        res.statusCode = 401;
        res.write(jsonEncode({'error': 'unauthorized'}));
      }
    } else {
      res.statusCode = 404;
    }
    await res.close();
  });
  return server;
}

void main() {
  test('normalize panel addresses', () {
    expect(AdminClient.normalize('203.0.113.10:8443/abc/'), 'https://203.0.113.10:8443/abc');
    expect(AdminClient.normalize('https://vpn.example.com/abc/#/users'), 'https://vpn.example.com/abc');
    expect(AdminClient.normalize('http://10.0.0.1:8443/abc/api/status'), 'http://10.0.0.1:8443/abc');
    expect(() => AdminClient.normalize(''), throwsA(isA<AdminException>()));
  });

  test('sign in keeps a token and the server name', () async {
    final panel = await fakePanel();
    addTearDown(() => panel.close(force: true));
    final url = 'http://127.0.0.1:${panel.port}/p/';
    final s = await AdminClient.login(url, 'admin', 'secret-pass');
    expect(s.url, 'http://127.0.0.1:${panel.port}/p');
    expect(s.name, '香港 HKT');
    expect(s.token, 'tok');
    expect(s.expired, isFalse);
    expect(s.toJson().containsKey('password'), isFalse);
    expect(jsonEncode(s.toJson()).contains('secret-pass'), isFalse);

    await expectLater(
      AdminClient.login(url, 'admin', 'nope'),
      throwsA(isA<AdminException>().having((e) => e.message, 'message', '用戶名或密碼錯誤')),
    );

    s.token = 'old';
    await expectLater(
      AdminClient(s).call('GET', '/api/status'),
      throwsA(isA<AdminException>().having((e) => e.code, 'code', 'expired')),
    );
  });
}
