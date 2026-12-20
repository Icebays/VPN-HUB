import 'package:flutter_test/flutter_test.dart';
import 'package:vpnhub/core/nfc.dart';
import 'package:vpnhub/models.dart';
import 'package:vpnhub/server_admin.dart';

void main() {
  test('share links from the panel import the subscription', () {
    final a = Profile.fromLink('https://vpn.example.com:8443/s/AbC123/open')!;
    expect(a.subUrl, 'https://vpn.example.com:8443/s/AbC123');
    final inner = Uri.encodeComponent('vpnhub://import?url=https%3A%2F%2Fvpn.example.com%2Fs%2Ftok&name=%E9%A6%99%E6%B8%AF&fp=AB12');
    final b = Profile.fromLink('https://vpn.example.com/s/open#$inner')!;
    expect(b.subUrl, 'https://vpn.example.com/s/tok');
    expect(b.name, '香港');
    expect(b.certSha256, 'ab12');
    expect(Profile.fromLink('https://vpn.example.com/s/open#nonsense'), isNull);
    expect(Profile.fromLink('https://vpn.example.com/s/tok')!.subUrl, 'https://vpn.example.com/s/tok');
  });

  test('a passkey answer carries its ticket', () {
    const e = AdminException('x', code: 'passkey', passkeyUrl: 'https://vpn.example.com/p/passkey.html#do=login&ticket=T1ck3t&cb=vpnhub%3A%2F%2Fadmin-auth');
    expect(e.ticket, 'T1ck3t');
    expect(e.details, e.passkeyUrl);
  });

  test('stickers hold the https share link, unless the panel is self-signed', () {
    expect(stickerLink(appLink: 'vpnhub://import?url=x&name=a', openUrl: 'https://v.example.com/s/t/open'), 'https://v.example.com/s/t/open');
    expect(stickerLink(appLink: 'vpnhub://import?url=x&fp=ab&pin=cd', openUrl: 'https://1.2.3.4:8443/s/t/open'), 'vpnhub://import?url=x&fp=ab&pin=cd');
    expect(stickerLink(appLink: 'vpnhub://import?url=x'), 'vpnhub://import?url=x');
  });
}
