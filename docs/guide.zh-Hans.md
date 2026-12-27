<p align="center">
  <a href="guide.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-en-dark.svg"><img src="../docs/readme/btn/lang-en-light.svg" height="36" alt="English"></picture></a>
  <a href="guide.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hant-dark.svg"><img src="../docs/readme/btn/lang-zh-Hant-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="guide.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hans-on-dark.svg"><img src="../docs/readme/btn/lang-zh-Hans-on-light.svg" height="36" alt="简体中文"></picture></a>
</p>

# VPN-HUB 使用说明

先看 [README](../README.zh-Hans.md)，这里是全部选项。

- **服务器：** [Linux](#linux) · [Docker](#docker) · [OpenWrt](#openwrt-server) · [管理面板和命令](#panel) · [更新](#updates) · [证书](#tls) · [通行密钥](#passkey) · [DDNS](#ddns) · [多跳](#multihop)
- **App：** [功能](#apps) · [分享给用户](#share) · [iPhone](#iphone) · [其他 App](#third-party)
- **路由器：** [安装](#router) · [设置](#router-settings) · [路由器自己的 VPN](#router-vpn) · [命令](#router-commands) · [容量](#router-size)
- **技术细节：** [端口轮换](#ports) · [编译](#build) · [发布](#ci) · [测试范围](#tested) · [目录](#folders)

## 服务器

<a id="linux"></a>

### Linux

支持 Debian、Ubuntu、CentOS、Rocky、Alma、Fedora、Arch 和 Alpine。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

| 选项 | 说明 |
|---|---|
| `--host <ip>` | App 连接的公开地址或域名，不填会自动检测 |
| `--panel-port 8443` | 管理面板和订阅的端口 |
| `--admin-pass <password>` | 管理员密码，不填会随机生成并显示 |
| `--user <name>` | 同时创建第一位用户 |
| `--protocols vless-reality,hysteria2` | 只启用这些协议 |
| `--firewall auto\|nft\|iptables\|none` | `none` 不做端口转发，直接用内部端口 |
| `--domain <domain>` | 面板使用 Let's Encrypt 证书，需要开放 80 端口 |
| `--from-source` | 从源码编译 vpnhub，需要 Go 1.26 或以上 |
| `--uninstall [--purge]` | 卸载，`--purge` 同时删除 `/etc/vpnhub` 的资料 |

服务名称是 `vpnhub`，用 `systemctl status vpnhub` 和 `journalctl -u vpnhub -f` 查看。

**防火墙。** 安装脚本会处理 ufw 和 firewalld。云端服务商的安全组要自己放行：面板端口（TCP 8443）和整个轮换范围（TCP 和 UDP 20000–60000）。

**服务器 IP 被封时，** 在云服务商换一个 IP，再到面板“设置”改公开地址，订阅会自动更新。

<a id="docker"></a>

### Docker

```bash
git clone https://github.com/icebays/vpn-hub && cd vpn-hub/server/docker
docker compose up -d
docker compose logs vpnhub
docker compose exec vpnhub vpnhub user add bob
```

- 启动前可以在 `docker-compose.yml` 的 `environment` 改设置。
- 面板网址和密码会在日志显示，也存放在 `data/INITIAL-CREDENTIALS.txt`。
- 需要 `network_mode: host` 和 `NET_ADMIN`，因为要在宿主机设置端口转发。
- 镜像是 `ghcr.io/icebays/vpn-hub`，支持 amd64、arm64 和 armv7。
- 可以在面板直接更新，不用重建容器，新版本存放在 `data/bin`。sing-box 跟随镜像，要用 `docker compose pull && docker compose up -d` 更新。

<a id="openwrt-server"></a>

### 用 OpenWrt 做服务器

需要 OpenWrt 22.03 或以上，并且有公网 IP，或者由上级光猫把端口范围转发过来。

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host example.ddns.net --user alice
```

- 不填 `--host` 就用检测到的公网 IP。
- 一台路由器只可以用作客户端或服务器其中一种。两者是同一个安装包，设置各自保留。在路由器网页或 App 切换，或者用 `vpnhub-client mode server` 和 `vpnhub-client mode client`。
- 空间太小的路由器只会安装客户端。
- 支持 x86_64、aarch64、armv7、armv6、armv5、mips、mipsel、mips64、riscv64 和 loongarch64。

<a id="panel"></a>

### 管理面板和命令

面板在 `https://<服务器>:8443/<随机路径>/`，其他路径一律响应 404，避免被扫描识别。面板显示每位用户的状态、协议、用量和速度，也有二维码和链接。可以[放在 CDN 或反向代理后面](reverse-proxy.md)。

在服务器上可以用命令：

| 命令 | 说明 |
|---|---|
| `vpnhub status` | 状态 |
| `vpnhub user add alice --days 30` | 新增用户，30 天后到期 |
| `vpnhub user list` | 列出用户。另有 `show`、`reset`、`disable`、`enable`、`del`，后面加用户名 |
| `vpnhub rotate` | 立即更换所有端口，加上协议名称就只换一种 |
| `vpnhub passwd <password>` | 重设管理员密码 |
| `vpnhub update` | 检查新版本。`update now` 立即安装，`update tonight` 在凌晨安装 |
| `vpnhub ddns` | DDNS 状态 |
| `vpnhub passkey off` | 关闭登录时的通行密钥，丢失时用 |

<a id="updates"></a>

### 更新

- Linux、Docker 和 OpenWrt 都可以在面板、App 或用命令更新。
- 修正版（1.2.3 到 1.2.4）会自动安装，功能更新（1.2 到 1.3）在凌晨 3 至 5 时安装，可以在面板更改。
- 有几个新版本时可以选要哪一个，只可以升级，不可以装回旧版。
- 每次都会核对 SHA-256，旧程序保留为 `vpnhub.old`。
- App 和路由器连不上 GitHub 时，可以经你的服务器下载更新，服务器不会保存文件。

<a id="tls"></a>

### 证书

面板默认用自签证书，导入链接内有证书指纹，所以 App 仍然可以察觉中间人。有域名的话，可以在面板“设置”或 App“管理”换成正式证书：

- **Let's Encrypt，用 DNS 验证。** 支持 Cloudflare、DNSPod、阿里云和 DuckDNS，不用开端口。
- **Let's Encrypt，用 80 端口验证。**
- **自己的证书。** 粘贴或上传证书和私钥。

立即生效，Let's Encrypt 证书会自动续期。用 IP 导入的 App 不受影响。

<a id="passkey"></a>

### 通行密钥

管理员密码之后可以再要求通行密钥：Face ID、Touch ID、指纹、Windows Hello 或实体密钥。需要域名和有效证书。App 确认一次之后就保持登录。

<a id="ddns"></a>

### DDNS

适合 IP 会变的服务器，例如家用宽带。每 5 分钟检查公网 IP，有变就更新域名。可以在面板“设置”、LuCI“服务 → VPN-HUB → DDNS”或用命令设置：

```bash
vpnhub ddns set --provider cloudflare --domain vpn.example.com --token <API Token> --public-host
vpnhub ddns set --provider duckdns --domain myname.duckdns.org --token <Token>
vpnhub ddns set --provider noip --domain myname.ddns.net --user <user> --pass <password>
vpnhub ddns set --provider dnspod --domain vpn.example.com --token <ID>,<Token>
vpnhub ddns set --provider aliyun --domain vpn.example.com --user <AccessKey ID> --pass <AccessKey Secret>
vpnhub ddns update
vpnhub ddns off
```

| 服务商 | 需要 |
|---|---|
| Cloudflare | 有“Zone:Read”和“DNS:Edit”权限的 API Token |
| DuckDNS, dynv6 | 网站上的 Token |
| No-IP, Dynu | 账户用户名和密码 |
| DNSPod | `ID,Token` 格式的 API Token |
| 阿里云 | RAM 子用户的 AccessKey，只给 `AliyunDNSFullAccess` 权限，不要用主账户的 |
| 其他 DynDNS2 服务 | 更新服务器、用户名和密码 |
| 自定义网址 | 任何网址，`{ip}`、`{type}` 和 `{domain}` 会被替换 |

`--public-host` 会令所有订阅改用这个域名。`--ipv6` 同时更新 AAAA 记录，`--interval 10m` 改检查间隔，`--zone example.com` 指定主域名。

<a id="multihop"></a>

### 多跳

用户先连到你的服务器，再由服务器经另一个国家出去。

1. 在面板“设置”加入出口：NordVPN 存取令牌、Surfshark 私钥，或任何 WireGuard 配置文件。
2. 逐位用户开启多跳。
3. 用户在 App 选出口国家，以及哪些网站经多跳。

需要你自己的 NordVPN 或 Surfshark 账户。

## App

<a id="apps"></a>

### 功能

- **智能选择** 由最难被识别的线路开始用，连不上才换。也可以用“最低延迟”或自己选线路。
- **暂停** 15 分钟、30 分钟或 2 小时。iPhone 和电脑要保持 App 打开才会自动恢复。
- **在家中：** 连上 VPN-HUB 路由器的 Wi-Fi 时，App 会暂停本机的 VPN，避免重复。
- **管理** 可以控制服务器和路由器：用户、协议、端口、更新、证书和管理员密码。
- **受限制网络：** 在会封锁 VPN 的地区，App 会提示并标示可能用不到的线路，仍然可以选用。
- **国内网站直连** 令中国内地网站不经 VPN，可以关闭。
- **旧版 App：** 管理员可以设置最低版本，太旧的要更新才能连接。

| 设备 | 系统要求 | 备注 |
|---|---|---|
| Android | 7 或以上，64 位 | 手机、平板和折叠手机 |
| iPhone, iPad | iOS 16 或以上 | [自行编译](#iphone) |
| Mac | macOS 13 或以上 | 在菜单栏使用，首次打开前运行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows | 10 或以上 | TUN 模式要以系统管理员身份运行 |
| Linux | 64 位桌面 | SOCKS5 / HTTP 代理在 `127.0.0.1:2080`，TUN 模式会要求 root 密码 |

电脑可以选“系统代理”（不用管理员权限）或“TUN 全局”（包括所有程序）。

<a id="share"></a>

### 分享给用户

- **二维码** 或 `vpnhub://` 链接，在用户页取得。
- **分享链接：** 一条网址，一按就打开 App 并加入服务器，未安装 App 就转到下载。
- **NFC：** 管理员的 Android 手机可以一碰就把订阅传给 Android 或 iPhone。两者都可以把链接写入 NFC 贴纸。

<a id="iphone"></a>

### iPhone

暂时不提供安装文件。自行编译需要 Mac、Xcode 和付费的 Apple Developer 账户，因为 Apple 只准这类账户使用 VPN 功能。

```bash
cd clients/flutter
ios/scripts/build-frameworks.sh
gem install xcodeproj
BUNDLE_ID=com.example.vpnhub TEAM_ID=YOURTEAMID ruby ios/scripts/setup_packet_tunnel.rb
flutter build ipa
```

在 Apple Developer 网站，为 `BUNDLE_ID` 和 `BUNDLE_ID.PacketTunnel` 启用 **Network Extensions** 和 **App Groups**（`group.BUNDLE_ID`）。

<a id="third-party"></a>

### 其他 App

加入面板上的订阅链接，服务器会自动给出合适的格式，也可以用 `?format=clash`、`singbox` 或 `v2ray` 指定。

| App | 格式 |
|---|---|
| Clash Verge Rev, mihomo, Stash | Clash YAML |
| sing-box, Hiddify | sing-box JSON |
| v2rayN, v2rayNG, Shadowrocket, NekoBox | V2Ray base64 |
| WireGuard | 面板上的二维码，或 `/s/<token>/wireguard.conf` |
| OpenVPN | `/s/<token>/openvpn.ovpn` |

这些 App 不会上报被封的端口，更新订阅时就会拿到新端口。

## 路由器

<a id="router"></a>

### 安装

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **连不上 GitHub：** 面板的用户页有一句经服务器下载的安装命令，服务器要有 HTTPS。
- **完全离线：** 在[发布页](https://github.com/icebays/vpn-hub/releases/latest)下载路由器 CPU 对应的安装包，上传到 `/tmp`，解压后运行内附的 `install.sh`。
- **首次设置：** 安装后会问要不要重设网络设置。答 Yes 两次后，路由器会开一个 `VPN-HUB-Setup-XXXX` Wi-Fi，手机连上就弹出设置网页。`vpnhub-client setup cancel` 可以恢复旧网络。
- **选项：** `--no-setup` 不问首次设置，`--no-theme` 不安装 vhOS 界面，`--no-bypass` 令国内网站也经 VPN。

<a id="router-settings"></a>

### 设置

在浏览器打开路由器的地址，或者用路由器密码、二维码配对 App。路由器网页叫 vhOS，分“简易”、“进阶”和“高级”，“高级”是 OpenWrt 全部原有页面。vhOS 需要 OpenWrt 23.05 或以上。

- **网络：** 宽带（DHCP、PPPoE 或固定 IP）、每个频段的 Wi-Fi、访客 Wi-Fi、内网 IP、DHCP、固定 IP、端口开放、DMZ、UPnP、静态路由和 DDNS。
- **逐台设备：** “全局”全部经 VPN，“分流”跟你的规则，“直连”不用 VPN。也可以暂停上网或设时间表。
- **域名规则：** 指定哪些网站一定经或一定不经 VPN。
- **国内网站直连** 只有路由器在中国境内时才可以开。
- **自动恢复：** 更改 Wi-Fi 或内网 IP 后，5 分钟内没有设备连回来就会恢复。
- **其他：** 备份恢复、用量、通知、诊断、定时重启，以及保留软件包的重设。

<a id="router-vpn"></a>

### 路由器自己的 VPN

不用 VPN-HUB 服务器，路由器也可以直接用以下 VPN，可以加几个再切换。

- **Surfshark**（私钥）或 **NordVPN**（存取令牌），可以选地区。
- **WireGuard 或 OpenVPN** 配置文件。
- **链接或订阅**：Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 和 AnyTLS。

新加的 VPN 会先测试，用不到就换回原本的，并写明原因。这部分未用真的 Surfshark 和 NordVPN 账户测试。

<a id="router-commands"></a>

### 命令

| 命令 | 说明 |
|---|---|
| `vpnhub-client status` | 状态 |
| `vpnhub-client update` | 更新订阅 |
| `vpnhub-client check` | 立即测试线路 |
| `vpnhub-client import '<link>'` | 加入服务器 |
| `vpnhub-client pair-code` | 显示 App 配对码 |
| `vpnhub-client lan` | 列出家中设备 |
| `vpnhub-client device <MAC> global` | 把一台设备设为 `global`、`split` 或 `direct` |
| `vpnhub-client domain add proxy <domain>` | 网站一定经 VPN。`direct` 是一定不经，`del` 删除规则 |
| `vpnhub-client ddns` | DDNS 状态 |
| `vpnhub-client setup` | 重新进行首次设置 |

<a id="router-size"></a>

### 容量

路由器用精简版 sing-box，只包含用到的协议。

| 部分 | 大小 |
|---|---|
| sing-box | 9.5–12 MB，取决于 CPU。官方版是 85–103 MB |
| `vpnhub`，只有服务器需要 | 约 2.5–3 MB |
| 客户端和网页 | 少于 1 MB |

建议路由器有 128 MB 或以上内存。

## 技术细节

<a id="ports"></a>

### 端口轮换怎样运作

```mermaid
flowchart LR
  A("App 或路由器") -->|"公开端口，会更换"| B("nftables / iptables")
  B -->|"内部端口，对外隐藏"| C("sing-box")
  C --> D("互联网")
```

1. 每种协议有一个固定的内部端口。
2. vpnhub 在 20000–60000 随机挑选公开端口，转发到内部端口。换端口只是改防火墙规则，不会断线。
3. 每 6 小时换新端口，旧端口再保留 48 小时。
4. Hysteria2 另外用一段约 1,000 个的 UDP 端口，连线期间不断跳转。
5. App 上报端口被封，服务器就会更换，并在 7 天内不再使用它。
6. 内部端口只接受转发的连接，直接扫描不会有响应。

以上数值都可以在面板更改。

<a id="build"></a>

### 从源码编译

```bash
# 服务器
cd server/hub && go build -o vpnhub ./cmd/vpnhub
server/scripts/build-release.sh

# App，需要 Flutter 3.50 或以上，Android 另需 ANDROID_NDK_HOME
cd clients/flutter
scripts/fetch-cores.sh android
flutter build apk --split-per-abi --target-platform android-arm64,android-x64

# iPhone 和 Mac 界面，用示范资料，需要 Xcode 26
brew install xcodegen
clients/flutter/apple/Demo/screenshots.sh out
```

<a id="ci"></a>

### 发布

- 每次推送都会运行 `.github/workflows/ci.yml` 的测试：服务器单元和端到端测试、两个 OpenWrt 版本的路由器测试、Flutter 检查，以及 iPhone 和 Mac 界面。
- 推送 `v1.2.3` 这样的 tag 会运行 `.github/workflows/release.yml`。App 放在 `v1.2.3` 发布页，服务器和路由器文件放在 `files-v1.2.3`，由安装命令使用。
- Android 要一直用同一条签名 key。用 `sh clients/flutter/android/make-key.sh` 生成，加到 `ANDROID_KEYSTORE_BASE64` 和 `ANDROID_KEYSTORE_PASSWORD` 两个 secrets，并且备份好。

<a id="tested"></a>

### 测试范围

| 部分 | 怎样测试 |
|---|---|
| 服务器 | 六种协议在换端口前后都可以传输，被封端口会更换，内部端口隐藏，nftables 和 iptables 都测试 |
| 管理面板 | 用浏览器测试登录、用户、二维码、设置和更新，包括经反向代理 |
| 路由器 | 在 OpenWrt 24.10 和 23.05 容器运行，**未在** 有真 Wi-Fi 的路由器测试 |
| Android | 可以编译，测试**不包括**真机上的 VPN |
| iPhone, Mac | 界面在模拟器和 macOS 运行，测试**不包括**真机上的 VPN |
| Linux | 连接并用六种协议传输 |
| Windows | 可以编译，**未在** 实机运行 |

<a id="folders"></a>

### 目录

| 目录 | 内容 |
|---|---|
| `server/hub` | 服务器程序和管理面板（Go） |
| `server/docker`, `server/openwrt` | Docker 镜像、OpenWrt 服务器 |
| `clients/flutter` | App（Flutter），iPhone 和 Mac 界面是 SwiftUI，在 `apple/VPNHubUI` |
| `clients/mobile-core` | App 用的 sing-box 核心 |
| `clients/openwrt` | 路由器客户端、LuCI 页面和 vhOS 主题 |
| `packaging/openwrt` | 路由器安装包和精简版 sing-box |
