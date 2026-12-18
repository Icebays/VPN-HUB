## v2.0.1

- **Docker 版可在面板直接更新**：「設定 → 軟件更新」或 `docker compose exec vpnhub vpnhub update now`，不用重新拉映像。新版本存放在 `data/bin/vpnhub`，重啟或重建容器後仍然有效；之後拉到更新的映像會自動改用映像版本。刪除 `data/bin` 再重啟即回到映像版本。
- 由 v2.0.0 Docker 版升級：最後一次執行 `docker compose pull && docker compose up -d`，之後就可以在面板更新。Linux 和 OpenWrt 伺服器在面板按「更新」即可。

## v2.0.0 重點

- App、管理面板、App 圖示全新海軍藍介面，跟隨系統深色 / 淺色；連接時波波撞冧磚牆的動畫，iPhone / Android 有震動回饋
- 管理面板顯示每個用戶的在線狀態、協議、用量和現時速度
- App 可逐部路由器下的裝置揀全局 / 分流 / 直連，並自訂網域規則
- OpenWrt 新主題 vhOS（`luci-theme-vhos`），狀態總覽有雷達式區域網絡裝置掃描
- OpenWrt 套件大幅縮細：sing-box 約 10 MB（原本約 90 MB）、vpnhub 約 2.5 MB（原本約 9 MB）

詳細說明和各平台截圖見 README。

## 下載哪個檔案？

| 裝置 | 檔案 |
|---|---|
| Android 手機（絕大部分） | `VPN-HUB-android-arm64.apk` |
| Android 模擬器 / x86 平板 | `VPN-HUB-android-x86_64.apk` |
| iPhone / iPad | `VPN-HUB-ios-unsigned.ipa`（未簽名，需用自己的 Apple 開發者帳號重新簽名，見 README「iOS 簽名」） |
| Mac（Intel 及 Apple 晶片） | `VPN-HUB-macos-universal.dmg`（未簽名：拖入「應用程式」後執行 `xattr -cr /Applications/VPN-HUB.app`） |
| Windows 10/11 | `VPN-HUB-windows-x64.zip` |
| Linux 桌面 | `VPN-HUB-linux-x64.tar.gz` |

### OpenWrt 路由器

先查路由器 CPU：`. /etc/openwrt_release; echo $DISTRIB_ARCH`

| `DISTRIB_ARCH` 開頭 | 檔名結尾 |
|---|---|
| `x86_64` | `_amd64` |
| `aarch64_` | `_arm64` |
| `arm_cortex-a7`、`arm_cortex-a9`、`arm_cortex-a15` 等 | `_armv7` |
| `mipsel_` | `_mipsle-softfloat` |
| `mips_` | `_mips-softfloat` |

OpenWrt 24.10 或更舊用 `.ipk`（opkg），OpenWrt 25.12 或更新用 `.apk`（apk）。

**全屋翻牆（客戶端）**：`sing-box-vpnhub_<CPU>`、`vpnhub-client`、`luci-app-vpnhub-client`，以及主題 `luci-theme-vhos`（可選）

```sh
opkg update && opkg install ./sing-box-vpnhub_*.ipk ./vpnhub-client_*.ipk ./luci-app-vpnhub-client_*.ipk ./luci-theme-vhos_*.ipk
# OpenWrt 25.12+：apk update && apk add --allow-untrusted ./sing-box-vpnhub-*.apk ./vpnhub-client-*.apk ./luci-app-vpnhub-client-*.apk ./luci-theme-vhos-*.apk
```

然後在 LuCI「服務 → VPN-HUB 客戶端」貼上管理員給你的 `vpnhub://` 鏈接。

**路由器當伺服器**：`sing-box-vpnhub_<CPU>`、`vpnhub_<CPU>`、`luci-app-vpnhub`，安裝後執行 `vpnhub-setup --host <公網 IP 或 DDNS>`。

`sing-box-slim-<版本>-linux-<CPU>.tar.gz` 是同一個精簡版 sing-box 的壓縮包，一鍵安裝腳本會自動下載。其他 CPU 請用一鍵安裝腳本（見 README）。

### 伺服器

Linux 一鍵安裝、Docker 映像 `ghcr.io/icebays/vpn-hub` 及 OpenWrt 腳本見 README。已安裝的伺服器可在面板「設定 → 軟件更新」直接更新（會核對 `SHA256SUMS`）。
