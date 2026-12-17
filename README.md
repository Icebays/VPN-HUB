# VPN-HUB

自建多協議翻牆 / VPN 中心：一台伺服器同時提供 **VLESS-Reality、Hysteria2、Shadowsocks 2022、VMess-WS、WireGuard、OpenVPN**，
並以 **端口輪換 + 端口跳躍 + 封鎖回報自動換端口** 對抗 GFW 的端口封鎖。附網頁管理面板（多用戶）、
自研跨平台客戶端（Android / iOS / macOS / Windows / Linux）、OpenWrt 路由器客戶端，以及通用訂閱鏈接（Clash / sing-box / v2rayN / Shadowrocket 等第三方客戶端可直接用）。

```
                    ┌──────────────────────────── 伺服器 (Linux / Docker / OpenWrt) ───────────────────────────┐
 客戶端              │  nftables / iptables                                                                     │
 (App / 路由器 /     │  公開端口 (每 6 小時輪換，舊端口保留寬限期)      內部固定端口 (對外隱藏)                 │
  第三方)  ────────► │  tcp 2xxxx ─┐                                                                            │
                    │  tcp 3xxxx ─┼─ REDIRECT ─►  10443 VLESS-Reality  ┐                                       │
                    │  udp 4xxxx ─┘               10444 Hysteria2      │                                       │
                    │  udp 5xxxx-5xxxx (跳躍範圍)  10388 Shadowsocks    ├─ sing-box ──► 互聯網                  │
                    │                             10080 VMess-WS       │                                       │
                    │                             10820 WireGuard      │                                       │
                    │                             10194 OpenVPN        ┘                                       │
                    │  vpnhub 控制面：用戶 / 端口排程 / 防火牆規則 / 訂閱 / 管理面板 (:8443)                    │
                    └──────────────────────────────────────────────────────────────────────────────────────────┘
```

## 功能

| 項目 | 說明 |
|---|---|
| 協議 | VLESS-Reality (Vision)、Hysteria2 (Salamander 混淆 + 端口跳躍)、Shadowsocks 2022、VMess over WebSocket、WireGuard、OpenVPN（全部由單一 sing-box 核心提供） |
| 端口輪換 | 每個協議同時開放多個隨機公開端口，按設定間隔（預設 6 小時）更換；舊端口保留寬限期（預設 48 小時）讓未更新的客戶端繼續可用 |
| 端口跳躍 | Hysteria2 使用一段 UDP 端口範圍（預設 1000 個），客戶端每隔一段時間自動跳到另一個端口 |
| 封鎖回報 | 客戶端偵測到某端口連不上（其他端口正常）時回報伺服器，伺服器把該端口列入黑名單並立即換新端口 |
| 隱藏內部端口 | sing-box 的真實端口只接受經 NAT 轉入的連接，直接掃描內部端口無回應 |
| 多用戶 | 每個用戶獨立 UUID / 密碼 / WireGuard 金鑰 / 訂閱 token，可設定到期日、停用、重置 |
| 管理面板 | 繁體中文網頁面板：總覽、用戶管理（QR 碼、鏈接）、設定、封鎖回報、手動輪換 |
| 訂閱 | 同一鏈接按 User-Agent 自動輸出 sing-box JSON / Clash (mihomo) YAML / V2Ray base64；另有 WireGuard `.conf` 與 OpenVPN `.ovpn` |
| 分流 | 客戶端可選「國內網站直連」（geosite-cn / geoip-cn） |

## 協議怎麼選

| 協議 | 抗封鎖 | 速度 | 建議用途 |
|---|---|---|---|
| **VLESS-Reality** | ★★★★★ | ★★★★ | 首選。偽裝成訪問真實 HTTPS 網站，主動探測也看不出 |
| **Hysteria2** | ★★★★ | ★★★★★ | 線路差 / 丟包高時最快；UDP 被 QoS 的網絡效果較差 |
| **Shadowsocks 2022** | ★★★ | ★★★★ | 輕量，路由器友好 |
| **VMess-WS** | ★★★ | ★★★ | 相容舊客戶端；可再套 CDN |
| **WireGuard** | ★ | ★★★★★ | 特徵明顯，在中國大陸**很容易被識別封鎖**，適合海外 / 非審查網絡或作備用 |
| **OpenVPN** | ★ | ★★ | 同上，主要為相容需要 OpenVPN 的設備 |

