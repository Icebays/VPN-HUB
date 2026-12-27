<p align="center">
  <a href="guide.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-en-on-dark.svg"><img src="../docs/readme/btn/lang-en-on-light.svg" height="36" alt="English"></picture></a>
  <a href="guide.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hant-dark.svg"><img src="../docs/readme/btn/lang-zh-Hant-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="guide.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hans-dark.svg"><img src="../docs/readme/btn/lang-zh-Hans-light.svg" height="36" alt="简体中文"></picture></a>
</p>

# VPN-HUB guide

Start with the [README](../README.md). This page has every option.

- **Server:** [Linux](#linux) · [Docker](#docker) · [OpenWrt](#openwrt-server) · [admin panel and commands](#panel) · [updates](#updates) · [certificates](#tls) · [passkeys](#passkey) · [DDNS](#ddns) · [Multi Hop](#multihop)
- **Apps:** [features](#apps) · [sharing with a user](#share) · [iPhone](#iphone) · [other apps](#third-party)
- **Router:** [install](#router) · [settings](#router-settings) · [its own VPN](#router-vpn) · [commands](#router-commands) · [space](#router-size)
- **Under the hood:** [port rotation](#ports) · [building](#build) · [releases](#ci) · [what is tested](#tested) · [folders](#folders)

## Server

<a id="linux"></a>

### Linux

Works on Debian, Ubuntu, CentOS, Rocky, Alma, Fedora, Arch and Alpine.

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

| Option | What it does |
|---|---|
| `--host <ip>` | Public address or domain the apps connect to. Found automatically if you leave it out |
| `--panel-port 8443` | Port of the admin panel and subscriptions |
| `--admin-pass <password>` | Admin password. A random one is made and shown if you leave it out |
| `--user <name>` | Also creates the first user |
| `--protocols vless-reality,hysteria2` | Turns on only these protocols |
| `--firewall auto\|nft\|iptables\|none` | `none` turns port rotation off and uses the internal ports |
| `--domain <domain>` | Let's Encrypt certificate for the panel. Needs port 80 |
| `--from-source` | Builds vpnhub from source. Needs Go 1.26 or later |
| `--uninstall [--purge]` | Removes it. `--purge` also deletes the data in `/etc/vpnhub` |

The service is called `vpnhub`. See it with `systemctl status vpnhub` and `journalctl -u vpnhub -f`.

**Firewall.** The installer takes care of ufw and firewalld. In your cloud provider's console, open the panel port (TCP 8443) and the whole rotation range (TCP and UDP 20000–60000).

**If the server's IP is blocked,** get a new one from your provider and change the public address in the panel's settings. Subscriptions follow by themselves.

<a id="docker"></a>

### Docker

```bash
git clone https://github.com/icebays/vpn-hub && cd vpn-hub/server/docker
docker compose up -d
docker compose logs vpnhub
docker compose exec vpnhub vpnhub user add bob
```

- Change the settings under `environment` in `docker-compose.yml` before you start it.
- The logs show the panel address and password. They are also in `data/INITIAL-CREDENTIALS.txt`.
- It needs `network_mode: host` and `NET_ADMIN`, because it sets port forwarding rules on the host.
- The image is `ghcr.io/icebays/vpn-hub`, for amd64, arm64 and armv7.
- You can update from the panel without making a new container. The new version is kept in `data/bin`. sing-box comes with the image, so update that with `docker compose pull && docker compose up -d`.

<a id="openwrt-server"></a>

### OpenWrt as the server

Needs OpenWrt 22.03 or later and a public IP, or a modem that forwards the port range to the router.

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host example.ddns.net --user alice
```

- Without `--host` it uses the public IP it finds.
- A router is either a client or a server. Both come in one package, and each keeps its own settings. Switch in the router's web page or in the app, or with `vpnhub-client mode server` and `vpnhub-client mode client`.
- Routers with very little space only get the client.
- For x86_64, aarch64, armv7, armv6, armv5, mips, mipsel, mips64, riscv64 and loongarch64.

<a id="panel"></a>

### Admin panel and commands

The panel is at `https://<server>:8443/<random path>/`. Any other path answers 404, so scanners cannot tell what it is. It shows each user's status, protocol, data use and speed, and has the QR codes and links. You can put it [behind a CDN or reverse proxy](reverse-proxy.md).

On the server itself:

| Command | What it does |
|---|---|
| `vpnhub status` | Status |
| `vpnhub user add alice --days 30` | Adds a user for 30 days |
| `vpnhub user list` | Lists users. Also `show`, `reset`, `disable`, `enable` and `del`, followed by a name |
| `vpnhub rotate` | Changes every port now. Add a protocol name for just one |
| `vpnhub passwd <password>` | Sets a new admin password |
| `vpnhub update` | Looks for a new version. `update now` installs it, `update tonight` waits until night |
| `vpnhub ddns` | DDNS status |
| `vpnhub passkey off` | Stops asking for a passkey, for when you lose yours |

<a id="updates"></a>

### Updates

- Update from the panel, the app or the command line, on Linux, Docker and OpenWrt.
- Fixes (1.2.3 to 1.2.4) install by themselves. New features (1.2 to 1.3) install between 3 and 5 in the morning. You can change this in the panel.
- If there are several new versions you can choose one. You can only go up, not back.
- Every download is checked against its SHA-256 sum, and the old program is kept as `vpnhub.old`.
- Your server can pass updates on to apps and routers that cannot reach GitHub. It does not store the files.

<a id="tls"></a>

### Certificates

The panel starts with a certificate it signs itself. The import link carries its fingerprint, so the apps still notice if someone gets in between. With a domain you can get a real one in the panel under Settings, or in the app under Manage:

- **Let's Encrypt, checked through DNS.** For Cloudflare, DNSPod, Alibaba Cloud and DuckDNS. No open port needed.
- **Let's Encrypt, checked through port 80.**
- **Your own certificate.** Paste or upload the certificate and its key.

It works at once and Let's Encrypt certificates renew by themselves. Apps that imported the server by IP keep working.

<a id="passkey"></a>

### Passkeys

You can ask for a passkey after the admin password: Face ID, Touch ID, a fingerprint, Windows Hello or a security key. It needs a domain with a valid certificate. The app asks once and then stays signed in.

<a id="ddns"></a>

### DDNS

For servers whose IP changes, such as on home broadband. The public IP is checked every 5 minutes and the domain is updated when it changes. Set it up in the panel under Settings, in LuCI under Services → VPN-HUB → DDNS, or with commands:

```bash
vpnhub ddns set --provider cloudflare --domain vpn.example.com --token <API Token> --public-host
vpnhub ddns set --provider duckdns --domain myname.duckdns.org --token <Token>
vpnhub ddns set --provider noip --domain myname.ddns.net --user <user> --pass <password>
vpnhub ddns set --provider dnspod --domain vpn.example.com --token <ID>,<Token>
vpnhub ddns set --provider aliyun --domain vpn.example.com --user <AccessKey ID> --pass <AccessKey Secret>
vpnhub ddns update
vpnhub ddns off
```

| Provider | What it needs |
|---|---|
| Cloudflare | An API token that can read the zone and edit DNS |
| DuckDNS, dynv6 | The token from their website |
| No-IP, Dynu | Your user name and password |
| DNSPod | An API token written as `ID,Token` |
| Alibaba Cloud | An AccessKey of a RAM user that only has `AliyunDNSFullAccess`. Do not use your main account's |
| Other DynDNS2 services | Update server, user name and password |
| Your own address | Any web address. `{ip}`, `{type}` and `{domain}` are filled in |

`--public-host` makes every subscription use this domain. `--ipv6` also updates the AAAA record, `--interval 10m` changes how often it checks, and `--zone example.com` names the main domain.

<a id="multihop"></a>

### Multi Hop

Users connect to your server first, and it sends their traffic out through another country.

1. In the panel's settings, add an exit: a NordVPN access token, a Surfshark private key, or any WireGuard file.
2. Turn Multi Hop on for each user who may use it.
3. In the app, the user picks the exit country, and which sites use it.

You need your own NordVPN or Surfshark account.

## App

<a id="apps"></a>

### Features

- **Smart** starts with the line that is hardest to recognise and changes only when it fails. You can also use **Lowest delay** or pick a line.
- **Pause** for 15 minutes, 30 minutes or 2 hours. On iPhone and computers the app has to stay open for it to resume by itself.
- **At home:** when you are on the Wi-Fi of a VPN-HUB router, the app pauses its own VPN, so traffic does not go through two.
- **Manage** runs your servers and routers: users, protocols, ports, updates, certificates and the admin password.
- **Restricted networks:** in places that block VPNs the app says so and marks the lines that may not work. You can still use them.
- **Chinese sites direct** keeps sites in mainland China off the VPN. You can turn it off.
- **Old versions:** an admin can set the oldest version that may connect.

| Device | Needs | Notes |
|---|---|---|
| Android | 7 or later, 64-bit | Phones, tablets and foldables |
| iPhone, iPad | iOS 16 or later | [Build it yourself](#iphone) |
| Mac | macOS 13 or later | Lives in the menu bar. Run `xattr -cr /Applications/VPN-HUB.app` before the first start |
| Windows | 10 or later | TUN mode has to run as administrator |
| Linux | A 64-bit desktop | SOCKS5 and HTTP proxy at `127.0.0.1:2080`. TUN mode asks for the root password |

On computers, choose between a system proxy, which needs no special rights, and TUN, which covers every program.

<a id="share"></a>

### Sharing with a user

- **QR code** or a `vpnhub://` link, from the user's page.
- **Share link:** a web address that opens the app and adds the server. Without the app, the page offers the download.
- **NFC:** an admin's Android phone can hand over the subscription by touch, to Android and iPhone. Both can also write the link to an NFC sticker.

<a id="iphone"></a>

### iPhone

There is no file to download. To build the app you need a Mac, Xcode and a paid Apple Developer account, because Apple only lets those use VPN features.

```bash
cd clients/flutter
ios/scripts/build-frameworks.sh
gem install xcodeproj
BUNDLE_ID=com.example.vpnhub TEAM_ID=YOURTEAMID ruby ios/scripts/setup_packet_tunnel.rb
flutter build ipa
```

On the Apple Developer website, turn on **Network Extensions** and **App Groups** (`group.BUNDLE_ID`) for both `BUNDLE_ID` and `BUNDLE_ID.PacketTunnel`.

<a id="third-party"></a>

### Other apps

Add the subscription link from the panel. The server sends the right format. You can also ask for one with `?format=clash`, `singbox` or `v2ray`.

| App | Format |
|---|---|
| Clash Verge Rev, mihomo, Stash | Clash YAML |
| sing-box, Hiddify | sing-box JSON |
| v2rayN, v2rayNG, Shadowrocket, NekoBox | V2Ray base64 |
| WireGuard | QR code in the panel, or `/s/<token>/wireguard.conf` |
| OpenVPN | `/s/<token>/openvpn.ovpn` |

These apps do not report blocked ports. They get new ports when they refresh the subscription.

## Router

<a id="router"></a>

### Install

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **Without GitHub:** the user's page in the panel has an install command that downloads through your server. Your server needs HTTPS for this.
- **Fully offline:** download the package for your router's processor from the [release page](https://github.com/icebays/vpn-hub/releases/latest), copy it to `/tmp`, unpack it and run its `install.sh`.
- **First setup:** the installer asks whether to reset the network settings. If you say yes, twice, the router opens a Wi-Fi called `VPN-HUB-Setup-XXXX`. Join it with your phone and a setup page appears. `vpnhub-client setup cancel` puts the old network back.
- **Options:** `--no-setup` skips that question, `--no-theme` leaves out the vhOS pages, and `--no-bypass` sends Chinese sites through the VPN too.

<a id="router-settings"></a>

### Settings

Open the router's address in a browser, or pair the app with the router's password or a QR code. The web pages, called vhOS, have three levels: Simple, Advanced and Expert. Expert has every original OpenWrt page. vhOS needs OpenWrt 23.05 or later.

- **Network:** broadband (DHCP, PPPoE or a fixed IP), Wi-Fi for each band, guest Wi-Fi, LAN address, DHCP, fixed addresses, port forwarding, DMZ, UPnP, static routes and DDNS.
- **Each device:** Global sends everything through the VPN, Split follows your rules, and Direct does not use the VPN. You can also pause a device or give it a schedule.
- **Domain rules:** choose sites that always or never use the VPN.
- **Chinese sites direct** can only be turned on when the router is in mainland China.
- **Safety net:** after a change to Wi-Fi or the LAN address, the old settings come back if nothing reconnects within 5 minutes.
- **Also:** backup and restore, data use, notifications, diagnostics, scheduled restarts and a reset that keeps the installed packages.

<a id="router-vpn"></a>

### The router's own VPN

The router can use these without a VPN-HUB server. You can add several and switch between them.

- **Surfshark** with a private key, or **NordVPN** with an access token. You can pick the country.
- **WireGuard or OpenVPN** files.
- **Links or subscriptions** for Shadowsocks, VLESS, VMess, Trojan, Hysteria2, TUIC and AnyTLS.

A new VPN is tested before it is used. If it does not work, the router goes back to the one before and says why. This has not been tested with real Surfshark or NordVPN accounts.

<a id="router-commands"></a>

### Commands

| Command | What it does |
|---|---|
| `vpnhub-client status` | Status |
| `vpnhub-client update` | Refreshes the subscription |
| `vpnhub-client check` | Tests the lines now |
| `vpnhub-client import '<link>'` | Adds a server |
| `vpnhub-client pair-code` | Shows a code to pair the app |
| `vpnhub-client lan` | Lists the devices at home |
| `vpnhub-client device <MAC> global` | Sets one device to `global`, `split` or `direct` |
| `vpnhub-client domain add proxy <domain>` | Always uses the VPN for a site. `direct` never does, `del` removes the rule |
| `vpnhub-client ddns` | DDNS status |
| `vpnhub-client setup` | Starts the first setup again |

<a id="router-size"></a>

### Space

The router gets a smaller sing-box with only the protocols VPN-HUB uses.

| Part | Size |
|---|---|
| sing-box | 9.5 to 12 MB, depending on the processor. The official one is 85 to 103 MB |
| `vpnhub`, server only | About 2.5 to 3 MB |
| Client and web pages | Less than 1 MB |

A router with 128 MB of memory or more is best.

## Under the hood

<a id="ports"></a>

### How port rotation works

```mermaid
flowchart LR
  A("App or router") -->|"public port, changes"| B("nftables / iptables")
  B -->|"internal port, hidden"| C("sing-box")
  C --> D("Internet")
```

1. Each protocol listens on one internal port that never changes.
2. vpnhub picks random public ports between 20000 and 60000 and forwards them to it. Changing a port only changes a firewall rule, so nobody is disconnected.
3. New ports come every 6 hours. Old ones stay open for another 48 hours.
4. Hysteria2 also uses a range of about 1,000 UDP ports and keeps hopping between them.
5. When an app reports a blocked port, the server replaces it and does not use it again for 7 days.
6. Internal ports only accept forwarded connections, so scanning them finds nothing.

All of these numbers can be changed in the panel.

<a id="build"></a>

### Building from source

```bash
# server
cd server/hub && go build -o vpnhub ./cmd/vpnhub
server/scripts/build-release.sh

# app, needs Flutter 3.50 or later; for Android also ANDROID_NDK_HOME
cd clients/flutter
scripts/fetch-cores.sh android
flutter build apk --split-per-abi --target-platform android-arm64,android-x64

# the iPhone and Mac screens with sample data, needs Xcode 26
brew install xcodegen
clients/flutter/apple/Demo/screenshots.sh out
```

<a id="ci"></a>

### Releases

- Every push runs the tests in `.github/workflows/ci.yml`: server unit and end-to-end tests, router tests on two OpenWrt versions, Flutter checks, and the iPhone and Mac screens.
- A tag such as `v1.2.3` runs `.github/workflows/release.yml`. The apps go to the `v1.2.3` release, and the server and router files to `files-v1.2.3`, which the installers use.
- Android needs one signing key for good. Make it with `sh clients/flutter/android/make-key.sh`, save it in the secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEYSTORE_PASSWORD`, and keep a backup.

<a id="tested"></a>

### What is tested

| Part | How |
|---|---|
| Server | All six protocols carry traffic before and after ports change, blocked ports are replaced, internal ports stay hidden, with nftables and iptables |
| Admin panel | In a browser: sign-in, users, QR codes, settings and updates, also behind a reverse proxy |
| Router | In OpenWrt 24.10 and 23.05 containers. **Not** on a router with real Wi-Fi |
| Android | It builds. The test suite does **not** cover the VPN on a real phone |
| iPhone, Mac | The screens run in the simulator and on macOS. The test suite does **not** cover the VPN on a real device |
| Linux | Connects and sends traffic over all six protocols |
| Windows | It builds. **Not** run on a real computer |

<a id="folders"></a>

### Folders

| Folder | What is in it |
|---|---|
| `server/hub` | The server program and admin panel (Go) |
| `server/docker`, `server/openwrt` | Docker image, OpenWrt server |
| `clients/flutter` | The apps (Flutter). The iPhone and Mac screens are SwiftUI, in `apple/VPNHubUI` |
| `clients/mobile-core` | The sing-box core for the apps |
| `clients/openwrt` | Router client, LuCI pages and the vhOS theme |
| `packaging/openwrt` | Router packages and the small sing-box |
