<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/wordmark-dark.svg">
    <img src="design/brand/wordmark-light.svg" width="440" alt="VPN-HUB">
  </picture>
</p>

<h3 align="center">你的服务器，你的 VPN。</h3>

<p align="center">
  一行命令，把 Linux 服务器或家中的路由器变成有六种协议的 VPN。<br>手机、电脑和全屋设备，按一下就连上。
</p>

<p align="center">
  <a href="README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-en-dark.svg"><img src="docs/readme/btn/lang-en-light.svg" height="36" alt="English"></picture></a>
  <a href="README.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hant-dark.svg"><img src="docs/readme/btn/lang-zh-Hant-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="README.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hans-on-dark.svg"><img src="docs/readme/btn/lang-zh-Hans-on-light.svg" height="36" alt="简体中文"></picture></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest"><img src="https://img.shields.io/github/v/release/icebays/vpn-hub?style=flat-square&color=0f2466&label=版本" alt="最新版本"></a>
  <a href="https://github.com/icebays/vpn-hub/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/icebays/vpn-hub/ci.yml?branch=main&style=flat-square&label=测试" alt="测试"></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/android-dark.svg"><img src="docs/readme/btn/android-light.svg" height="44" alt="下载 Android 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/macos-dark.svg"><img src="docs/readme/btn/macos-light.svg" height="44" alt="下载 macOS 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/windows-dark.svg"><img src="docs/readme/btn/windows-light.svg" height="44" alt="下载 Windows 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/linux-dark.svg"><img src="docs/readme/btn/linux-light.svg" height="44" alt="下载 Linux 版"></picture></a>
  <a href="#router"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/openwrt-dark.svg"><img src="docs/readme/btn/openwrt-light.svg" height="44" alt="安装到 OpenWrt 路由器"></picture></a>
</p>

<p align="center">
  <a href="#start"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/start-zh-Hans-dark.svg"><img src="docs/readme/btn/start-zh-Hans-light.svg" height="44" alt="开始使用"></picture></a>
  <a href="docs/guide.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/guide-zh-Hans-dark.svg"><img src="docs/readme/btn/guide-zh-Hans-light.svg" height="44" alt="使用说明"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/releases-zh-Hans-dark.svg"><img src="docs/readme/btn/releases-zh-Hans-light.svg" height="44" alt="所有版本"></picture></a>
  <a href="CHANGELOG.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/changelog-zh-Hans-dark.svg"><img src="docs/readme/btn/changelog-zh-Hans-light.svg" height="44" alt="更新记录"></picture></a>
</p>

