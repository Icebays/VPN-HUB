<p align="center">
  <a href="guide.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-en-dark.svg"><img src="../docs/readme/btn/lang-en-light.svg" height="36" alt="English"></picture></a>
  <a href="guide.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hant-on-dark.svg"><img src="../docs/readme/btn/lang-zh-Hant-on-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="guide.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/readme/btn/lang-zh-Hans-dark.svg"><img src="../docs/readme/btn/lang-zh-Hans-light.svg" height="36" alt="简体中文"></picture></a>
</p>

# VPN-HUB 使用說明

先看 [README](../README.zh-Hant.md)，這裏是全部選項。

- **伺服器：** [Linux](#linux) · [Docker](#docker) · [OpenWrt](#openwrt-server) · [管理面板和指令](#panel) · [更新](#updates) · [證書](#tls) · [通行密鑰](#passkey) · [DDNS](#ddns) · [多跳](#multihop)
- **App：** [功能](#apps) · [分享給用戶](#share) · [iPhone](#iphone) · [其他 App](#third-party)
- **路由器：** [安裝](#router) · [設定](#router-settings) · [路由器自己的 VPN](#router-vpn) · [指令](#router-commands) · [容量](#router-size)
- **技術細節：** [端口輪換](#ports) · [編譯](#build) · [發佈](#ci) · [測試範圍](#tested) · [目錄](#folders)

## 伺服器

<a id="linux"></a>

### Linux

支援 Debian、Ubuntu、CentOS、Rocky、Alma、Fedora、Arch 和 Alpine。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

| 選項 | 說明 |
|---|---|
| `--host <ip>` | App 連接的公開地址或網域，不填會自動偵測 |
| `--panel-port 8443` | 管理面板和訂閱的端口 |
| `--admin-pass <password>` | 管理員密碼，不填會隨機產生並顯示 |
| `--user <name>` | 同時建立第一位用戶 |
| `--protocols vless-reality,hysteria2` | 只啟用這些協議 |
| `--firewall auto\|nft\|iptables\|none` | `none` 不做端口轉發，直接用內部端口 |
| `--domain <domain>` | 面板使用 Let's Encrypt 證書，需要開放 80 端口 |
| `--from-source` | 從源碼編譯 vpnhub，需要 Go 1.26 或以上 |
| `--uninstall [--purge]` | 解除安裝，`--purge` 同時刪除 `/etc/vpnhub` 的資料 |

服務名稱是 `vpnhub`，用 `systemctl status vpnhub` 和 `journalctl -u vpnhub -f` 查看。

**防火牆。** 安裝腳本會處理 ufw 和 firewalld。雲端服務商的安全組要自己放行：面板端口（TCP 8443）和整個輪換範圍（TCP 和 UDP 20000–60000）。

**伺服器 IP 被封時，** 在雲服務商換一個 IP，再到面板「設定」改公開地址，訂閱會自動更新。

<a id="docker"></a>

### Docker

```bash
git clone https://github.com/icebays/vpn-hub && cd vpn-hub/server/docker
docker compose up -d
docker compose logs vpnhub
docker compose exec vpnhub vpnhub user add bob
```

- 啟動前可以在 `docker-compose.yml` 的 `environment` 改設定。
- 面板網址和密碼會在日誌顯示，也存放在 `data/INITIAL-CREDENTIALS.txt`。
- 需要 `network_mode: host` 和 `NET_ADMIN`，因為要在宿主機設定端口轉發。
- 映像是 `ghcr.io/icebays/vpn-hub`，支援 amd64、arm64 和 armv7。
- 可以在面板直接更新，不用重建容器，新版本存放在 `data/bin`。sing-box 跟隨映像，要用 `docker compose pull && docker compose up -d` 更新。

<a id="openwrt-server"></a>

### 用 OpenWrt 做伺服器

需要 OpenWrt 22.03 或以上，並且有公網 IP，或者由上層光貓把端口範圍轉發過來。

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host example.ddns.net --user alice
```

- 不填 `--host` 就用偵測到的公網 IP。
- 一部路由器只可以用作客戶端或伺服器其中一種。兩者是同一個安裝包，設定各自保留。在路由器網頁或 App 切換，或者用 `vpnhub-client mode server` 和 `vpnhub-client mode client`。
- 空間太小的路由器只會安裝客戶端。
- 支援 x86_64、aarch64、armv7、armv6、armv5、mips、mipsel、mips64、riscv64 和 loongarch64。

<a id="panel"></a>

### 管理面板和指令

面板在 `https://<伺服器>:8443/<隨機路徑>/`，其他路徑一律回應 404，避免被掃描識別。面板顯示每位用戶的狀態、協議、用量和速度，也有二維碼和連結。可以[放在 CDN 或反向代理後面](reverse-proxy.md)。

在伺服器上可以用指令：

| 指令 | 說明 |
|---|---|
| `vpnhub status` | 狀態 |
| `vpnhub user add alice --days 30` | 新增用戶，30 天後到期 |
| `vpnhub user list` | 列出用戶。另有 `show`、`reset`、`disable`、`enable`、`del`，後面加用戶名 |
| `vpnhub rotate` | 立即更換所有端口，加上協議名稱就只換一種 |
| `vpnhub passwd <password>` | 重設管理員密碼 |
| `vpnhub update` | 檢查新版本。`update now` 立即安裝，`update tonight` 在凌晨安裝 |
| `vpnhub ddns` | DDNS 狀態 |
| `vpnhub passkey off` | 關閉登入時的通行密鑰，遺失時用 |

<a id="updates"></a>

### 更新

- Linux、Docker 和 OpenWrt 都可以在面板、App 或用指令更新。
- 修正版（1.2.3 到 1.2.4）會自動安裝，功能更新（1.2 到 1.3）在凌晨 3 至 5 時安裝，可以在面板更改。
- 有幾個新版本時可以揀要哪一個，只可以升級，不可以裝回舊版。
- 每次都會核對 SHA-256，舊程式保留為 `vpnhub.old`。
- App 和路由器連不上 GitHub 時，可以經你的伺服器下載更新，伺服器不會儲存檔案。

<a id="tls"></a>

### 證書

面板預設用自簽證書，匯入連結內有證書指紋，所以 App 仍然可以察覺中間人。有網域的話，可以在面板「設定」或 App「管理」換成正式證書：

- **Let's Encrypt，用 DNS 驗證。** 支援 Cloudflare、DNSPod、阿里雲和 DuckDNS，不用開端口。
- **Let's Encrypt，用 80 端口驗證。**
- **自己的證書。** 貼上或上載證書和私鑰。

即時生效，Let's Encrypt 證書會自動續期。用 IP 匯入的 App 不受影響。

<a id="passkey"></a>

### 通行密鑰

管理員密碼之後可以再要求通行密鑰：Face ID、Touch ID、指紋、Windows Hello 或實體鎖匙。需要網域和有效證書。App 確認一次之後就保持登入。

<a id="ddns"></a>

### DDNS

適合 IP 會變的伺服器，例如家用寬頻。每 5 分鐘檢查公網 IP，有變就更新網域。可以在面板「設定」、LuCI「服務 → VPN-HUB → DDNS」或用指令設定：

```bash
vpnhub ddns set --provider cloudflare --domain vpn.example.com --token <API Token> --public-host
vpnhub ddns set --provider duckdns --domain myname.duckdns.org --token <Token>
vpnhub ddns set --provider noip --domain myname.ddns.net --user <user> --pass <password>
vpnhub ddns set --provider dnspod --domain vpn.example.com --token <ID>,<Token>
vpnhub ddns set --provider aliyun --domain vpn.example.com --user <AccessKey ID> --pass <AccessKey Secret>
vpnhub ddns update
vpnhub ddns off
```

| 服務商 | 需要 |
|---|---|
| Cloudflare | 有「Zone:Read」和「DNS:Edit」權限的 API Token |
| DuckDNS, dynv6 | 網站上的 Token |
| No-IP, Dynu | 帳戶用戶名和密碼 |
| DNSPod | `ID,Token` 格式的 API Token |
| 阿里雲 | RAM 子用戶的 AccessKey，只給 `AliyunDNSFullAccess` 權限，不要用主帳戶的 |
| 其他 DynDNS2 服務 | 更新伺服器、用戶名和密碼 |
| 自訂網址 | 任何網址，`{ip}`、`{type}` 和 `{domain}` 會被替換 |

`--public-host` 會令所有訂閱改用這個網域。`--ipv6` 同時更新 AAAA 記錄，`--interval 10m` 改檢查間隔，`--zone example.com` 指定主網域。

<a id="multihop"></a>

### 多跳

用戶先連到你的伺服器，再由伺服器經另一個國家出去。

1. 在面板「設定」加入出口：NordVPN 存取權杖、Surfshark 私鑰，或任何 WireGuard 設定檔。
2. 逐位用戶開啟多跳。
3. 用戶在 App 揀出口國家，以及哪些網站經多跳。

需要你自己的 NordVPN 或 Surfshark 帳戶。

## App

<a id="apps"></a>

### 功能

- **智能選擇** 由最難被識別的線路開始用，連不上才換。也可以用「最低延遲」或自己揀線路。
- **暫停** 15 分鐘、30 分鐘或 2 小時。iPhone 和電腦要保持 App 打開才會自動恢復。
- **在家中：** 連上 VPN-HUB 路由器的 Wi-Fi 時，App 會暫停本機的 VPN，避免重複。
- **管理** 可以控制伺服器和路由器：用戶、協議、端口、更新、證書和管理員密碼。
- **受限制網絡：** 在會封鎖 VPN 的地區，App 會提示並標示可能用不到的線路，仍然可以選用。
- **國內網站直連** 令中國內地網站不經 VPN，可以關閉。
- **舊版 App：** 管理員可以設定最低版本，太舊的要更新才能連接。

| 裝置 | 系統要求 | 備註 |
|---|---|---|
| Android | 7 或以上，64 位元 | 手機、平板和摺疊手機 |
| iPhone, iPad | iOS 16 或以上 | [自行編譯](#iphone) |
| Mac | macOS 13 或以上 | 在選單列使用，首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows | 10 或以上 | TUN 模式要以系統管理員身分執行 |
| Linux | 64 位元桌面 | SOCKS5 / HTTP 代理在 `127.0.0.1:2080`，TUN 模式會要求 root 密碼 |

電腦可以選「系統代理」（不用管理員權限）或「TUN 全局」（包括所有程式）。

<a id="share"></a>

### 分享給用戶

- **二維碼** 或 `vpnhub://` 連結，在用戶頁取得。
- **分享連結：** 一條網址，一按就打開 App 並加入伺服器，未安裝 App 就轉到下載。
- **NFC：** 管理員的 Android 手機可以一碰就把訂閱傳給 Android 或 iPhone。兩者都可以把連結寫入 NFC 貼紙。

<a id="iphone"></a>

### iPhone

暫時不提供安裝檔。自行編譯需要 Mac、Xcode 和付費的 Apple Developer 帳戶，因為 Apple 只准這類帳戶使用 VPN 功能。

```bash
cd clients/flutter
ios/scripts/build-frameworks.sh
gem install xcodeproj
BUNDLE_ID=com.example.vpnhub TEAM_ID=YOURTEAMID ruby ios/scripts/setup_packet_tunnel.rb
flutter build ipa
```

在 Apple Developer 網站，為 `BUNDLE_ID` 和 `BUNDLE_ID.PacketTunnel` 啟用 **Network Extensions** 和 **App Groups**（`group.BUNDLE_ID`）。

<a id="third-party"></a>

### 其他 App

加入面板上的訂閱連結，伺服器會自動給出合適的格式，也可以用 `?format=clash`、`singbox` 或 `v2ray` 指定。

| App | 格式 |
|---|---|
| Clash Verge Rev, mihomo, Stash | Clash YAML |
| sing-box, Hiddify | sing-box JSON |
| v2rayN, v2rayNG, Shadowrocket, NekoBox | V2Ray base64 |
| WireGuard | 面板上的二維碼，或 `/s/<token>/wireguard.conf` |
| OpenVPN | `/s/<token>/openvpn.ovpn` |

這些 App 不會回報被封的端口，更新訂閱時就會拿到新端口。

## 路由器

<a id="router"></a>

### 安裝

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **連不上 GitHub：** 面板的用戶頁有一句經伺服器下載的安裝指令，伺服器要有 HTTPS。
- **完全離線：** 在[發佈頁](https://github.com/icebays/vpn-hub/releases/latest)下載路由器 CPU 對應的安裝包，上載到 `/tmp`，解壓後執行內附的 `install.sh`。
- **首次設定：** 安裝後會問要不要重設網絡設定。答 Yes 兩次後，路由器會開一個 `VPN-HUB-Setup-XXXX` Wi-Fi，手機連上就彈出設定網頁。`vpnhub-client setup cancel` 可以還原舊網絡。
- **選項：** `--no-setup` 不問首次設定，`--no-theme` 不安裝 vhOS 介面，`--no-bypass` 令國內網站也經 VPN。

<a id="router-settings"></a>

### 設定

在瀏覽器打開路由器的地址，或者用路由器密碼、二維碼配對 App。路由器網頁叫 vhOS，分「簡易」、「進階」和「高級」，「高級」是 OpenWrt 全部原有頁面。vhOS 需要 OpenWrt 23.05 或以上。

- **網絡：** 寬頻（DHCP、PPPoE 或固定 IP）、每個頻段的 Wi-Fi、訪客 Wi-Fi、內網 IP、DHCP、固定 IP、端口開放、DMZ、UPnP、靜態路由和 DDNS。
- **逐部裝置：** 「全局」全部經 VPN，「分流」跟你的規則，「直連」不用 VPN。也可以暫停上網或設時間表。
- **網域規則：** 指定哪些網站一定經或一定不經 VPN。
- **國內網站直連** 只有路由器在中國境內時才可以開。
- **自動還原：** 更改 Wi-Fi 或內網 IP 後，5 分鐘內沒有裝置連回來就會還原。
- **其他：** 備份還原、用量、通知、診斷、定時重新啟動，以及保留套件的重設。

<a id="router-vpn"></a>

### 路由器自己的 VPN

不用 VPN-HUB 伺服器，路由器也可以直接用以下 VPN，可以加幾個再切換。

- **Surfshark**（私鑰）或 **NordVPN**（存取權杖），可以揀地區。
- **WireGuard 或 OpenVPN** 設定檔。
- **連結或訂閱**：Shadowsocks、VLESS、VMess、Trojan、Hysteria2、TUIC 和 AnyTLS。

新加的 VPN 會先測試，用不到就換回原本的，並寫明原因。這部分未用真的 Surfshark 和 NordVPN 帳戶測試。

<a id="router-commands"></a>

### 指令

| 指令 | 說明 |
|---|---|
| `vpnhub-client status` | 狀態 |
| `vpnhub-client update` | 更新訂閱 |
| `vpnhub-client check` | 立即測試線路 |
| `vpnhub-client import '<link>'` | 加入伺服器 |
| `vpnhub-client pair-code` | 顯示 App 配對碼 |
| `vpnhub-client lan` | 列出家中裝置 |
| `vpnhub-client device <MAC> global` | 把一部裝置設為 `global`、`split` 或 `direct` |
| `vpnhub-client domain add proxy <domain>` | 網站一定經 VPN。`direct` 是一定不經，`del` 刪除規則 |
| `vpnhub-client ddns` | DDNS 狀態 |
| `vpnhub-client setup` | 重新進行首次設定 |

<a id="router-size"></a>

### 容量

路由器用精簡版 sing-box，只包含用到的協議。

| 部分 | 大小 |
|---|---|
| sing-box | 9.5–12 MB，視乎 CPU。官方版是 85–103 MB |
| `vpnhub`，只有伺服器需要 | 約 2.5–3 MB |
| 客戶端和網頁 | 少於 1 MB |

建議路由器有 128 MB 或以上記憶體。

## 技術細節

<a id="ports"></a>

### 端口輪換怎樣運作

```mermaid
flowchart LR
  A("App 或路由器") -->|"公開端口，會更換"| B("nftables / iptables")
  B -->|"內部端口，對外隱藏"| C("sing-box")
  C --> D("互聯網")
```

1. 每種協議有一個固定的內部端口。
2. vpnhub 在 20000–60000 隨機挑選公開端口，轉發到內部端口。換端口只是改防火牆規則，不會斷線。
3. 每 6 小時換新端口，舊端口再保留 48 小時。
4. Hysteria2 另外用一段約 1,000 個的 UDP 端口，連線期間不斷跳轉。
5. App 回報端口被封，伺服器就會更換，並在 7 天內不再使用它。
6. 內部端口只接受轉發的連接，直接掃描不會有回應。

以上數值都可以在面板更改。

<a id="build"></a>

### 從源碼編譯

```bash
# 伺服器
cd server/hub && go build -o vpnhub ./cmd/vpnhub
server/scripts/build-release.sh

# App，需要 Flutter 3.50 或以上，Android 另需 ANDROID_NDK_HOME
cd clients/flutter
scripts/fetch-cores.sh android
flutter build apk --split-per-abi --target-platform android-arm64,android-x64

# iPhone 和 Mac 畫面，用示範資料，需要 Xcode 26
brew install xcodegen
clients/flutter/apple/Demo/screenshots.sh out
```

<a id="ci"></a>

### 發佈

- 每次推送都會執行 `.github/workflows/ci.yml` 的測試：伺服器單元和端到端測試、兩個 OpenWrt 版本的路由器測試、Flutter 檢查，以及 iPhone 和 Mac 畫面。
- 推送 `v1.2.3` 這樣的 tag 會執行 `.github/workflows/release.yml`。App 放在 `v1.2.3` 發佈頁，伺服器和路由器檔案放在 `files-v1.2.3`，由安裝指令使用。
- Android 要一直用同一條簽名 key。用 `sh clients/flutter/android/make-key.sh` 產生，加到 `ANDROID_KEYSTORE_BASE64` 和 `ANDROID_KEYSTORE_PASSWORD` 兩個 secrets，並且備份好。

<a id="tested"></a>

### 測試範圍

| 部分 | 怎樣測試 |
|---|---|
| 伺服器 | 六種協議在換端口前後都可以傳輸，被封端口會更換，內部端口隱藏，nftables 和 iptables 都測試 |
| 管理面板 | 用瀏覽器測試登入、用戶、二維碼、設定和更新，包括經反向代理 |
| 路由器 | 在 OpenWrt 24.10 和 23.05 容器執行，**未在** 有真 Wi-Fi 的路由器測試 |
| Android | 可以編譯，測試**不包括**真機上的 VPN |
| iPhone, Mac | 畫面在模擬器和 macOS 執行，測試**不包括**真機上的 VPN |
| Linux | 連接並用六種協議傳輸 |
| Windows | 可以編譯，**未在** 實機執行 |

<a id="folders"></a>

### 目錄

| 目錄 | 內容 |
|---|---|
| `server/hub` | 伺服器程式和管理面板（Go） |
| `server/docker`, `server/openwrt` | Docker 映像、OpenWrt 伺服器 |
| `clients/flutter` | App（Flutter），iPhone 和 Mac 畫面是 SwiftUI，在 `apple/VPNHubUI` |
| `clients/mobile-core` | App 用的 sing-box 核心 |
| `clients/openwrt` | 路由器客戶端、LuCI 頁面和 vhOS 主題 |
| `packaging/openwrt` | 路由器安裝包和精簡版 sing-box |
