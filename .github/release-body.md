## 客戶端：一部裝置一個檔案

| 你的裝置 | 下載 | 安裝 |
|---|---|---|
| Android 手機 / 平板 | **[VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Android.apk)** | 打開檔案安裝（64 位元 Android 7 或以上通用，近年的手機都是） |
| iPhone / iPad | **[VPN-HUB-Client-iOS-unsigned.ipa](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-iOS-unsigned.ipa)** | 未簽名：要用自己的 Apple 開發者帳號簽名，見 README「iOS 簽名」 |
| Mac | **[VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-macOS.dmg)** | 拖入「應用程式」，首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows 10 / 11 | **[VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Windows.zip)** | 解壓後執行 `vpnhub.exe` |
| Linux 桌面 | **[VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Linux.tar.gz)** | 解壓後執行 `VPN-HUB/vpnhub` |
| OpenWrt 路由器（全屋翻牆） | 不用下載 | SSH 登入路由器執行下面的指令 |

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

打開 App，掃描管理員給你的二維碼（或貼上 `vpnhub://` 鏈接），按連接。Shadowrocket、Clash 等第三方客戶端用面板上的訂閱鏈接。

## 伺服器：一行指令安裝

| 伺服器 | 指令 |
|---|---|
| Linux（境外 VPS） | `bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice` |
| Docker | `docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest && docker logs -f vpnhub` |
| OpenWrt 路由器 | `sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host <公網 IP 或域名> --user alice` |

完成後畫面會顯示管理面板網址和密碼。在面板「用戶」頁新增用戶，得到二維碼和 `vpnhub://` 鏈接。家用寬頻沒有固定 IP？在面板「設定 → DDNS 動態域名」設好域名即可。

<details>
<summary>路由器連不上 GitHub？用離線安裝包</summary>

在路由器執行 `. /etc/openwrt_release; echo $DISTRIB_ARCH` 查 CPU，在電腦下載對應的檔案。OpenWrt 24.10 或更舊（opkg）和 25.12 或更新（apk）都用同一個檔案。

| `DISTRIB_ARCH` 開頭 | 路由器當客戶端（全屋翻牆） | 路由器當伺服器 |
|---|---|---|
| `x86_64` | [VPN-HUB-Client-OpenWrt-amd64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Client-OpenWrt-amd64.tar.gz) | [VPN-HUB-Server-OpenWrt-amd64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Server-OpenWrt-amd64.tar.gz) |
| `aarch64_` | [VPN-HUB-Client-OpenWrt-arm64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Client-OpenWrt-arm64.tar.gz) | [VPN-HUB-Server-OpenWrt-arm64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Server-OpenWrt-arm64.tar.gz) |
| `arm_cortex-a7`、`arm_cortex-a9`、`arm_cortex-a15` 等 | [VPN-HUB-Client-OpenWrt-armv7](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Client-OpenWrt-armv7.tar.gz) | [VPN-HUB-Server-OpenWrt-armv7](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Server-OpenWrt-armv7.tar.gz) |
| `mipsel_` | [VPN-HUB-Client-OpenWrt-mipsle-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Client-OpenWrt-mipsle-softfloat.tar.gz) | [VPN-HUB-Server-OpenWrt-mipsle-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Server-OpenWrt-mipsle-softfloat.tar.gz) |
| `mips_` | [VPN-HUB-Client-OpenWrt-mips-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Client-OpenWrt-mips-softfloat.tar.gz) | [VPN-HUB-Server-OpenWrt-mips-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-Server-OpenWrt-mips-softfloat.tar.gz) |

上載到路由器 `/tmp`，解壓後按檔案內的 `使用方法.txt` 安裝：

```sh
cd /tmp && tar -xzf VPN-HUB-Client-OpenWrt-arm64.tar.gz
sh VPN-HUB-Client-OpenWrt-arm64/install.sh 'vpnhub://import?...'
```

</details>

## v3.0.2 有甚麼新東西

**修正：連線一段時間後自動斷線**

- 有用戶回報封鎖時，伺服器以前一分鐘後就關閉舊端口，同一端口上的其他用戶會突然斷線。現在舊端口會保留 3 小時，客戶端在這段時間內自動更新訂閱，換到新端口。
- 智能選擇或測速切換線路時，以前會中斷所有正在進行的連接。現在只有新連接改用新線路，進行中的下載和視像通話不受影響。
- App 偵測到端口被封或協議被識別時會立即更新訂閱，不再等到每小時的定時更新。OpenWrt 路由器客戶端也一樣。
- Android：更新訂閱後即時套用新設定（以前要手動斷開重連）；核心被系統終止時自動重新啟動，不會直接斷開 VPN。
- iPhone：更新訂閱時在 VPN 內直接重新載入設定，不再先關閉 VPN 再開，以免開不返。

**App 首頁重新設計**

- 拿走磚牆動畫。連接框（狀態、主機、線路、連接 / 暫停按鈕）放在畫面最底，單手就按到。
- 中間改為一個靜態的防偽花紋，中心的盾牌和花紋跟隨狀態變色：綠色已受保護、紅色未受保護、橙色暫停。
- 網絡狀況移到右上角，按下可以看網絡、線路和最近動態。
- 連接成功、失敗時有震動回饋。

**iPhone：iOS 26 / 27 原生 Liquid Glass**

- 底部分頁列改用系統原生的分頁列（SwiftUI TabView），App 畫面在它下面，玻璃效果會折射畫面內容。
- 按鈕、分段選擇和開關都改用系統原生控制項（UIButton glass / prominent glass、UISegmentedControl、UISwitch），暫停選單是系統選單。
- 開啟路由器或掃描二維碼等全頁畫面時，分頁列會自動收起，返回後再出現。
- iOS 26 以前的系統和 Android 繼續使用原有的海軍藍控制項。

**升級注意**

- **伺服器**：在面板按「更新」，或重新執行安裝指令（設定和用戶會保留）。斷線修正有一部分在伺服器，請伺服器和 App 都更新。
- **Android**：如果安裝時提示「與現有套件衝突」或「未安裝應用程式」，請先解除安裝舊版再安裝，之後重新掃描二維碼匯入。
- **OpenWrt 路由器客戶端**：重新執行一次安裝指令即可升級，設定保留。
