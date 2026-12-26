import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/controller.dart';
import 'package:vpnhub/hub_client.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/router_client.dart';

/// Pair-link parsing always runs; the live part runs against a real router
/// when `VPNHUB_ROUTER` (LAN IP) and `VPNHUB_ROUTER_PASS` are set.
void main() {
  test('pair link', () {
    final l = RouterPairLink.parse('vpnhub://router?h=192.168.8.1&id=ab12&c=ff00&n=Home%20AP')!;
    expect((l.host, l.id, l.code, l.name), ('192.168.8.1', 'ab12', 'ff00', 'Home AP'));
    expect(l.pin, isNull);
    expect(RouterPairLink.parse('vpnhub://router?h=1.1.1.1&c=x&p=abcd')!.pin, 'abcd');
    expect(RouterPairLink.parse('vpnhub://import?url=x'), isNull);
    expect(RouterPairLink.parse('vpnhub://router?id=1'), isNull);
  });

  test('backups stay on this device', () async {
    final dir = await Directory.systemTemp.createTemp('backups');
    addTearDown(() => dir.delete(recursive: true));
    final b = RouterBackups(dir);
    expect(await b.list(), isEmpty);
    for (var i = 1; i <= RouterBackups.keep + 2; i++) {
      await b.add('r1', {'vpnhub_router_backup': 1, 'name': 'Home', 'n': i}, at: DateTime.fromMillisecondsSinceEpoch(i * 1000));
    }
    await b.add('r2', {'name': 'Office'}, at: DateTime.fromMillisecondsSinceEpoch(500));
    final l = await b.list();
    expect(l.length, RouterBackups.keep + 1);
    expect((l.first['time'], l.first['name'], l.last['router']), (12000, 'Home', 'r2'));
    expect((await b.read(l.first['id']! as String))['n'], 12);
    await b.remove(l.first['id']! as String);
    expect((await b.list()).first['time'], 11000);
    await expectLater(b.read('../../etc/passwd'), throwsA(isA<RouterException>()));
  });

  test('a subscription as a link for the router', () {
    final p = Profile(id: '1', name: '我的 主機', subUrl: 'https://1.2.3.4:2096/s/TOKEN', certSha256: 'ab');
    final back = Profile.fromLink(AppController.profileLink(p, 'AbC+/='))!;
    expect((back.subUrl, back.certSha256, back.name), (p.subUrl, p.certSha256, p.name));
    expect(AppController.profileLink(p, 'AbC+/='), isNot(contains('+')));
    expect(Uri.parse(AppController.profileLink(p, 'AbC+/=')).queryParameters['pin'], 'AbC+/=');
  });

  test('public key pin of a certificate', () {
    expect(spkiPin(base64.decode(_cert)), _pin);
    expect(spkiPin(base64.decode(_rsaCert)), _rsaPin);
  });

  final host = Platform.environment['VPNHUB_ROUTER'];
  final pass = Platform.environment['VPNHUB_ROUTER_PASS'];
  test('live router', () async {
    final hello = await RouterClient.hello(host!);
    expect(hello, isNotNull);
    await expectLater(RouterClient.pair(host, password: 'wrong-$pass', device: 'test'), throwsA(isA<RouterException>()));
    final r = await RouterClient.pair(host, password: pass, device: 'flutter test');
    expect(r.token.length, 48);
    final api = RouterClient(r);
    final s = await api.status();
    expect(s['router_id'], hello!.id);
    await api.settings({'preference': 'speed'});
    expect((await api.status())['preference'], 'speed');
    // Its certificate was noted; another one is refused, and a pairing
    // from before HTTPS is moved to it.
    expect(r.pin, matches(RegExp(r'^[0-9a-f]{64}$')));
    final other = PairedRouter(id: r.id, name: r.name, host: host, token: r.token, pin: 'ab' * 32);
    await expectLater(RouterClient(other).status(), throwsA(isA<RouterException>().having((e) => e.code, 'code', 'pin')));
    var saved = 0;
    final old = PairedRouter.fromJson({...r.toJson()}..remove('pin'));
    await RouterClient(old, onChanged: () => saved++).status();
    expect((old.pin, saved), (r.pin, 1));
    expect((await api.get('system'))['lan_ip'], host);
    expect((await api.lan()).$1, isA<List<LanDevice>>());
    final (devices, _, mode) = await api.lan();
    expect((devices.isNotEmpty, mode), (true, isNotNull));
    expect(devices.first.usage('today').$1, greaterThanOrEqualTo(0));
    await expectLater(api.post('ports', {'kind': 'forward', 'proto': 'tcp', 'port': 'x'}), throwsA(isA<RouterException>()));
    await api.unpair();
    await expectLater(api.status(), throwsA(isA<RouterException>()));
  }, skip: host == null || pass == null);
}

