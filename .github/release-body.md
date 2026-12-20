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

## @TAG@ 有甚麼新東西

**修正（v3.2.2）**

- Android 開 VPN 後 Chrome 打唔開網站（`ERR_CONNECTION_CLOSED`、`ERR_QUIC_PROTOCOL_ERROR`），但係部分 App 正常：手機有 IPv6，但好多伺服器（包括 Docker）冇。App 拎到 IPv6 地址就經 VPN 連去，伺服器連唔到，連線即刻斷。而家經 VPN 查 DNS 只會返 IPv4 地址，所有 App 都用 IPv4 連線。新 App 連舊伺服器都有效。
- 系統自己開 VPN（永久連線 VPN、暫停後自動恢復）用嘅舊設定，都會自動補上以上修正。

**修正（v3.2.1）**

- Android：「已連接」計時器每秒更新，唔使再轉頁先郁。
- 自己揀線路後，舊連線即刻結束，App 會經新線路重新連接，唔會再卡喺失效嗰條線度。
- 開 VPN 後 Chrome 打唔開 Google 等網站（「網頁可能暫時無法使用或已永久移至新網址」）：經 VPN 嘅 QUIC（UDP 443）而家會被拒絕，瀏覽器會即刻改用 HTTPS（TCP）。新 App 連舊伺服器都有效；伺服器在管理面板更新後亦會自動加入呢條規則。

**iPhone 和 Mac 改為原生 App**

- 所有畫面用 Apple 的 SwiftUI 重寫：系統本身的分頁列、導航列、按鈕、清單、設定表單、開關和彈出視窗，iOS 26 / macOS 26 起自動變成 Liquid Glass。
- 連接框是可以往上拉的玻璃面板，一直伸到畫面底，分頁列浮在上面：拉低只看狀態和按鈕，中間加上主機和線路，拉到最高看網絡狀況、所有線路和最近動態。主機和線路在上，連接、暫停、斷開按鈕在最底。
- 連接按鈕是有顏色的 Liquid Glass，跟隨狀態：未連接深藍、已受保護綠色、暫停中橙色。
- Mac 住在選單列（好像 Surfshark，用 AppKit 寫）：按盾牌圖示彈出細小視窗，上面小地圖，最底連接按鈕和浮動的 Liquid Glass 分頁列；不佔 Dock，按「⋯」或右鍵按圖示結束。
- 新增「管理」分頁（所有 App）：用管理面板的用戶名和密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），查看狀態、管理用戶、開關協議、換端口、看封鎖回報、更新伺服器和改管理員密碼；App 只保存 90 日有效的登入憑證，不保存密碼。已配對的路由器也在這裏；未配對時提醒先配對。
- iPhone Duo、iPad 和橫向：完全按 Apple 的 iPhone Duo 指引排版。合上時，狀態列和分頁移到右邊直向側欄；打開時，左邊是面板、右邊是地圖；半開時，畫面避開摺痕。工具列按鈕都有文字和圖示。用 Xcode 27 編譯，iPhone Duo 內屏原生全螢幕。
- Android 摺疊手機：半開而摺痕直落時，側欄放在摺痕左邊，內容放在右邊；側欄不再被狀態列遮住。
- 地圖：在 iPhone Duo 外屏等高而窄的畫面，你的位置和伺服器不會再被連接框遮住。
- 連接、防封、智能選擇等邏輯照舊（跟 Android 版同一套）。需要 iOS 16 / macOS 13 或以上。

**地圖佔滿整個畫面**

- 地圖鋪滿整個首頁，連接框浮在底部（所有平台）。iPhone 和 Mac 用離線的 Apple 風格平面地圖，跟隨深淺色，縮放有上限。
- 大屏手機、摺疊手機打開後和平板：連接框保持大小，地圖顯示更多範圍。

**App 首頁世界地圖**

- 中間的花紋換成一張平面世界地圖：純色陸地、細線國界，跟隨手機深色 / 淺色。
- 未連接時，地圖顯示所有主機，以及你目前的大約位置（紅圈）。直接按地圖上的主機就可以選擇它；按正在用的主機會開啟線路選擇。原有的「主機」按鈕照用。
- 按連接後，一條弧線從你的位置飛到主機，地圖自動放大到主機所在地區；連接成功後主機和所在國家變成綠色，左上角顯示「經香港連線」之類的提示。
- 兩隻手指可以縮放、拖動地圖，雙擊回到自動視角。

**伺服器位置**

- 伺服器自動偵測自己所在的國家和城市，經訂閱告訴 App。
- 偵測不準（例如面板經 CDN）時，可在面板「設定 → 伺服器 → 伺服器位置」填國家代碼（如 `HK`）或機場代碼（如 `HKG`）。
- 舊版伺服器沒有這項資料，App 在第一次連接後會自己記住出口位置。
- 位置只用 Cloudflare 公開的 `cdn-cgi/trace` 判斷國家和最近的機房，不使用 GPS，也不會上傳給伺服器。

**升級注意**

- **伺服器**：在面板按「更新」，或重新執行安裝指令（設定和用戶會保留）。地圖上的伺服器位置由新版伺服器提供，請伺服器和 App 都更新。
- **Android**：如果安裝時提示「與現有套件衝突」或「未安裝應用程式」，請先解除安裝舊版再安裝，之後重新掃描二維碼匯入。
- **OpenWrt 路由器客戶端**：重新執行一次安裝指令即可升級，設定保留。