客戶端預設使用「自動選擇」：按延遲挑選可用節點，被封鎖的端口會自動切走。

## ⚠️ 先讀：限制與注意事項

- **端口輪換只能應付「封端口」**。若 GFW 直接封鎖伺服器 **IP**，換端口無效，只能換 IP（雲服務商換彈性 IP 後，在面板「設定」改公開地址即可，訂閱會自動更新）。
- **雲服務商的安全組 / 防火牆**必須放行：面板端口（預設 TCP 8443）及整個輪換範圍（預設 **TCP+UDP 20000-60000**）。本機的 ufw / firewalld 由安裝腳本處理，雲端安全組要自己在控制台設定。
- WireGuard / OpenVPN 流量特徵明顯，不建議在中國大陸作主力。
- 面板預設使用自簽證書；App 匯入鏈接已內含證書指紋（pin），不會被中間人攻擊。若有網域，可用 `--domain` 申請 Let's Encrypt 證書。
- 請遵守你所在地及伺服器所在地的法律。

## 伺服器部署

> 安裝腳本從 GitHub Releases 下載 `vpnhub`。第一次使用前需先發佈 release（推送 `v*` tag，見下方「CI / 發佈」）；
> 在此之前可用 `--from-source` 直接從源碼編譯（需要 Go 1.26+）。下面的鏈接指向 `main` 分支。

### 1. Linux 一鍵安裝（Debian / Ubuntu / CentOS / Rocky / Alma / Fedora / Arch / Alpine）

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

常用選項：

| 選項 | 說明 |
|---|---|
| `--host <ip/網域>` | 客戶端連接的公開地址（預設自動偵測） |
| `--panel-port 8443` | 管理面板 / 訂閱端口 |
| `--admin-pass <密碼>` | 管理員密碼（不填則隨機生成並顯示） |
| `--user <名稱>` | 同時建立第一個用戶 |
| `--protocols vless-reality,hysteria2` | 只啟用部分協議 |
| `--firewall auto\|nft\|iptables\|none` | `none` = 不做端口轉發（停用輪換，直接用內部端口） |
| `--domain <網域>` | 面板使用 Let's Encrypt（需開放 80 端口） |
| `--from-source` | 從源碼編譯 vpnhub |
| `--uninstall [--purge]` | 解除安裝（`--purge` 同時刪除 /etc/vpnhub 資料） |

安裝完成會顯示面板網址、管理員帳號密碼。服務名為 `vpnhub`（`systemctl status vpnhub`，日誌 `journalctl -u vpnhub -f`）。

### 2. Docker

```bash
git clone https://github.com/icebays/vpn-hub && cd vpn-hub/server/docker
# 按需修改 docker-compose.yml 的 environment
docker compose up -d
docker compose logs vpnhub                     # 查看面板網址 + 管理員密碼
cat data/INITIAL-CREDENTIALS.txt               # 同上，另含第一個用戶的鏈接
docker compose exec vpnhub vpnhub user add bob
```

容器使用 `network_mode: host` + `NET_ADMIN`（需要在宿主機設定端口轉發規則）。映像：`ghcr.io/icebays/vpn-hub`（amd64 / arm64 / armv7）。

### 3. OpenWrt 路由器當伺服器（22.03+，fw4）

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host <WAN IP 或 DDNS> --user alice
```

路由器需有公網 IP（或上層光貓把輪換範圍端口轉發到路由器）。支援 x86_64、aarch64、armv7/v6/v5、mipsel/mips（softfloat）、mips64、riscv64、loongarch64。

### 管理

- **網頁面板**：`https://<伺服器>:8443/<隨機路徑>/`（安裝時顯示；未知路徑一律回應 404，避免被掃描識別）。
- **CDN / 反向代理**：面板可放在 Cloudflare、nginx 或 Caddy 後面，設定方法見 [docs/reverse-proxy.md](docs/reverse-proxy.md)。
- **命令列**（在伺服器上）：

```bash
vpnhub status                     # 狀態
vpnhub user add alice --days 30   # 新增用戶（30 天到期）
vpnhub user list | show alice | reset alice | disable alice | enable alice | del alice
vpnhub rotate                     # 立即輪換所有協議端口（vpnhub rotate hysteria2 只換一個）
vpnhub passwd <新密碼>             # 重設管理員密碼
vpnhub update                     # 檢查 GitHub 新版本（update now 立即安裝，update tonight 在維護時段安裝）
```

