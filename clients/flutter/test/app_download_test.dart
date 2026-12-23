import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/models.dart';

import 'connection_info_test.dart' show PhoneCore;

void main() {
  test('the update comes through the host, and goes on after a break', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final apk = List.generate(300000, (i) => i * 7 % 251);
    final asked = <String>[];
    var refuse = false;
    final host = await HttpServer.bind('127.0.0.1', 0);
    host.listen((r) async {
      final range = r.headers.value('range');
      asked.add('${r.uri} ${range ?? '-'}');
      if (refuse) {
        r.response.statusCode = 502;
        r.response.write(jsonEncode({'error': '主機連不上 GitHub，請稍後再試'}));
        await r.response.close();
        return;
      }
      final from = range == null ? 0 : int.parse(RegExp(r'\d+').firstMatch(range)![0]!);
      if (range == null) {
        // Says it is all of it, then breaks off.
        final s = await r.response.detachSocket(writeHeaders: false);
        s.write('HTTP/1.1 200 OK\r\nContent-Length: ${apk.length}\r\n\r\n');
        s.add(apk.sublist(0, 120000));
        await s.flush();
        await s.close();
        return;
      }
      r.response
        ..statusCode = 206
        ..contentLength = apk.length - from
        ..add(apk.sublist(from));
      await r.response.close();
    });
    final dir = await Directory.systemTemp.createTemp('update');
    File('${dir.path}/VPN-HUB-3.6.1.apk').writeAsStringSync('old');
    final installed = <String>[];
    final seen = <double>[];
    final c = AppController(core: PhoneCore('android'))
      ..locate = false
      ..updateDir = (() async => dir)
      ..installApp = ((p) async => installed.add(p))
      ..profiles.add(
        Profile(id: 'a', name: 'hk', subUrl: 'http://127.0.0.1:${host.port}/s/x', nodes: [])
          ..appLatest = '3.6.2'
          ..appDirect = true,
      )
      ..activeId = 'a'
      ..version = '3.6.1';
    c.addListener(() => seen.add(c.updateProgress ?? -1));

    refuse = true;
    await c.downloadUpdate();
    expect(c.message, '主機連不上 GitHub，請稍後再試');
    expect((installed.length, c.updateProgress), (0, null));

    refuse = false;
    asked.clear();
    await c.downloadUpdate();
    expect(c.message, isNull);
    expect(asked, ['/s/x/android.apk?v=3.6.2 -', '/s/x/android.apk?v=3.6.2 bytes=120000-']);
    expect(File(installed.single).readAsBytesSync(), apk);
    expect([for (final f in dir.listSync()) f.path], installed); // nothing else is left
    expect(seen.reduce((a, b) => a > b ? a : b), 1);

    // Asked again: no second download.
    await c.downloadUpdate();
    expect((asked.length, installed.length), (2, 2));
    await host.close(force: true);
    await dir.delete(recursive: true);
  });
}
