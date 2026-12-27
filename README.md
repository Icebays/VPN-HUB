<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/wordmark-dark.svg">
    <img src="design/brand/wordmark-light.svg" width="440" alt="VPN-HUB">
  </picture>
</p>

<h3 align="center">Your own server. Your own VPN.</h3>

<p align="center">
  One command turns a Linux server or a home router into a VPN with six protocols.<br>Your phone, computer and whole home connect with one tap.
</p>

<p align="center">
  <a href="README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-en-on-dark.svg"><img src="docs/readme/btn/lang-en-on-light.svg" height="36" alt="English"></picture></a>
  <a href="README.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hant-dark.svg"><img src="docs/readme/btn/lang-zh-Hant-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="README.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hans-dark.svg"><img src="docs/readme/btn/lang-zh-Hans-light.svg" height="36" alt="简体中文"></picture></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest"><img src="https://img.shields.io/github/v/release/icebays/vpn-hub?style=flat-square&color=0f2466&label=version" alt="Latest version"></a>
  <a href="https://github.com/icebays/vpn-hub/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/icebays/vpn-hub/ci.yml?branch=main&style=flat-square&label=tests" alt="Tests"></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/android-dark.svg"><img src="docs/readme/btn/android-light.svg" height="44" alt="Download for Android"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/macos-dark.svg"><img src="docs/readme/btn/macos-light.svg" height="44" alt="Download for macOS"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/windows-dark.svg"><img src="docs/readme/btn/windows-light.svg" height="44" alt="Download for Windows"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/linux-dark.svg"><img src="docs/readme/btn/linux-light.svg" height="44" alt="Download for Linux"></picture></a>
  <a href="#router"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/openwrt-dark.svg"><img src="docs/readme/btn/openwrt-light.svg" height="44" alt="Install on an OpenWrt router"></picture></a>
</p>

<p align="center">
  <a href="#start"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/start-en-dark.svg"><img src="docs/readme/btn/start-en-light.svg" height="44" alt="Get started"></picture></a>
  <a href="docs/guide.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/guide-en-dark.svg"><img src="docs/readme/btn/guide-en-light.svg" height="44" alt="Guide"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/releases-en-dark.svg"><img src="docs/readme/btn/releases-en-light.svg" height="44" alt="Releases"></picture></a>
  <a href="CHANGELOG.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/changelog-en-dark.svg"><img src="docs/readme/btn/changelog-en-light.svg" height="44" alt="Changelog"></picture></a>
</p>