- **軟件更新**：面板「設定 → 軟件更新」可檢查及安裝 GitHub 上的新版本。修正版（1.2.3 → 1.2.4）預設發佈後自動安裝；功能更新（1.2 → 1.3）預設在凌晨 03:00–05:00 安裝。每次更新都會核對 SHA256SUMS，舊版本保留為 `vpnhub.old`。Docker 版請用 `docker compose pull && docker compose up -d`。

`vpnhub user show alice` 會列出：App 匯入鏈接（`vpnhub://import?...`）、訂閱鏈接、各協議分享鏈接。

## 客戶端

### 自研 App（Android / iOS / macOS / Windows / Linux）

位於 `clients/flutter`，Flutter + sing-box 核心，功能：

- 掃 QR 碼 / 貼上 / 點擊 `vpnhub://` 鏈接匯入訂閱（自動驗證伺服器證書指紋）
- 一鍵連接；自動選擇或手動選節點，顯示延遲
- **防封自動化**：連接期間每 10 分鐘檢查伺服器是否已輪換端口並自動更新設定；每 5 分鐘測試節點，持續失效的端口自動回報伺服器換新
- 國內網站直連（可關閉）

| 平台 | 安裝 | 說明 |
|---|---|---|
| Android 7+ | Releases 下載 `VPN-HUB-android-arm64.apk` | 系統 VPN（VpnService），需允許 VPN 權限 |
| iOS 15+ | 需自行簽名（見下） | NetworkExtension 封包隧道 |
| macOS 12+ | `VPN-HUB-macos-universal.zip` | 未簽名：首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows 10+ | `VPN-HUB-windows-x64.zip` | 解壓後執行 `vpnhub.exe`；TUN 模式需「以系統管理員身分執行」 |
| Linux | `VPN-HUB-linux-x64.tar.gz` | 代理模式：在系統 / 瀏覽器設定 SOCKS5/HTTP `127.0.0.1:2080`；TUN 模式會要求 root 密碼 |

桌面版有兩種模式（設定頁切換）：**系統代理**（免管理員權限）與 **TUN 全局**（接管所有程式流量）。

#### iOS 簽名

蘋果不允許未簽名的 VPN App 安裝，NetworkExtension 權限需要 **付費 Apple Developer 帳號**（US$99/年）。步驟（需要 Mac + Xcode）：

```bash
cd clients/flutter
ios/scripts/build-frameworks.sh                       # 編譯 sing-box (gomobile) + hev-socks5-tunnel
gem install xcodeproj
BUNDLE_ID=com.你的名字.vpnhub TEAM_ID=你的TeamID ruby ios/scripts/setup_packet_tunnel.rb
flutter build ipa                                     # 或用 Xcode 打開 ios/Runner.xcworkspace 簽名安裝
```

在 Apple Developer 網站為 `BUNDLE_ID` 和 `BUNDLE_ID.PacketTunnel` 啟用 **Network Extensions** 與 **App Groups**（`group.BUNDLE_ID`）。
CI 產出的 `VPN-HUB-ios-unsigned.ipa` 也可用 Sideloadly 等工具配合你的開發者帳號重新簽名。

### OpenWrt 路由器客戶端（全屋翻牆）

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

安裝 sing-box（TUN + auto_redirect），每 30 分鐘更新訂閱、每 5 分鐘測試節點並回報被封端口。
指令：`vpnhub-client status | update | check | import '<鏈接>'`。`--no-bypass` 讓國內流量也走代理。

### 第三方客戶端（訂閱鏈接）

把面板上的「訂閱鏈接」加到以下客戶端即可，伺服器按 User-Agent 自動給出對應格式（也可加 `?format=clash|singbox|v2ray`）：

| 客戶端 | 格式 |
|---|---|
| Clash Verge Rev / mihomo / Stash / ClashMeta for Android | Clash YAML |
| sing-box 官方客戶端 (SFA/SFI/SFM)、Hiddify | sing-box JSON |
| v2rayN / v2rayNG / Shadowrocket / NekoBox 等 | V2Ray base64 |
| WireGuard 官方客戶端 | 面板「WireGuard」QR 碼或 `/s/<token>/wireguard.conf` |
| OpenVPN Connect / openvpn | `/s/<token>/openvpn.ovpn` |

> 第三方客戶端不會自動回報被封端口，但定時更新訂閱（伺服器建議每 1 小時，視客戶端設定而定）即可拿到輪換後的新端口；寬限期內舊端口仍可用。