<!-- VIDEO 1 (ad-sc.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/zh-Hans/film.jpg" width="100%" alt="Windows、Android、Mac、iPhone 和 iPad 上的 VPN-HUB"></p>
<!-- END VIDEO 1 -->

## 有什么功能

<table>
<tr>
<td width="50%" valign="top"><img src="docs/readme/zh-Hans/route.jpg" alt="流量经过的路线"><br><b>每一跳都看得见</b><br>App 画出流量怎样走，每一站都有 IP 和国家。</td>
<td width="50%" valign="top"><img src="docs/readme/zh-Hans/country.jpg" alt="出口国家清单"><br><b>想在哪里，就在哪里</b><br>把 NordVPN、Surfshark 或任何 WireGuard 配置文件加到服务器，就可以在 App 选出口国家。</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/readme/zh-Hans/home.jpg" alt="全屋设备经一台路由器"><br><b>全屋都连上</b><br>一台 OpenWrt 路由器连起全屋设备，逐台选全局、分流或直连。</td>
<td width="50%" valign="top"><img src="docs/readme/zh-Hans/all.jpg" alt="VPN-HUB 的全部功能"><br><b>用手机管理</b><br>用户、端口、证书、更新和路由器设置，全部在 App 内。</td>
</tr>
</table>

**为会封锁 VPN 的网络而设**

- **端口会自己换。** 每种协议每 6 小时换一批公开端口，旧端口保留 48 小时。
- **线路会自己转。** 线路被封，App 就转用另一条并通知服务器，服务器随即换端口。
- **少做测试。** 线路用得就不测试其他线路，每 4–9 分钟只看一次，服务器较难被发现。

<a id="start"></a>

## 开始使用

### 1. 开服务器

三种方法选一种。完成后界面会显示管理面板的网址、用户名和密码。

**Linux 服务器**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

**有公网 IP 的 OpenWrt 路由器**

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)"
```

**Docker**

```bash
docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest && docker logs -f vpnhub
```

> [!IMPORTANT]
> 云端服务器要在服务商的防火墙放行 **TCP 8443** 和 **TCP + UDP 20000–60000**。

### 2. 安装 App

| 设备 | 下载 | 备注 |
|---|---|---|
| Android | [VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk) | Android 7 或以上，64 位 |
| Mac | [VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg) | macOS 13 或以上，首次打开前运行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows | [VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip) | Windows 10 或以上，解压后打开 `vpnhub.exe` |
| Linux | [VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz) | 解压后运行 `VPN-HUB/vpnhub` |
| iPhone, iPad | 暂时不提供下载 | 用 Apple Developer 账户[自行编译](docs/guide.zh-Hans.md#iphone) |

### 3. 新增用户，连接

1. 在 App 打开“管理”，按“新增服务器”，用第 1 步的网址、用户名和密码登录。
2. 新增用户，每位用户都有自己的二维码和链接。
3. 用对方的手机扫描二维码，按“连接”。

<!-- VIDEO 2 (setup-sc.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/zh-Hans/tutorial.jpg" width="100%" alt="六步设置 VPN-HUB"></p>
<!-- END VIDEO 2 -->

<a id="router"></a>

## 全屋上网

在 OpenWrt 路由器运行，把链接换成用户页上的那一条。

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **连不上 GitHub？** 管理面板的用户页有一句安装命令，经你自己的服务器下载。
- **没有 VPN-HUB 服务器？** 路由器也可以直接用 Surfshark、NordVPN、WireGuard / OpenVPN 配置文件或其他节点链接。
- **在 App 设置路由器。** Wi-Fi、宽带、访客网络、端口开放和时间表。用路由器密码或二维码配对一次就可以。

## 协议怎么选

App 会自动选择，也可以自己选。

| 协议 | 抗封锁 | 速度 | 适合 |
|---|:---:|:---:|---|
| **VLESS-Reality** | ★★★★★ | ★★★★ | 首选，看起来像浏览普通 HTTPS 网站 |
| **Hysteria2** | ★★★★ | ★★★★★ | 线路差、丢包多的网络 |
| **Shadowsocks 2022** | ★★★ | ★★★★ | 路由器和小设备 |
| **VMess-WS** | ★★★ | ★★★ | 旧款 App |
| **WireGuard** | ★ | ★★★★★ | 不封锁 VPN 的网络 |
| **OpenVPN** | ★ | ★★ | 只支持 OpenVPN 的设备 |

其他 App 也可以用：Shadowrocket、Clash、sing-box、v2rayN 等，加入管理面板上的订阅链接即可。

## 使用前要知道

- 如果服务器的 **IP** 被封，换端口没有用，要换 IP。
- WireGuard 和 OpenVPN 容易被识别，在封锁 VPN 的地区不要依赖它们。
- 没有 VPN 可以保证永远不会被封。
- App 有英文、繁体中文、简体中文和广东话。管理面板和路由器网页是繁体中文。
- 请遵守你和服务器所在地的法律。

## 界面

<table>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-home.png" alt="路由器首页"><br>路由器</td>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-devices.png" alt="路由器设备页"><br>家中设备</td>
</tr>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/panel/desk-users.png" alt="管理面板的用户页"><br>管理面板</td>
<td align="center" width="50%"><img src="docs/screenshots/app/ios-connected.png" width="150" alt="iPhone"> <img src="docs/screenshots/app/android-home.png" width="152" alt="Android"><br>iPhone, Android</td>
</tr>
</table>

[看全部界面](docs/screenshots.zh-Hans.md)

## 更多

| | |
|---|---|
| [使用说明](docs/guide.zh-Hans.md) | 全部选项和命令、DDNS、证书、多跳、从源码编译 |
| [更新记录](CHANGELOG.md) | 每个版本的改动 |
| [CDN 和反向代理](docs/reverse-proxy.md) | 把管理面板放在 Cloudflare、nginx 或 Caddy 后面 |
| [隐私](PRIVACY.md) | App 保存和传送什么资料 |

## 致谢

[sing-box](https://github.com/SagerNet/sing-box) (GPL-3.0) · [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) (MIT) · [Natural Earth](https://www.naturalearthdata.com/) · [sing-geosite](https://github.com/SagerNet/sing-geosite) · [sing-geoip](https://github.com/SagerNet/sing-geoip) · [Flagpack](https://github.com/Yummygum/flagpack-core) (MIT) · [Inter](https://github.com/rsms/inter) (OFL) · [Simple Icons](https://github.com/simple-icons/simple-icons) (CC0)

影片音乐：人声取自 Wilkins 等人的 [VocalSet](https://zenodo.org/records/1193957)（CC BY 4.0，有改动），乐器取自 VSCO 2 Community Edition（CC0）。