<!-- VIDEO 1 (ad-en.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/en/film.jpg" width="100%" alt="VPN-HUB on Windows, Android, Mac, iPhone and iPad"></p>
<!-- END VIDEO 1 -->

## What you get

<table>
<tr>
<td width="50%" valign="top"><img src="docs/readme/en/route.jpg" alt="The path of your traffic"><br><b>See every hop</b><br>The app draws the path your traffic takes, with the IP and country of every stop.</td>
<td width="50%" valign="top"><img src="docs/readme/en/country.jpg" alt="The list of exit countries"><br><b>Choose where you appear</b><br>Add NordVPN, Surfshark or any WireGuard file to your server, then pick the exit country in the app.</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/readme/en/home.jpg" alt="Every device at home, through one router"><br><b>Cover your whole home</b><br>An OpenWrt router connects every device. Set each one to Global, Split or Direct.</td>
<td width="50%" valign="top"><img src="docs/readme/en/all.jpg" alt="Everything VPN-HUB can do"><br><b>Run it from your phone</b><br>Users, ports, certificates, updates and router settings are all in the app.</td>
</tr>
</table>

**Made for networks that block VPNs**

- **Ports that move.** Every protocol gets new public ports every 6 hours. The old ones keep working for 48 hours.
- **Lines that switch.** If a line is blocked, the app moves to another one and tells the server, which replaces the port.
- **Few test connections.** While a line works, the app only looks at it every 4 to 9 minutes, so the server is harder to notice.

<a id="start"></a>

## Get started

### 1. Start your server

Run one of these. At the end it shows the address of your admin panel, the user name and the password.

**Linux server**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

**OpenWrt router with a public IP**

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)"
```

**Docker**

```bash
docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest && docker logs -f vpnhub
```

> [!IMPORTANT]
> On a cloud server, open **TCP 8443** and **TCP + UDP 20000–60000** in the provider's firewall.

### 2. Install the app

| Device | Download | Note |
|---|---|---|
| Android | [VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk) | Android 7 or later, 64-bit |
| Mac | [VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg) | macOS 13 or later. Run `xattr -cr /Applications/VPN-HUB.app` before you open it the first time |
| Windows | [VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip) | Windows 10 or later. Unzip it and open `vpnhub.exe` |
| Linux | [VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz) | Unpack it and run `VPN-HUB/vpnhub` |
| iPhone, iPad | No download yet | [Build it yourself](docs/guide.md#iphone) with an Apple Developer account |

### 3. Add a user and connect

1. In the app, open **Manage**, choose **Add a server** and sign in with the address, user name and password from step 1.
2. Add a user. Each user gets a QR code and a link.
3. Scan the code with the other phone and tap **Connect**.

<!-- VIDEO 2 (setup-en.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/en/tutorial.jpg" width="100%" alt="Set up VPN-HUB in six steps"></p>
<!-- END VIDEO 2 -->

<a id="router"></a>

## Connect your whole home

Run this on an OpenWrt router. Replace the link with the one from your user's page.

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **No access to GitHub?** Your user's page in the admin panel has a command that installs through your own server.
- **No VPN-HUB server?** The router can also use Surfshark, NordVPN, a WireGuard or OpenVPN file, or other node links by itself.
- **Router settings in the app.** Wi-Fi, broadband, guest network, port forwarding and schedules. Pair once with the router's password or a QR code.

## Which protocol to use

The app picks one for you. You can also choose by hand.

| Protocol | Hard to block | Speed | Best for |
|---|:---:|:---:|---|
| **VLESS-Reality** | ★★★★★ | ★★★★ | First choice. It looks like a visit to an ordinary HTTPS site |
| **Hysteria2** | ★★★★ | ★★★★★ | Poor connections with packet loss |
| **Shadowsocks 2022** | ★★★ | ★★★★ | Routers and small devices |
| **VMess-WS** | ★★★ | ★★★ | Older apps |
| **WireGuard** | ★ | ★★★★★ | Networks that do not block VPNs |
| **OpenVPN** | ★ | ★★ | Devices that only support OpenVPN |

Other apps work too: Shadowrocket, Clash, sing-box, v2rayN and more can use the subscription link from the admin panel.

## Good to know

- New ports do not help if the server's **IP address** is blocked. You then need a new IP.
- WireGuard and OpenVPN are easy to recognise. Do not rely on them in places that block VPNs.
- No VPN can promise that it will never be blocked.
- The apps are in English, Traditional Chinese, Simplified Chinese and Cantonese. The admin panel and the router's web pages are in Traditional Chinese.
- Follow the laws of the places where you and your server are.

## Screens

<table>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-home.png" alt="Router home page"><br>Router</td>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-devices.png" alt="Router devices page"><br>Devices at home</td>
</tr>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/panel/desk-users.png" alt="Admin panel, users"><br>Admin panel</td>
<td align="center" width="50%"><img src="docs/screenshots/app/ios-connected.png" width="150" alt="iPhone"> <img src="docs/screenshots/app/android-home.png" width="152" alt="Android"><br>iPhone, Android</td>
</tr>
</table>

[See all screens](docs/screenshots.md)

## More

| | |
|---|---|
| [Guide](docs/guide.md) | Every option and command, DDNS, certificates, Multi Hop, building from source |
| [Changelog](CHANGELOG.md) | What changed in each version (Traditional Chinese) |
| [CDN and reverse proxy](docs/reverse-proxy.md) | The admin panel behind Cloudflare, nginx or Caddy (Traditional Chinese) |
| [Privacy](PRIVACY.md) | What the app stores and sends |

## Credits

[sing-box](https://github.com/SagerNet/sing-box) (GPL-3.0) · [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) (MIT) · [Natural Earth](https://www.naturalearthdata.com/) · [sing-geosite](https://github.com/SagerNet/sing-geosite) · [sing-geoip](https://github.com/SagerNet/sing-geoip) · [Flagpack](https://github.com/Yummygum/flagpack-core) (MIT) · [Inter](https://github.com/rsms/inter) (OFL) · [Simple Icons](https://github.com/simple-icons/simple-icons) (CC0)

Music in the videos: singing from [VocalSet](https://zenodo.org/records/1193957) by Wilkins et al. (CC BY 4.0), changed by us, and instruments from VSCO 2 Community Edition (CC0).