// Self-signed certificates made for this test, and openssl's answer.
const _cert =
    'MIIBcDCCARWgAwIBAgIUfatU6WfH2vRIfh0kgaQE+icc88IwCgYIKoZIzj0EAwIwDDEKMAgGA1UEAwwBdDAgFw0yNjEyMjMwNDUzMDVaGA8yMTI2MTEyOTA0NTMwNVowDDEKMAgGA1UEAwwBdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABFT/YlUpuHY/7bmrnPPD+H8qhWOlF5XNfHfmVGfxp2yspUgb5byQ83b7Vl/HACHwvPe55XpcbrtTMcG84bDRBFejUzBRMB0GA1UdDgQWBBQGFPagYuCY/k/XD/1joDM/REwBEjAfBgNVHSMEGDAWgBQGFPagYuCY/k/XD/1joDM/REwBEjAPBgNVHRMBAf8EBTADAQH/MAoGCCqGSM49BAMCA0kAMEYCIQDZThxdtVjTeZjAEQZPMBMAZIePNw8RVIPM8f7eIU1UFwIhAJcUjMg6FX58tEDvPNzwNI0k2a0JAieSokCx1LrZ8LBs';
const _pin = 'O0k+8cwjN3OH9tTMQ6k9FFwkHsFYKrm7Le7Qt3THBCY=';
const _rsaCert =
    'MIIC+zCCAeOgAwIBAgIUHFrrVH3zL4YOWlitO6NAa6DcNI4wDQYJKoZIhvcNAQELBQAwDDEKMAgGA1UEAwwBdDAgFw0yNjEyMjMwNDUzMDZaGA8yMTI2MTEyOTA0NTMwNlowDDEKMAgGA1UEAwwBdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAIaq0vxs7nhW/rYEmAb90ofWQH3bRuYK6n8FR4+SCnsbDDcvjduO2g/PhOyHQJ3bfjYywJZXTwEiG2A5ktg0/tvEFW31cqCngH5IgcQkjTcI5J7IaXiyNFpeYsfgb8KRxJdUDBp2YEXiQjWPWczY/0835OmQbDaldwXjD0SP3hVDon8RBLcjJ3YGUM1ckmwG1Vb1B4zF6+91ymtg9kPL5ReHtb+0aKGC5Vh72TJMADdS+T45nef/LveATrZlXlqhDLX6zVSQbhJOmtLaIxhnZ5+esafH6sYa1NTHDlgw331sIyup9qGed8vA+18f5ugpgBlWda/HGGvoFSF5HjOnkAMCAwEAAaNTMFEwHQYDVR0OBBYEFOz+T4t2G2x/MYKcd+3WJ4SsadFWMB8GA1UdIwQYMBaAFOz+T4t2G2x/MYKcd+3WJ4SsadFWMA8GA1UdEwEB/wQFMAMBAf8wDQYJKoZIhvcNAQELBQADggEBAFZubohoT8SPTYgjwJg0gDc2IvoMyb6XzBIDXBjAabCV1C1Uo06nq4PTXLRWMOhsl2SQBivtTEA1olkgRrALBKVJpPCjIJNQLOitcwy5BDrplkGowo1mS6twp800PVY4T5dRgzg1tLmQuVY1lqcsRFwJDxqjujCk3Ype72rDBNi75xK/rDWAIJPIsVzWqzEjkpj58ON7tu3Jr2CiAEUMu3Wo2JEiauGq0tgaFsUE7ED99qkHsJZrRpU4EDRRF8tWrXs8AFG1OkUT/lD9Fqp1IxO4hQ5uYXUQ8VAFQ6OBXG1dR+queinMFnEactshjPfu5K3XLq6W5eJDinjXfJ77Xqw=';
const _rsaPin = 'OiFA3ObYeBlDU1z5OPWkUzTKVKtvPceQSKpQnuqHKCo=';
