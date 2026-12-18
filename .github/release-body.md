## 三步開始使用

### ① 開一部伺服器（境外 VPS，選一種）

**Linux**（Debian / Ubuntu / CentOS / Alpine 等），SSH 登入後執行：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

**Docker**：

```bash
docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped \
  -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest
docker logs vpnhub
```

完成後畫面會顯示**管理面板網址和管理員密碼**。在面板「用戶」頁新增用戶，就會得到該用戶的二維碼和 `vpnhub://` 鏈接。
（OpenWrt 路由器當伺服器，見 README「伺服器部署」。）

### ② 在你的裝置裝 App（點檔名直接下載）

| 裝置 | 下載 | 安裝 |
|---|---|---|
| Android 手機 | [VPN-HUB-android-arm64.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-android-arm64.apk) | 打開下載的檔案安裝（需允許「安裝不明來源應用程式」） |
| iPhone / iPad | [VPN-HUB-ios-unsigned.ipa](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-ios-unsigned.ipa) | 未簽名，要用自己的 Apple 開發者帳號簽名（Sideloadly 等），見 README「iOS 簽名」 |
| Mac | [VPN-HUB-macos-universal.dmg](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-macos-universal.dmg) | 拖入「應用程式」，首次打開前在「終端機」執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows 10 / 11 | [VPN-HUB-windows-x64.zip](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-windows-x64.zip) | 解壓後執行 `vpnhub.exe`（TUN 全局模式需「以系統管理員身分執行」） |
| Linux 桌面 | [VPN-HUB-linux-x64.tar.gz](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-linux-x64.tar.gz) | 解壓後執行 `bundle/vpnhub` |
| 路由器（全屋翻牆） | 見下方「OpenWrt 路由器」 | |

<sub>Android 模擬器或 x86 平板用 [VPN-HUB-android-x86_64.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-android-x86_64.apk)。</sub>

### ③ 加入伺服器

打開 App → 掃描面板上用戶的二維碼，或貼上 `vpnhub://` 鏈接 → 按連接。App 會自動選最好的協議，端口被封時自動換。

用 Shadowrocket、Clash、v2rayN 等第三方客戶端：在面板複製該用戶的**訂閱鏈接**加入即可。

---

## OpenWrt 路由器（全屋翻牆）

**路由器連得上 GitHub**：SSH 登入路由器執行一行（自動認 CPU 和 OpenWrt 版本）：

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

**連不上 GitHub**：在電腦下載離線安裝包 `VPN-HUB-openwrt-<CPU>-<格式>.tar.gz`，內附 `使用方法.txt`。

先在路由器查 CPU：`. /etc/openwrt_release; echo $DISTRIB_ARCH`

| `DISTRIB_ARCH` 開頭 | OpenWrt 24.10 或更舊 | OpenWrt 25.12 或更新 |
|---|---|---|
| `x86_64` | [amd64-ipk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-amd64-ipk.tar.gz) | [amd64-apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-amd64-apk.tar.gz) |
| `aarch64_` | [arm64-ipk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-arm64-ipk.tar.gz) | [arm64-apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-arm64-apk.tar.gz) |
| `arm_cortex-a7`、`arm_cortex-a9`、`arm_cortex-a15` 等 | [armv7-ipk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-armv7-ipk.tar.gz) | [armv7-apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-armv7-apk.tar.gz) |
| `mipsel_` | [mipsle-ipk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-mipsle-softfloat-ipk.tar.gz) | [mipsle-apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-mipsle-softfloat-apk.tar.gz) |
| `mips_` | [mips-ipk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-mips-softfloat-ipk.tar.gz) | [mips-apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-openwrt-mips-softfloat-apk.tar.gz) |

```sh
# 電腦：上載到路由器（以 arm64、OpenWrt 24.10 為例）
scp -O VPN-HUB-openwrt-arm64-ipk.tar.gz root@192.168.1.1:/tmp/
# 路由器：
cd /tmp && tar -xzf VPN-HUB-openwrt-arm64-ipk.tar.gz
sh VPN-HUB-openwrt-arm64-ipk/install.sh client 'vpnhub://import?...'                 # 全屋翻牆
sh VPN-HUB-openwrt-arm64-ipk/install.sh server --host <公網 IP 或 DDNS> --user alice  # 或：路由器當伺服器
```

裝好後在 LuCI「服務 → VPN-HUB 客戶端」管理。

### 其他檔案不用下載

`vpnhub-linux-*.tar.gz`、`sing-box-slim-*.tar.gz` 和 `SHA256SUMS` 是安裝腳本和面板「軟件更新」自動使用的。

---

## 這個版本

- **下載更簡單**：OpenWrt 套件合併成每款 CPU 一個離線安裝包（內附安裝腳本），Release 檔案由 56 個減到 34 個；本頁改為按裝置的下載和使用步驟。
- **Docker 版可在面板直接更新**（v2.0.1）：「設定 → 軟件更新」，不用重新拉映像。由 v2.0.0 Docker 版升級需要最後一次 `docker compose pull && docker compose up -d`。

已安裝的伺服器在面板「設定 → 軟件更新」按一下即可更新。v2.0.0 的新介面、vhOS 主題和各平台截圖見 README。