## 端口輪換的運作方式

1. 每個協議有一個**固定的內部端口**（例如 VLESS 10443），sing-box 只監聽內部端口。
2. vpnhub 在 20000-60000 內為每個協議隨機挑選數個**公開端口**，用 nftables / iptables `REDIRECT` 轉到內部端口——換端口只改防火牆規則，**不需重啟 sing-box、不會斷線**。
3. 每到輪換時間（預設 6 小時）產生新端口；舊端口進入**寬限期**（預設 48 小時）後才關閉，訂閱同時列出新舊端口。
4. Hysteria2 額外開放一段 UDP **跳躍範圍**，客戶端連線中途也會不斷換端口，單一端口被封不影響。
5. 客戶端回報某端口不通（且其他端口正常）→ 伺服器把該端口列入黑名單 7 天並**立即**換新端口（有最短間隔與回報人數門檻，防止濫用）。
6. 內部端口只接受經轉發的連接（`ct status dnat`），直接掃描內部端口不會有回應。

所有參數都可在面板「設定」修改：輪換間隔、寬限期、範圍、每協議端口數、跳躍範圍大小、回報門檻等。

## 從源碼構建

```bash
# 伺服器
cd server/hub && go build -o vpnhub ./cmd/vpnhub
server/scripts/build-release.sh                    # 交叉編譯所有 Linux/OpenWrt 架構到 dist/

# App（需 Flutter 3.50+）
cd clients/flutter
scripts/fetch-cores.sh android    # 需 ANDROID_NDK_HOME；macos / windows / linux 同理
flutter build apk --split-per-abi --target-platform android-arm64,android-x64
```

## CI / 發佈

- `.github/workflows/ci.yml`：每次推送執行伺服器單元測試（所有產生的設定都經 `sing-box check` 驗證）、端到端測試（nftables 與 iptables 兩種後端）、Flutter 靜態分析、shellcheck。
- `.github/workflows/release.yml`：推送 `v*` tag（例如 `git tag v1.0.0 && git push origin v1.0.0`）後自動編譯並發佈：
  vpnhub 全架構壓縮包、Docker 映像（ghcr.io）、APK、未簽名 IPA、macOS / Windows / Linux App、OpenWrt 客戶端。
  - Android 正式簽名（可選）：在 repo Secrets 設定 `ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`，否則使用 debug 簽名。

## 測試狀態

| 部分 | 驗證情況 |
|---|---|
| 伺服器控制面、端口輪換、防火牆（nft / iptables） | 單元測試 + 端到端測試：6 個協議在輪換前後皆可連通、寬限期舊端口可用、回報觸發換端口、內部端口隱藏、官方 OpenVPN 客戶端可連 |
| 管理面板 | 瀏覽器自動化測試（登入、新增用戶、QR 碼、修改設定、手動輪換） |
| Docker 映像 | 實際建置並啟動，自動初始化、規則生效、面板可訪問 |
| App 核心邏輯（Linux 桌面版） | 整合測試 `integration_test/connect_test.dart`：匯入 → 連接 → 6 個協議逐一切換並實際傳輸 → 斷開 |
| Android | 編譯通過（debug / release APK），原生 VPN 部分未在真機測試 |
| iOS / macOS / Windows | 程式碼已完成，但未在對應平台編譯 / 實機測試（需 Mac / Windows 環境，由 CI 編譯） |

## 目錄結構

```
server/
  hub/                 vpnhub 控制面（Go）：設定產生、端口輪換、防火牆、訂閱、管理面板
  docker/              Dockerfile、docker-compose.yml、entrypoint
  install.sh           Linux 一鍵安裝
  openwrt/install.sh   OpenWrt 伺服器安裝
  scripts/             發佈編譯腳本
  test/e2e.sh          端到端測試（網絡命名空間模擬客戶端 / 伺服器）
clients/
  flutter/             跨平台 App（Android / iOS / macOS / Windows / Linux）
  mobile-core/         iOS 用的 sing-box gomobile 封裝
  openwrt/             OpenWrt 路由器客戶端
```

## 致謝

- [sing-box](https://github.com/SagerNet/sing-box)（GPL-3.0）— 所有協議的核心
- [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel)（MIT）— 手機端 TUN ↔ SOCKS 轉發
- 規則集：[SagerNet/sing-geosite](https://github.com/SagerNet/sing-geosite)、[SagerNet/sing-geoip](https://github.com/SagerNet/sing-geoip)
