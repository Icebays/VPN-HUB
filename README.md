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

## 下載和開始使用

1. **開伺服器**（境外 VPS）：Linux 執行 `bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice`，或用 [Docker](#2-docker)。完成後會顯示管理面板網址和密碼，在面板「用戶」頁新增用戶。
2. **裝 App**（點下面直接下載最新版）：

   | 裝置 | 下載 |
   |---|---|
   | Android 手機 / 平板 | [VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk)（64 位元 Android 7 或以上通用） |
   | iPhone / iPad | 不提供安裝檔，可以自行編譯，見 [iOS 簽名](#ios-簽名) |
   | Mac | [VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg) |
   | Windows | [VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip) |
   | Linux 桌面 | [VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz) |
   | OpenWrt 路由器 | 一行指令安裝，見 [OpenWrt 路由器客戶端](#openwrt-路由器客戶端全屋翻牆) |

3. **加入伺服器**：App 掃描面板上用戶的二維碼，或貼上 `vpnhub://` 鏈接，按連接。第三方客戶端（Shadowrocket、Clash、v2rayN 等）用面板上的訂閱鏈接。

每個版本的 [Releases 頁面](https://github.com/icebays/vpn-hub/releases/latest) 只有 Android、Mac、Windows、Linux 四個 App，頂部有同樣的步驟。檔名寫明用途：`VPN-HUB-Client-<裝置>` 是客戶端，`VPN-HUB-Server-<裝置>` 是伺服器。伺服器程式和路由器安裝包放在旁邊的 `files-<版本>` 預發佈版本，由安裝指令和面板自動更新下載，不用理會。

## 功能

| 項目 | 說明 |
|---|---|
| 協議 | VLESS-Reality (Vision)、Hysteria2 (Salamander 混淆 + 端口跳躍)、Shadowsocks 2022、VMess over WebSocket、WireGuard、OpenVPN（全部由單一 sing-box 核心提供） |
| 端口輪換 | 每個協議同時開放多個隨機公開端口，按設定間隔（預設 6 小時）更換；舊端口保留寬限期（預設 48 小時）讓未更新的客戶端繼續可用 |
| 端口跳躍 | Hysteria2 使用一段 UDP 端口範圍（預設 1000 個），客戶端每隔一段時間自動跳到另一個端口 |
| 封鎖偵測 | 使用中的線路連不上時，客戶端逐條測試其他線路，分辨「單一端口被封」「整個協議被識別」「伺服器 IP 被封」「本地網絡斷線」，自動回報伺服器；伺服器把端口列入黑名單並立即換新端口 |
| 智能選擇協議 | 由最難被識別的線路（VLESS-Reality）開始用；連不上才逐條試其他線路，試通就轉過去，原來的線路恢復後轉回去 |
| 低調偵測 | 線路用得就不測試：靠平時上網的流量判斷。App 每 4–9 分鐘（時間隨機）只看一次使用中的線路，其他線路在你打開線路頁或斷線時才測。WireGuard 和 OpenVPN 容易被識別，選用了才啟動 |
| 受限制網絡提示 | 在中國內地等會封鎖 VPN 的地區，App 用紅字提示，線路列表先列 VLESS-Reality、Hysteria2 和 Shadowsocks，其他線路標紅但仍可選用 |
| 自動連返 | iPhone 的 VPN 意外停止或手機重新開機後，由 iOS 自動重新啟動，App 會記下停止的時間和已知原因 |
| App 更新提醒 | 有新版本時 App 會提示；管理員可在面板設定 App 最低版本，太舊的 App 要更新才能連接（每日留 30 分鐘下載更新） |
| 經主機下載（不用開 GitHub） | 主機就是下載站：Android / Windows / macOS / Linux App 在用戶分享頁下載，OpenWrt 路由器用面板給的一句指令安裝，之後的更新也經主機；主機邊收邊傳，不佔儲存空間，OpenWrt 主機也適用 |
| 隱藏內部端口 | sing-box 的真實端口只接受經 NAT 轉入的連接，直接掃描內部端口無回應 |
| 多用戶 | 每個用戶獨立 UUID / 密碼 / WireGuard 金鑰 / 訂閱 token，可設定到期日、停用、重置 |
| 管理面板 | 繁體中文網頁面板：總覽（輪換時鐘、健康狀況）、用戶管理（QR 碼、鏈接；每位用戶的在線狀態、使用中的協議、用量和現時上下載速度，每 3 秒更新）、封鎖紀錄、設定、手動輪換；跟隨系統深淺色；可放在 Cloudflare / nginx 等 CDN 或反向代理後面 |
| DDNS 動態域名 | 伺服器（Linux、Docker、OpenWrt）和 OpenWrt 路由器客戶端都可自動更新域名：Cloudflare、DuckDNS、dynv6、No-IP、Dynu、DNSPod（騰訊雲）、阿里雲、其他 DynDNS2 服務、自訂網址，支援 IPv6；伺服器可把域名設為所有訂閱的公開地址 |
| 軟件更新 | 面板或 App 一鍵從 GitHub 更新（Linux、Docker、OpenWrt 均可）：修正版即時自動安裝，功能更新在凌晨維護時段安裝；有幾個新版本時可以揀要哪一個，只可以升級，不可以裝回舊版；核對 SHA256 |
| OpenWrt 二合一 | 客戶端和伺服器是同一個安裝包，在設定揀這部路由器用作「客戶端」或「伺服器」，同一時間只用一個，兩邊的設定各自保留；同一個檔案適用 opkg（24.10 或更舊）和 apk（25.12 或更新） |
| 路由器介面 vhOS | 路由器自己的管理網頁，分「簡易」（首頁、上網、Wi-Fi、裝置、VPN）、「進階」（訪客 Wi-Fi、端口開放、DDNS、分流、多跳、設定）和「高級」（OpenWrt 全部原有頁面）；首頁由左至右是裝置、路由器、互聯網；沒有加入 VPN 就不顯示 VPN 的設定；深色 / 淺色，手機可用 |
| 路由器自己的 VPN | 路由器可以不經主機，直接加入 Surfshark、NordVPN、WireGuard / OpenVPN 設定檔或其他節點連結；一樣可以逐部裝置和逐個網域分流 |
| 細容量路由器 | OpenWrt 用精簡版 sing-box（只含用到的協議，UPX 壓縮），約 10 MB，官方版約 90 MB；整套客戶端約 10–12 MB |
| 世界地圖 | App 首頁地圖顯示所有主機和你的大約位置，可直接按地圖選主機；連接時弧線飛到主機並自動放大該地區 |
| 暫停 VPN | App 可暫停 15 分鐘 / 30 分鐘 / 2 小時，時間到自動恢復 |
| 路由器聯動 | App 自動發現區域網絡內的 VPN-HUB 路由器（包括子路由 / 旁路由之下），密碼或二維碼配對一次後可在 App 內查看線路、切換節點、改設定，逐部裝置揀全局 / 分流 / 直連，自訂網域規則；連上這部路由器的網絡時 App 自動暫停本機 VPN，避免重複翻牆（手動開啟則不會暫停） |
| 路由器設定 | App 內設定 Wi-Fi（逐個頻段的頻道、闊度、開關，名稱共用或分開）、寬頻（DHCP / PPPoE / 固定 IP）、端口開放、訪客 Wi-Fi、裝置暫停和時間表、用量、常用服務分流、DDNS、備份還原、通知、診斷；改 Wi-Fi 後沒有確認會自動還原 |
| 首次設定 | 裝好後可進入首次設定：手機連上路由器的設定 Wi-Fi 就彈出網頁，有 App 轉到 App，沒有就在網頁完成 |
| 語言 | App、設定網頁和路由器通知有繁體中文、简体中文、廣東話、English |
| 管理員通行密鑰 | 可選的二步驗證，只支援通行密鑰（Face ID、指紋、Windows Hello、實體鎖匙）；需要網域和有效憑證；手機 App 確認一次之後不用再登入 |
| 一按就開 App | 面板「加到手機 App」把伺服器加入 App 的「管理」；用戶分享連結一按就打開 App 加入主機，未安裝就轉到下載（iPhone 以外都由主機下載；iPhone：App Store，上架前用 GitHub） |
| 多跳 Multi Hop | 經伺服器再去 NordVPN、Surfshark 或任何 WireGuard 出口國家；管理員貼一次權杖或金鑰，逐位用戶開啟；用戶在 App 揀出口和哪些裝置、網域多跳；地圖顯示兩段線和流動光點 |
| NFC | Android 管理員手機當 NFC 卡傳送訂閱，用戶 Android / iPhone 按「NFC 獲取」讀取；iPhone 和 Android 都可以把分享連結寫入 NFC 貼紙 |
| 訂閱 | 同一鏈接按 User-Agent 自動輸出 sing-box JSON / Clash (mihomo) YAML / V2Ray base64；另有 WireGuard `.conf` 與 OpenVPN `.ovpn` |
| 分流 | 客戶端可選「國內網站直連」（geosite-cn / geoip-cn） |

## v3.3.1 更新

- **主頁張卡**：原本的「線路」改為「國家」：顯示多跳出口國家的國旗、名稱和負載，按一下就可以換國家；管理員未開多跳時不顯示。線路改在右上角的「線路」按鈕選擇，按鈕同時顯示目前線路和網絡狀況（iPhone、iPad、Mac、Android、Windows、Linux 一樣）。
- **國旗改用圖片**：不再用 emoji，改用為細尺寸簡化的國旗圖（[Flagpack](https://github.com/Yummygum/flagpack-core)，MIT 授權），共 254 個國家和地區，用 Apple 的連續圓角。
- **出口國家清單**：上百個國家也容易找：可以搜尋國家或城市；先列推薦（日本、台灣、新加坡、香港、美國、南韓、英國），再按洲分組；按國家自動用負載最低的伺服器，按箭咀可以展開城市逐個揀。

## v3.3.0 更新

- **管理員通行密鑰（二步驗證，可選）**：在面板「設定 → 通行密鑰（二步驗證）」或 App「管理 → 伺服器 → 通行密鑰」加入通行密鑰（Face ID、Touch ID、指紋、Windows Hello 或實體鎖匙），再開啟「登入時需要通行密鑰」。之後登入要先輸入密碼，再用通行密鑰確認。手機 App 確認一次就記住登入（90 日，經常使用會自動續期），不用每次再登入。開啟時，其他已登入的瀏覽器和 App 會被登出。通行密鑰只支援有網域和有效憑證的伺服器：先在「DDNS 動態域名」設好網域，再在「設定 → TLS / SSL 證書」免費申請 Let's Encrypt 證書，或上載自己的證書。用自簽憑證或 IP 地址的伺服器不能開啟。萬一遺失所有通行密鑰，在伺服器執行 `vpnhub passkey off` 關閉。
- **一鍵把伺服器加到手機 App**：面板「總覽」按「加到手機 App」，用手機掃二維碼，或在手機上直接按「在 App 打開」，App 會自動把這部伺服器加入「管理」；如已開啟通行密鑰，App 會請你確認一次。連結 10 分鐘內有效，只可以用一次。
- **分享連結一按就開 App**：每位用戶有一條 `https://<伺服器>/s/open#…` 分享連結，用 WhatsApp、Telegram、WeChat 或電郵傳給用戶，用戶一按就打開 App 並加入主機。未安裝 App 的話，Android 和電腦由主機直接下載，iPhone 會轉到 App Store（上架之前先轉到 GitHub，網址可以在「設定 → 面板與防火牆 → iPhone / Android App 下載網址」更改）。在 WeChat 內打開會提示改用瀏覽器。面板和 App 的用戶頁都有「分享」「複製分享連結」「在 App 打開」。
- **NFC 傳送訂閱**：管理員在 Android App 的用戶頁按「NFC 傳送」，手機就變成一張 NFC 卡；用戶在 App「訂閱」頁按「NFC 獲取」，兩部手機背對背貼近，就會加入主機。用戶用 Android 或 iPhone 都可以讀取。iPhone 不能當作 NFC 卡（Apple 只開放付款、門匙等指定用途），所以 iPhone 管理員可以「寫入 NFC 貼紙」：把分享連結寫入一張普通的 NTAG 貼紙或卡，用戶的手機一貼就打開 App（未安裝的話會打開下載頁）。Android 也可以寫貼紙。
- **多跳 Multi Hop（高級）**：用戶先連到你的伺服器，再由伺服器經 NordVPN、Surfshark 或其他 WireGuard 伺服器去其他國家，用戶不用自己上網找設定檔。管理員在面板「設定 → 多跳 Multi Hop」：NordVPN 按「取得權杖」登入 Nord Account 產生一個存取權杖（access token），貼上一次就可以，伺服器會自己取得 WireGuard（NordLynx）金鑰和所有城市；Surfshark 按「取得金鑰」在 Surfshark 網站產生一對 WireGuard 金鑰，貼上私鑰（或整個 .conf 檔），所有 Surfshark 地點都會列出來；其他服務（Proton、Mullvad 等）可以上載 WireGuard 設定檔。然後在「用戶」頁逐位用戶開啟「多跳」，可以替用戶揀出口，或者讓用戶在 App 自己揀。用戶在 App「設定 → 高級 → 多跳」揀出口國家（可以搜尋），再揀這部裝置哪些流量經出口：全部、只限某些網域、某些網域以外，或者不使用。OpenWrt 路由器的每部裝置可以設為「多跳」，網域規則多了「經多跳出口」。連接後地圖會畫兩條線：先由你的位置到主機，再由主機到出口國家，線上有細小的光點慢慢流過去（系統開了「減少動態效果」時不會動）。多跳經 VLESS、VMess、Shadowsocks 和 Hysteria2 線路；只用 WireGuard 或 OpenVPN 線路時不會多跳。同一位用戶的所有裝置共用一個出口；出口未準備好時連線會被拒絕，不會改經主機直接上網。伺服器每天自動更新出口清單和出口伺服器。
- 需要新版伺服器和新版 App：伺服器在面板按「更新」，App 下載新版本。

## v3.2.0 更新

- **iPhone 和 Mac 改為原生 App**：所有畫面改用 Apple 的 SwiftUI 重寫，用系統本身的分頁列、導航列、按鈕、清單、表單、開關和彈出視窗；iOS 26 / macOS 26 起自動變成 Liquid Glass。連接框是可以往上拉的玻璃面板，好像「尋找」App 一樣一直伸到畫面底，分頁列浮在面板上（小：狀態和按鈕；中：主機和線路；大：網絡狀況、所有線路、最近動態）；主機和線路在上，連接、暫停、斷開按鈕固定在最底。連接按鈕是有顏色的 Liquid Glass，顏色跟隨狀態：未連接深藍、已受保護綠色、暫停中橙色。連接、防封、智能選擇等邏輯跟 Android 版共用同一套程式。需要 iOS 16 / macOS 13 或以上。
- **Mac 改為選單列 App**：用 AppKit 寫，好像 Surfshark 一樣住在畫面頂的選單列（盾牌圖示跟隨連線狀態），按一下彈出細小視窗：上面是小地圖，中間是狀態、主機和線路，最底是連接按鈕和浮動的 Liquid Glass 分頁列；按鈕、開關和分段選擇在 macOS 26 都是 Liquid Glass。不佔 Dock，要結束就按右下角「⋯」或右鍵按選單列圖示。
- **新增「管理」分頁（所有 App）**：用管理面板的用戶名和密碼登入任何 VPN-HUB 伺服器（Linux、Docker、OpenWrt），在 App 內查看伺服器狀態和警告、管理用戶（二維碼、分享鏈接、啟用、有效期、重設、刪除、新增）、開關協議、立即換端口、設定自動換端口、查看封鎖回報、更新伺服器和更改管理員密碼。App 不保存密碼，只保存 90 日有效的登入憑證（需要新版伺服器；舊版為 12 小時）；自簽憑證會先顯示指紋讓你確認。已配對的 VPN-HUB 路由器也在這裏；未配對時顯示「未有配對路由器」並提醒先配對，首頁「找到路由器 → 配對」的提示照舊保留。
- **iPhone Duo、iPad 和橫向**：完全按 Apple 的 iPhone Duo 指引排版，用 size class，不按機型。iPhone Duo 合上（外屏）時，狀態列和分頁由系統移到右邊直向側欄，連接框在底部。打開（內屏）、iPad 和橫向時，改為左邊玻璃面板、右邊地圖；內屏橫放時，分頁同樣變成側欄。半開時用 `reservedRegions` 避開摺痕：摺痕橫過畫面時面板移到摺痕下面，直落時地圖和狀態膠囊移到摺痕另一邊；鏡頭位置也會避開。工具列按鈕都有文字和圖示，所以可以直放；忙碌時按鈕只會變灰，不會換成別的控件。正式版用 Xcode 27（iOS 27.1 SDK 或以上）編譯，iPhone Duo 內屏可以原生全螢幕顯示。
- **Android 摺疊手機**：打開後用寬版排版，側欄避開狀態列；半開而摺痕直落時，側欄放在摺痕左邊，內容放在右邊。
- **地圖佔滿整個畫面**：地圖不再放在方框裏，而是鋪滿整個首頁，連接框浮在底部（Android / Windows / Linux 同樣）；iPhone 和 Mac 用離線的 Apple 風格平面地圖，跟隨深淺色，縮放有上限，不會放大到街道。大屏手機、摺疊手機打開後和平板會保持連接框大小，地圖顯示更多範圍。
- **App 首頁世界地圖**：中間的花紋換成一張平面世界地圖（純色陸地、細線國界，跟隨深淺色）。未連接時地圖顯示所有主機和你目前的大約位置（按 IP 判斷，只到國家或城市），可以直接按地圖上的主機選擇，按正在用的主機就開啟線路選擇；原有的「主機」按鈕照用。按連接後，一條弧線從你的位置飛到主機，地圖自動放大到主機所在地區，連接成功後主機和所在國家變成綠色。可以用兩隻手指縮放、拖動地圖，雙擊回到自動視角。
- **伺服器位置**：伺服器自動偵測自己所在的國家和城市，經訂閱告訴 App；如偵測不準（例如經 CDN），可在面板「設定 → 伺服器 → 伺服器位置」填國家代碼（如 `HK`）或機場代碼（如 `HKG`）。舊版伺服器沒有這項資料，App 在第一次連接後會自己記住出口位置。
- **私隱**：位置只用 Cloudflare 公開的 `cdn-cgi/trace` 判斷國家和最近的機房，不使用 GPS，也不會上傳給伺服器。

## v3.1.1 更新

- **修正自動斷線**：因封鎖回報換端口時，舊端口保留 3 小時（以前一分鐘後就關閉，同一端口的其他用戶會被踢斷）；智能選擇切換線路時不再中斷進行中的連接；App 和 OpenWrt 客戶端發現端口被封時立即更新訂閱；Android 更新訂閱後即時套用，核心被系統終止時自動重啟；iPhone 在 VPN 內直接重新載入設定，不再先關後開。
- **App 首頁**：拿走磚牆動畫；連接框放在畫面最底，中間是跟隨狀態變色的防偽花紋（v3.2.0 改為世界地圖）；網絡狀況移到右上角；連接成功、失敗有震動回饋。
- **iPhone（iOS 26 / 27）**：分頁列、按鈕、分段選擇和開關全部改用系統原生的 Liquid Glass 控制項（[cupertino_native_better](https://pub.dev/packages/cupertino_native_better)）；舊版 iOS 和 Android 不變。

## v3.0.1 更新

- **DDNS 動態域名**：所有伺服器（Linux、Docker、OpenWrt）和 OpenWrt 路由器客戶端都可以自動更新域名，家用寬頻換 IP 也不用改設定。關閉 DDNS 後，公開地址會自動改回公網 IP。支援 Cloudflare、DuckDNS、dynv6、No-IP、Dynu、DNSPod（騰訊雲）、阿里雲、其他 DynDNS2 服務和自訂網址，可同時更新 IPv6。設定方法見 [DDNS 動態域名](#ddns-動態域名)。
- **下載頁面重新整理**：一部裝置一個檔案，檔名寫明是客戶端還是伺服器、用在哪種裝置：

  | 以前 | 現在 |
  |---|---|
  | Android 有 arm64 和 x86_64 兩個 APK | 一個通用的 `VPN-HUB-Client-Android.apk` |
  | `VPN-HUB-Android.apk`、`VPN-HUB-macOS.dmg` 等 | `VPN-HUB-Client-Android.apk`、`VPN-HUB-Client-macOS.dmg` 等 |
  | 路由器離線包按 CPU 和套件格式（ipk / apk）分成 10 個，客戶端和伺服器混在同一個包 | 每款 CPU 一個 `VPN-HUB-Client-OpenWrt-<CPU>` 和一個 `VPN-HUB-Server-OpenWrt-<CPU>`，opkg 和 apk 通用 |
  | 伺服器程式 `vpnhub-linux-<CPU>.tar.gz` | `VPN-HUB-Server-Linux-<CPU>.tar.gz` |
  | 精簡版 sing-box 獨立一個檔案 | 已放進路由器安裝包 |

  Releases 頁面只放五個 App；伺服器程式、路由器安裝包和 `SHA256SUMS` 放在 `files-<版本>` 預發佈版本，由安裝指令和面板自動更新使用。路由器一行安裝指令也改為下載這些安裝包。
- **修正**：OpenWrt 伺服器重新安裝時按已儲存的設定開放防火牆端口；用安裝指令安裝 OpenWrt 客戶端時一併安裝 vhOS 的「連線裝置」列表；路由器沒網絡時安裝腳本不會因更新軟件源失敗而中止。
- **升級**：v2.0.2 或更早的伺服器，舊版的面板更新認不出新檔名，請重新執行一次安裝指令（設定和用戶會保留），之後面板更新恢復正常；Docker 版執行 `docker compose pull && docker compose up -d`。Android 如提示「與現有套件衝突」，先解除安裝舊版再安裝（以前的版本每次用不同的簽名）。

## v2.0.2 更新

- **下載更簡單**：Releases 頁面頂部按裝置列出下載連結和使用步驟；OpenWrt 套件合併成每款 CPU 一個離線安裝包（`VPN-HUB-openwrt-<CPU>-<ipk|apk>.tar.gz`，內附安裝腳本），檔案數目由 56 個減到 34 個。

## v2.0.1 更新

- **Docker 版可在面板直接更新**，不用重新拉映像，詳見下方「Docker」一節。由 v2.0.0 Docker 版升級需要最後一次 `docker compose pull && docker compose up -d`。

## v2.0.0 更新

- **全新介面**：App、管理面板和 App 圖示改用海軍藍配色，跟隨系統深色 / 淺色模式；確認提示框不再用瀏覽器內置的對話框。
- **連接動畫**：連接成功時波波撞冧磚牆，失敗就彈返開；iPhone 和 Android 都有震動回饋。App、伺服器面板、路由器網頁和首次設定頁開啟時用同一個開場動畫（網頁每個分頁播放一次）。
- **App 首頁**：可選主機和線路；暫停期間都可以直接斷開。iOS 26 起用系統原生的 Liquid Glass 分頁列。
- **管理面板**：用戶頁顯示每個用戶的在線狀態、正在用的協議、用量和現時上載 / 下載速度。
- **路由器聯動**：在 App 內逐部裝置揀全局 / 分流 / 直連，以及自訂哪些網域一定經或一定不經 VPN。
- **OpenWrt 主題 vhOS**：和管理面板同一套外觀，保留 OpenWrt 所有原有功能；狀態總覽有雷達式區域網絡裝置掃描（在線數目、裝置類型、Wi-Fi / 有線）。
- **細容量路由器**：OpenWrt 套件大幅縮細，sing-box 由約 90 MB 減到約 10 MB，vpnhub 由約 9 MB 減到約 2.5 MB。
- **修正**：OpenWrt 伺服器 LuCI 的用戶二維碼顯示不到；App 切換分頁後上一頁殘留；手機開管理面板時按鈕移位。

由 v1.x 升級：伺服器在面板「軟件更新」按一下即可（大版本更新預設在夜間進行）；OpenWrt 重新執行安裝腳本或安裝新套件，設定會保留。

## 截圖

> 以下截圖全部取自實際運行的程式。伺服器：Linux 一鍵安裝在 Debian 12（systemd）容器實際執行，Docker 為實際啟動的容器，管理面板連著運行中的伺服器；OpenWrt 為 24.10 容器。
> iPhone、iPad 和 Mac：原生 SwiftUI App，截圖由 CI 在 iOS 26 模擬器和 macOS 26 實際執行（示範資料）；iPhone Duo 在 Xcode 27 的 iPhone Duo 模擬器執行，合上、打開和半開都是真的開合模擬器。Android、Windows、Linux：同一套 Flutter 程式在 Linux 上按各平台的設定渲染，再加上該平台的狀態列或視窗外框。

### iPhone（iOS，原生 SwiftUI）

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/ios-home.png" width="230"><br>未連接：地圖顯示所有主機和你的位置</td>
<td align="center"><img src="docs/screenshots/app/ios-connected.png" width="230"><br>已受保護：面板收細，地圖放大到主機</td>
<td align="center"><img src="docs/screenshots/app/ios-panel.png" width="230"><br>把面板拉到最高：網絡狀況和所有線路</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/ios-status.png" width="230"><br>按左上角的狀態：原地放大，用一條線顯示流量經過哪裏</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/ios-home-dark.png" width="230"><br>深色模式</td>
<td align="center"><img src="docs/screenshots/app/ios-profiles.png" width="230"><br>訂閱：掃描二維碼或貼上鏈接，左掃更新或刪除</td>
<td align="center"><img src="docs/screenshots/app/ios-settings.png" width="230"><br>設定</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/ios-manage.png" width="230"><br>管理：伺服器和路由器</td>
<td align="center"><img src="docs/screenshots/app/ios-server.png" width="230"><br>伺服器：狀態、用戶、端口和協議、更新</td>
<td align="center"><img src="docs/screenshots/app/ios-router.png" width="230"><br>路由器「總覽」</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/ios-router-general.png" width="230"><br>路由器「一般」：Wi-Fi、裝置、線路</td>
<td align="center"><img src="docs/screenshots/app/ios-router-setup.png" width="230"><br>路由器首次設定（廣東話）</td>
<td></td>
</tr>
</table>

### iPhone Duo（按 Apple 的 iPhone Duo 指引）

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/duo-closed-home-light.png" width="200"><br>合上（外屏）：狀態列和分頁在右邊直向側欄</td>
<td align="center"><img src="docs/screenshots/app/duo-closed-connected-dark.png" width="200"><br>合上，已受保護（深色）</td>
<td align="center"><img src="docs/screenshots/app/duo-closed-manage-light.png" width="200"><br>合上，管理</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/duo-open-home-light.png" width="230"><br>打開（內屏）：左邊面板、右邊地圖</td>
<td align="center"><img src="docs/screenshots/app/duo-open-connected-dark.png" width="230"><br>打開，已受保護（深色）</td>
<td align="center"><img src="docs/screenshots/app/duo-open-server-light.png" width="230"><br>打開，伺服器管理</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/duo-open-landscape-light.png" width="300"><br>內屏橫放：分頁變成側欄</td>
<td align="center"><img src="docs/screenshots/app/duo-half-home-light.png" width="230"><br>半開：面板移到摺痕下面</td>
<td align="center"><img src="docs/screenshots/app/duo-half-landscape-dark.png" width="300"><br>半開橫放：地圖和狀態膠囊避開摺痕</td>
</tr>
</table>

### iPad

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/ipad-connected.png" width="360"><br>已受保護</td>
<td align="center"><img src="docs/screenshots/app/ipad-home-dark.png" width="360"><br>深色模式</td>
</tr>
</table>

### Android

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/android-home.png" width="260"><br>已受保護（深色模式）</td>
<td align="center"><img src="docs/screenshots/app/android-status.png" width="260"><br>按左上角的狀態：原地放大，用一條線顯示流量經過哪裏</td>
<td align="center"><img src="docs/screenshots/app/android-settings.png" width="260"><br>設定</td>
</tr>
</table>

### 路由器首次設定網頁

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/portal-hello.png" width="230"><br>連上設定 Wi-Fi 自動彈出</td>
<td align="center"><img src="docs/screenshots/app/portal-wan.png" width="230"><br>連接寬頻</td>
<td align="center"><img src="docs/screenshots/app/portal-wifi.png" width="230"><br>Wi-Fi：共用或分開名稱、頻道、闊度</td>
</tr>
</table>

### Android 摺疊手機

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/fold-outer-home.png" width="180"><br>外屏</td>
<td align="center"><img src="docs/screenshots/app/fold-inner-home.png" width="300"><br>打開：側欄和地圖</td>
<td align="center"><img src="docs/screenshots/app/fold-inner-landscape.png" width="300"><br>打開，橫放</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/fold-half-open.png" width="300"><br>半開：側欄在摺痕左邊，內容在右邊</td>
<td align="center"><img src="docs/screenshots/app/fold-half-open-manage.png" width="300"><br>半開，管理</td>
<td></td>
</tr>
</table>

### Android App 功能

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-home.png" width="230"><br>已受保護，智能選擇協議</td>
<td align="center"><img src="docs/screenshots/app/phone-home-off.png" width="230"><br>未連接</td>
<td align="center"><img src="docs/screenshots/app/phone-lines.png" width="230"><br>選擇線路</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-home-router.png" width="230"><br>連上 VPN-HUB 路由器的 Wi-Fi，自動暫停</td>
<td align="center"><img src="docs/screenshots/app/phone-router.png" width="230"><br>路由器「總覽」：裝置、路由器、互聯網</td>
<td align="center"><img src="docs/screenshots/app/phone-home-paused.png" width="230"><br>暫停 30 分鐘</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-router-general.png" width="230"><br>路由器「一般」：Wi-Fi、裝置、線路</td>
<td align="center"><img src="docs/screenshots/app/phone-router-device.png" width="230"><br>逐部裝置揀全局 / 分流 / 直連</td>
<td align="center"><img src="docs/screenshots/app/phone-router-rules.png" width="230"><br>自訂網域規則</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-router-devices.png" width="230"><br>路由器「總覽」：裝置圍住路由器</td>
<td align="center"><img src="docs/screenshots/app/phone-router-vpns.png" width="230"><br>路由器直接加入 Surfshark 等 VPN</td>
<td align="center"><img src="docs/screenshots/app/phone-router-mode.png" width="230"><br>這部路由器用作：客戶端或伺服器</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-router-advanced.png" width="230"><br>路由器「進階」</td>
<td align="center"><img src="docs/screenshots/app/phone-router-server.png" width="230"><br>用作伺服器時的「總覽」</td>
<td align="center"><img src="docs/screenshots/app/phone-router-setup.png" width="230"><br>首次設定：逐個頻段的 Wi-Fi</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/app/phone-profiles.png" width="230"><br>訂閱</td>
<td align="center"><img src="docs/screenshots/app/phone-settings.png" width="230"><br>設定</td>
<td align="center"><img src="docs/screenshots/app/icon.png" width="230"><br>App 圖示：一般、深色、單色</td>
</tr>
</table>

### Mac（macOS，原生 SwiftUI，選單列）

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/macos-home.png" width="200"><br>已受保護</td>
<td align="center"><img src="docs/screenshots/app/macos-home-dark.png" width="200"><br>深色模式</td>
<td align="center"><img src="docs/screenshots/app/macos-settings.png" width="200"><br>設定</td>
<td align="center"><img src="docs/screenshots/app/macos-manage.png" width="200"><br>管理（深色）</td>
</tr>
</table>

按選單列的盾牌圖示彈出；不佔 Dock，按右下角「⋯」結束。

### Windows

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/windows-home.png" width="420"><br>連接</td>
<td align="center"><img src="docs/screenshots/app/windows-settings.png" width="420"><br>設定：系統代理或 TUN 全局（需系統管理員）</td>
</tr>
</table>

### Linux 桌面

<table>
<tr>
<td align="center"><img src="docs/screenshots/app/linux-home.png" width="420"><br>連接</td>
<td align="center"><img src="docs/screenshots/app/linux-settings.png" width="420"><br>設定：SOCKS5 / HTTP 代理或 TUN</td>
</tr>
</table>

### Linux 伺服器：一鍵安裝

<img src="docs/screenshots/server/linux-install.png" width="760">

### Docker 伺服器

<img src="docs/screenshots/server/docker-run.png" width="760">

### 伺服器管理面板（Linux / Docker 相同）

<img src="docs/screenshots/panel/desk-dashboard.png" width="860">

<table>
<tr>
<td align="center"><img src="docs/screenshots/panel/desk-users.png" width="420"><br>用戶：在線狀態、協議、用量、現時速度</td>
<td align="center"><img src="docs/screenshots/panel/desk-drawer.png" width="420"><br>用戶的鏈接和二維碼</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/panel/desk-reports.png" width="420"><br>封鎖紀錄</td>
<td align="center"><img src="docs/screenshots/panel/desk-update.png" width="420"><br>軟件更新</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/panel/desk-login.png" width="420"><br>登入</td>
<td align="center"><img src="docs/screenshots/panel/desk-users-light.png" width="420"><br>跟隨系統的淺色模式</td>
</tr>
<tr>
<td align="center" colspan="2"><img src="docs/screenshots/panel/mobile-dashboard.png" width="200"> <img src="docs/screenshots/panel/mobile-users.png" width="200"><br>手機瀏覽</td>
</tr>
</table>

### 路由器管理介面（vhOS）

在瀏覽器打開路由器的地址（通常是 `http://192.168.1.1`）就見到。右上角揀「簡易」、「進階」或「高級」；「高級」是 OpenWrt 全部原有頁面。以下是示範資料。

<table>
<tr>
<td align="center"><img src="docs/screenshots/luci/vhos-home.png" width="420"><br>簡易：首頁</td>
<td align="center"><img src="docs/screenshots/luci/vhos-devices.png" width="420"><br>簡易：裝置（深色）</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/vhos-wifi.png" width="420"><br>簡易：Wi-Fi</td>
<td align="center"><img src="docs/screenshots/luci/vhos-vpn.png" width="420"><br>簡易：VPN，用路由器自己的 Surfshark</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/vhos-split.png" width="420"><br>進階：分流（深色）</td>
<td align="center"><img src="docs/screenshots/luci/vhos-settings.png" width="420"><br>進階：設定，揀客戶端或伺服器</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/vhos-server.png" width="420"><br>用作伺服器時的「伺服器」頁</td>
<td align="center"><img src="docs/screenshots/luci/vhos-overview.png" width="420"><br>高級：OpenWrt 原有頁面</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/vhos-login.png" width="420"><br>登入</td>
<td align="center"><img src="docs/screenshots/luci/vhos-phone-home.png" width="130"> <img src="docs/screenshots/luci/vhos-phone-devices.png" width="130"> <img src="docs/screenshots/luci/vhos-phone-vpn.png" width="130"><br>手機</td>
</tr>
</table>

### 不用 vhOS 時：伺服器（LuCI）

<table>
<tr>
<td align="center"><img src="docs/screenshots/luci/server-overview.png" width="420"><br>總覽：協議與端口</td>
<td align="center"><img src="docs/screenshots/luci/server-users.png" width="420"><br>用戶</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/server-user-qr.png" width="420"><br>用戶二維碼</td>
<td></td>
</tr>
</table>

### 不用 vhOS 時：客戶端（LuCI）

<table>
<tr>
<td align="center"><img src="docs/screenshots/luci/client-overview.png" width="420"><br>線路、封鎖偵測、最近動態</td>
<td align="center"><img src="docs/screenshots/luci/client-pairing.png" width="420"><br>App 配對二維碼</td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/luci/client-settings.png" width="420"><br>設定</td>
<td></td>
</tr>
</table>


## 協議怎麼選

| 協議 | 抗封鎖 | 速度 | 建議用途 |
|---|---|---|---|
| **VLESS-Reality** | ★★★★★ | ★★★★ | 首選。偽裝成訪問真實 HTTPS 網站，主動探測也看不出 |
| **Hysteria2** | ★★★★ | ★★★★★ | 線路差 / 丟包高時最快；UDP 被 QoS 的網絡效果較差 |
| **Shadowsocks 2022** | ★★★ | ★★★★ | 輕量，路由器友好 |
| **VMess-WS** | ★★★ | ★★★ | 相容舊客戶端；可再套 CDN |
| **WireGuard** | ★ | ★★★★★ | 特徵明顯，在中國大陸**很容易被識別封鎖**，適合海外 / 非審查網絡或作備用 |
| **OpenVPN** | ★ | ★★ | 同上，主要為相容需要 OpenVPN 的設備 |

客戶端預設使用「智能選擇」：由最難被識別的線路開始用，被封鎖時自動逐條試其他線路；
亦可改為「最低延遲」或手動選擇。

## ⚠️ 先讀：限制與注意事項

- **端口輪換只能應付「封端口」**。若 GFW 直接封鎖伺服器 **IP**，換端口無效，只能換 IP（雲服務商換彈性 IP 後，在面板「設定」改公開地址即可，訂閱會自動更新）。
- **雲服務商的安全組 / 防火牆**必須放行：面板端口（預設 TCP 8443）及整個輪換範圍（預設 **TCP+UDP 20000-60000**）。本機的 ufw / firewalld 由安裝腳本處理，雲端安全組要自己在控制台設定。
- WireGuard / OpenVPN 流量特徵明顯，不建議在中國大陸作主力。
- 面板預設使用自簽證書；App 匯入鏈接已內含證書指紋（pin），不會被中間人攻擊。若有網域，可在面板「設定 → TLS / SSL 證書」或 App「管理 → 伺服器 → TLS 證書」免費申請 Let's Encrypt 證書，到期前自動續期。驗證網域有兩種方法：DNS 驗證（Cloudflare、DNSPod、阿里雲、DuckDNS，可直接用 DDNS 的帳戶，不用開端口）或 80 端口驗證。也可在面板貼上或上載自己的證書和私鑰。兩者都即時生效，不用重新啟動。用網域證書時，經 IP 連接的裝置仍然收到自簽證書，所以早前用 IP 匯入的 App 和路由器不受影響。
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

**更新**：Docker 版同樣可以在面板「設定 → 軟件更新」或 `docker compose exec vpnhub vpnhub update now` 直接更新，不用重建容器。新版本存放在資料目錄的 `data/bin/vpnhub`，所以重啟或重建容器後仍然有效；之後若 `docker compose pull` 拉到更新的映像，會自動改用映像內的版本。想回到映像內的版本，刪除 `data/bin` 再 `docker compose restart` 即可。（sing-box 跟隨映像，更新 sing-box 仍需 `docker compose pull && docker compose up -d`。）

### 3. OpenWrt 路由器當伺服器（22.03+，fw4）

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host <WAN IP 或 DDNS> --user alice
```

路由器連不上 GitHub 時，在電腦下載 `VPN-HUB-OpenWrt-<CPU>.tar.gz`（Releases 頁面「路由器連不上 GitHub？」有 CPU 對照表和下載連結；opkg 和 apk 通用），上載到路由器 `/tmp` 解壓，然後執行
`sh VPN-HUB-OpenWrt-<CPU>/install.sh --server --host <WAN IP 或 DDNS> --user alice`。管理介面在路由器網頁的「伺服器」頁。

客戶端和伺服器是同一個安裝包，同一時間只用一個。已經當客戶端的路由器，在路由器網頁「進階 → 設定」或 App 的路由器頁「進階 → 這部路由器用作」改為伺服器即可，指令是 `vpnhub-client mode server --host <WAN IP 或 DDNS> --admin-pass <密碼>`；改回來是 `vpnhub-client mode client`。空間太小的路由器只會安裝客戶端。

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
vpnhub update                     # 檢查 GitHub 新版本（update now [版本] 立即安裝，update tonight [版本] 在維護時段安裝；只可以升級）
vpnhub ddns                       # DDNS 狀態（ddns update 立即更新，ddns set ... 設定，ddns off 關閉）
vpnhub passkey                    # 通行密鑰狀態（passkey off 關閉「登入時需要通行密鑰」，遺失通行密鑰時用）
```

- **軟件更新**：面板「設定 → 軟件更新」可檢查及安裝 GitHub 上的新版本。修正版（1.2.3 → 1.2.4）預設發佈後自動安裝；功能更新（1.2 → 1.3）預設在凌晨 03:00–05:00 安裝。每次更新都會核對 SHA256SUMS，舊版本保留為 `vpnhub.old`。Docker 版同樣可在面板更新（見上方 Docker 一節）。

`vpnhub user show alice` 會列出：App 匯入鏈接（`vpnhub://import?...`）、訂閱鏈接、各協議分享鏈接。

### DDNS 動態域名

伺服器沒有固定 IP（例如家用寬頻、會換 IP 的雲主機）時，讓域名自動跟着 IP 走。每 5 分鐘檢查一次公網 IP，有變才更新；每天另外確認一次，免費服務不會因為太久沒更新而收回域名。

- **管理面板**：「設定 → DDNS 動態域名」，揀服務商、填域名和 Token（或用戶名 / 密碼），儲存後立即更新，上方顯示目前 IP 和結果。開啟「用這個域名作為公開地址」，所有用戶的訂閱自動改用域名連接。
- **OpenWrt**：LuCI「服務 → VPN-HUB → DDNS」。
- **命令列**：

```bash
vpnhub ddns set --provider cloudflare --domain vpn.example.com --token <API Token> --public-host
vpnhub ddns set --provider duckdns --domain myname.duckdns.org --token <Token>
vpnhub ddns set --provider noip --domain myname.ddns.net --user <用戶名> --pass <密碼>
vpnhub ddns set --provider dnspod --domain vpn.example.com --token <ID>,<Token>
vpnhub ddns set --provider aliyun --domain vpn.example.com --user <AccessKey ID> --pass <AccessKey Secret>
vpnhub ddns                       # 狀態
vpnhub ddns update                # 立即更新
vpnhub ddns off                   # 關閉
```

| 服務商 | 需要 |
|---|---|
| Cloudflare | 有「Zone:Read」和「DNS:Edit」權限的 API Token；記錄不存在時自動建立（不經 Cloudflare 代理） |
| DuckDNS、dynv6 | 網站上的 Token |
| No-IP、Dynu | 帳戶用戶名和密碼（Dynu 可用 IP 更新密碼） |
| DNSPod（騰訊雲） | `ID,Token` 格式的 API Token |
| 阿里雲 | AccessKey ID 和 AccessKey Secret。請在 RAM 控制台新增一個只有 `AliyunDNSFullAccess` 權限的子用戶，用它的 AccessKey，不要用主帳戶的 |
| 其他 DynDNS2 服務 | 更新伺服器（例如 `members.dyndns.org`）、用戶名、密碼 |
| 自訂網址 | 任何 http(s) 網址，`{ip}`、`{type}`（A / AAAA）、`{domain}` 會被替換 |

可加 `--ipv6` 同時更新 AAAA 記錄，`--interval 10m` 改檢查間隔，`--zone example.com` 指定主域名（Cloudflare / DNSPod / 阿里雲，一般自動判斷）。

## 客戶端

### 自研 App（Android / iOS / macOS / Windows / Linux）

位於 `clients/flutter`，Flutter + sing-box 核心；iPhone 和 Mac 的畫面是原生 SwiftUI（`clients/flutter/apple/VPNHubUI`），背後同樣執行 Flutter 的 Dart 邏輯（不顯示 Flutter 畫面，經 `lib/native_bridge.dart` 交換狀態）。功能：

- 掃 QR 碼 / 貼上 / 點擊 `vpnhub://` 鏈接匯入訂閱（自動驗證伺服器證書指紋）
- 一鍵連接；**智能選擇**（由最難被識別的線路開始，連不上才換）、最低延遲或手動選節點
- **防封自動化**：連接期間每 10 分鐘檢查伺服器是否已輪換端口並自動更新設定；定時測試節點，分辨端口被封、協議被識別、伺服器 IP 被封和本地斷網，自動回報伺服器換新
- **暫停**：15 分鐘 / 30 分鐘 / 2 小時後自動恢復（Android 由系統服務計時，iOS / 電腦版需 App 保持運行）
- **VPN-HUB 路由器**：自動發現區域網絡內裝了 VPN-HUB 客戶端的 OpenWrt（包括其下的子路由 / 旁路由），輸入路由器密碼或掃 LuCI 上的二維碼配對一次，之後可在 App 查看線路、切換節點、修改設定、立即偵測；連上這部路由器的網絡時自動暫停本機 VPN，離開後自動恢復；如在路由器網絡內手動開啟則不會被暫停（可在設定關閉自動暫停）
- 國內網站直連（可關閉）

| 平台 | 安裝 | 說明 |
|---|---|---|
| Android 7+ | Releases 下載 `VPN-HUB-Client-Android.apk`（64 位元手機、平板、x86_64 模擬器通用） | 系統 VPN（VpnService），需允許 VPN 權限 |
| iOS 16+ | 需自行簽名（見下） | NetworkExtension 封包隧道 |
| macOS 13+ | `VPN-HUB-Client-macOS.dmg` | 拖入「應用程式」；未簽名：首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows 10+ | `VPN-HUB-Client-Windows.zip` | 解壓後執行 `vpnhub.exe`；TUN 模式需「以系統管理員身分執行」 |
| Linux | `VPN-HUB-Client-Linux.tar.gz`（解壓後執行 `VPN-HUB/vpnhub`） | 代理模式：在系統 / 瀏覽器設定 SOCKS5/HTTP `127.0.0.1:2080`；TUN 模式會要求 root 密碼 |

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

### OpenWrt 路由器客戶端（全屋翻牆）

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

**路由器連不上 GitHub（例如在內地）**：在面板打開用戶，複製「路由器安裝指令（OpenWrt，經這部主機下載）」，在路由器的 SSH 貼上執行。安裝包由你的主機轉發，不經 GitHub；安裝完已經加好這位用戶的 VPN。之後按「更新」也是先經主機下載，主機不行才試 GitHub。主機用自簽證書時，指令內的校驗碼會先核對腳本再執行；主機沒有 HTTPS 就不提供這個指令。

完全離線的話，也可以在電腦下載 `VPN-HUB-OpenWrt-<CPU>.tar.gz`（opkg 和 apk 通用；Releases 頁面「路由器連不上 GitHub？」有 CPU 對照表和下載連結），上載到路由器 `/tmp` 解壓，然後執行
`sh VPN-HUB-OpenWrt-<CPU>/install.sh 'vpnhub://import?...'`。安裝包內的 `使用方法.txt` 有完整步驟；kmod-tun 等依賴仍需連到 OpenWrt 軟件源。

**容量**：路由器用的 sing-box 是精簡版，只編譯 VPN-HUB 用到的協議（VLESS-Reality、VMess、Shadowsocks、Hysteria2、WireGuard、OpenVPN、TUN），再用 UPX 壓縮；
LuCI 的 JS / CSS 打包時已壓縮，主題字型只保留拉丁字母。安裝後大小（實測）：

| 部分 | 安裝後大小 | 原本 |
|---|---|---|
| sing-box（精簡版） | 9.5 MB（mips）、9.7 MB（mipsel / armv7）、10 MB（arm64）、12 MB（x86_64） | 官方版 85–103 MB |
| `vpnhub`（只有伺服器需要） | 2.5 MB（arm64 / mipsel）、2.9 MB（x86_64） | 8.5–10 MB |
| 路由器客戶端 + LuCI | 約 140 KB | |
| vhOS 主題 | 約 75 KB | |

UPX 壓縮的程式啟動時會先解壓到記憶體，比未壓縮版多用約 10 MB RAM，建議路由器有 128 MB RAM 或以上。
精簡版已包含在路由器安裝包內（一行安裝指令也是下載同一個安裝包）。

安裝 sing-box（TUN + auto_redirect），每 30 分鐘更新訂閱。平時每 4–9 分鐘只測試使用中的線路，連不上才逐條試其他線路；
連續失敗的端口 / 協議自動回報伺服器換新。

- **路由器網頁**：「VPN」頁查看和切換線路、加入 VPN、配對 App；「進階」有分流、多跳、DDNS 和設定。沒有加入 VPN 時不會顯示這些設定。
- **路由器自己的 VPN**：不經 VPN-HUB 主機，直接加入 Surfshark（貼上私鑰）、NordVPN（貼上 access token）、WireGuard / OpenVPN 設定檔，或 vless、vmess、ss、hysteria2 等節點連結，可以加幾個再切換。未加入 VPN 時，路由器網頁的選單和首頁都有「加入 VPN」；用 OpenWrt 原本的主題就在「服務 → VPN-HUB」。Surfshark 和 NordVPN 可以揀地區，加入之後也可以再改。第一部伺服器沒有回應會自動改試另一部，仍然連不上會寫明原因並用回原本的。未用真的 Surfshark 和 NordVPN 帳戶測試。
- **國內網站直連**：路由器偵測到自己在中國境內才可以開。在境外這個開關不能用，「國內網站」也會經 VPN；想個別網站直連，用網域規則。
- **DDNS**：「設定」頁下方的「DDNS 動態域名」，服務商和伺服器版相同（見 [DDNS 動態域名](#ddns-動態域名)）。地址取自路由器的 WAN 介面（WAN 是內網地址時，經 WAN 介面向外查詢），不會誤報 VPN 伺服器的 IP；每 5 分鐘和 WAN 重新連線時檢查。指令：`vpnhub-client ddns`（狀態）、`vpnhub-client ddns update force`（立即更新）；設定存於 `uci show vpnhub_client.ddns`。
- **vhOS 介面**：安裝時一併裝上（需要 OpenWrt 23.05 或更新）；不想用可加 `--no-theme`，或在「高級 → 系統 → 系統 → 語言與樣式」換回 Bootstrap。
- **一般路由器設定**：路由器網頁的「進階」和 App 的「進階」都有內網 IP、DHCP、固定 IP、端口開放、DMZ、UPnP、靜態路由、時區、定時重新啟動、指示燈和系統日誌。更改內網 IP 之後要用新地址連回路由器，5 分鐘內沒有裝置連回來就還原。UPnP 第一次開啟要下載 `miniupnpd-nftables`。去靜態路由的網絡不會經 VPN。
- **App 配對**：LuCI 按「顯示配對二維碼」，用手機 App 掃描；或在 App 輸入路由器管理密碼。只需配對一次。
- **首次設定**：安裝完成後會問「要重設網絡設定嗎？」，答 Yes 會再確認一次，答 No 就完成安裝。進入後路由器重新啟動，開一個 `VPN-HUB-Setup-XXXX` Wi-Fi（密碼在 SSH 畫面），手機連上會彈出設定網頁；沒有彈出就用瀏覽器打開畫面上的地址。之後想再做：`vpnhub-client setup`；中途取消並還原舊網絡設定：`vpnhub-client setup cancel`。安裝時加 `--no-setup` 就不會問。
- **在 App 設定路由器**：配對後在「管理」點選路由器，分「總覽」、「一般」、「進階」。更改 Wi-Fi 和還原備份之後，要用新網絡連回路由器確認，5 分鐘內沒有確認就還原舊設定。「重設路由器」要輸入密碼，會清除所有設定並返回首次設定，但保留已安裝的套件。
- **逐部裝置設定**：在 App 的路由器頁面點選區域網絡內任何一部裝置，揀「全局」（全部經 VPN）、「分流」（跟路由器規則，例如國內直連）或「直連」（不用 VPN，走普通網絡）。按 MAC 地址識別，裝置換 IP 都有效。
- **網域規則**：自訂哪些網域（或 IP / IP 段）一定經 VPN、哪些一定不經 VPN，包括所有子網域；對所有分流和全局裝置生效。
- 指令：`vpnhub-client status | update | check | import '<鏈接>' | pair-code | devices | unpair all`；
  `vpnhub-client lan`（列出裝置）、`device <MAC> <global|split|direct> [名稱]`、`domain add|del proxy|direct <網域>`。`--no-bypass` 讓國內流量也走代理。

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

# iPhone / Mac 的 SwiftUI 畫面（需 Xcode 26；ONLY=duo 只影 iPhone Duo，需 Xcode 27.1 和 hinge），用示範資料執行並截圖，不需要 Flutter
brew install xcodegen
clients/flutter/apple/Demo/screenshots.sh out
```

## CI / 發佈

- `.github/workflows/ci.yml`：每次推送執行伺服器單元測試（所有產生的設定都經 `sing-box check` 驗證）、端到端測試（nftables 與 iptables 兩種後端）、Flutter 靜態分析、shellcheck，並在 macOS 26 編譯 iPhone / Mac 的 SwiftUI 畫面、在模擬器截圖（`apple-screenshots`）。
- `.github/workflows/release.yml`：推送 `v*` tag（例如 `git tag v2.0.0 && git push origin v2.0.0`）後自動編譯並發佈：
  - `v<版本>`（Releases 頁面）：四個客戶端 App——`VPN-HUB-Client-Android.apk`（通用 APK）、`-macOS.dmg`、`-Windows.zip`、`-Linux.tar.gz`。
  - `files-v<版本>`（預發佈，安裝指令和面板更新用）：`VPN-HUB-Server-Linux-<CPU>.tar.gz`（12 款 CPU）、`VPN-HUB-OpenWrt-<CPU>.tar.gz`（5 款 CPU，另有一份舊檔名 `VPN-HUB-Client-OpenWrt-<CPU>.tar.gz` 給舊版路由器更新，`packaging/openwrt/make-bundles.sh`）、`SHA256SUMS`。
  - Docker 映像推送到 `ghcr.io/icebays/vpn-hub`。
  - 想要 `.ipk` / `.apk` 套件可自行用 `packaging/openwrt/build-packages.sh` 建置。
  - Android 簽名：Android 只接受用同一條 key 簽名的更新，所以發佈前要先設定一次。在自己的電腦執行 `sh clients/flutter/android/make-key.sh`，把結果加到 repo Secrets 的 `ANDROID_KEYSTORE_BASE64` 和 `ANDROID_KEYSTORE_PASSWORD`。key 要永久備份，遺失後所有人都要刪除舊 App 重裝。沒有設定時，發佈 tag 會在 Android 一步停下；手動試建則用臨時 key。`ANDROID_KEY_ALIAS`（預設 `vpnhub`）和 `ANDROID_KEY_PASSWORD`（預設與 keystore 相同）可不設定。

## 測試狀態

| 部分 | 驗證情況 |
|---|---|
| 伺服器控制面、端口輪換、防火牆（nft / iptables） | 單元測試 + 端到端測試：6 個協議在輪換前後皆可連通、寬限期舊端口可用、回報觸發換端口、內部端口隱藏、官方 OpenVPN 客戶端可連 |
| 管理面板 | 瀏覽器自動化測試（登入、新增用戶、QR 碼、修改設定、手動輪換）；經反向代理 / 子路徑登入；從假 GitHub 發佈一鍵更新（同一 PID 重新執行） |
| OpenWrt 套件與 LuCI | `.ipk` 在 OpenWrt 24.10、`.apk` 在 OpenWrt 25.12 容器實際安裝、初始化、連接、移除；LuCI 兩個 App 及 vhOS 主題（深色 / 淺色、電腦 / 手機）以瀏覽器測試；路由器偵測到被封端口並回報，伺服器即時換端口 |
| App ↔ 路由器 | 整合測試：密碼配對、一次性二維碼配對、讀取狀態、修改設定、自動暫停、取消配對 |
| 路由器設定與首次設定 | `clients/openwrt/test/router_test.py` 在 OpenWrt 24.10 和 23.05 容器執行（CI 每次都跑）：Wi-Fi 設定檔和自動還原、寬頻、端口、訪客網絡、暫停和時間表、用量、備份還原、首次設定和彈出網頁。未在有真 Wi-Fi 的路由器測試 |
| 逐部裝置規則 | OpenWrt 容器 + 區域網絡內另一部裝置實測：封鎖直連路徑後，全局 / 分流經 VPN 成功、直連和「一定不經 VPN」規則走普通網絡 |
| Docker 映像 | 實際建置並啟動，自動初始化、規則生效、面板可訪問；容器內從假 GitHub 發佈一鍵更新（PID 1 原地重新執行），重啟、重建容器後保持新版本，拉取更新映像後改用映像版本 |
| App 核心邏輯（Linux 桌面版） | 整合測試 `integration_test/connect_test.dart`：匯入 → 連接 → 6 個協議逐一切換並實際傳輸 → 斷開 |
| Android | 編譯通過（debug / release APK），原生 VPN 部分未在真機測試 |
| iPhone / Mac 原生畫面 | CI 在 macOS 26 用示範資料在 iPhone、iPad 模擬器和 Mac 執行並截圖。另一個 job 在 Xcode 27.2 的 iPhone Duo 模擬器截圖：合上、打開、橫放和半開，其中開合用 `hinge` 模擬 Device Hub 的鉸鏈角度。正式版的 IPA 和 DMG 用 Xcode 27 編譯；正式 App 在模擬器啟動、在 macOS 從選單列打開並截圖（`smoke-ios`、`smoke-macos`）；iPhone Duo 和 VPN 部分未在真機測試 |
| Windows | 由 CI 編譯，未在實機測試 |

## 目錄結構

```
server/
  hub/                 vpnhub 控制面（Go）：設定產生、端口輪換、防火牆、訂閱、管理面板
  docker/              Dockerfile、docker-compose.yml、entrypoint
  install.sh           Linux 一鍵安裝
  openwrt/             OpenWrt 伺服器安裝腳本、LuCI App（luci-app-vpnhub）
  scripts/             發佈編譯腳本
  test/e2e.sh          端到端測試（網絡命名空間模擬客戶端 / 伺服器）
clients/
  flutter/             跨平台 App（Android / iOS / macOS / Windows / Linux）
    apple/VPNHubUI/    iPhone / Mac 的 SwiftUI 畫面（Swift package）；apple/Demo/ 示範 App 和截圖腳本
  mobile-core/         iOS 用的 sing-box gomobile 封裝
  openwrt/             OpenWrt 路由器客戶端、App 用的區域網絡 API、LuCI App（luci-app-vpnhub-client）、LuCI 主題（luci-theme-vhos）
packaging/openwrt/     路由器安裝包（make-bundles.sh）、精簡版 sing-box、.ipk / .apk 套件建置
docs/                  反向代理設定、截圖
```

## 致謝

- [sing-box](https://github.com/SagerNet/sing-box)（GPL-3.0）— 所有協議的核心
- [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel)（MIT）— 手機端 TUN ↔ SOCKS 轉發
- 地圖：[Natural Earth](https://www.naturalearthdata.com/)（公有領域）國界和機場資料，由 `clients/flutter/tool/build_map.py` 轉換
- 規則集：[SagerNet/sing-geosite](https://github.com/SagerNet/sing-geosite)、[SagerNet/sing-geoip](https://github.com/SagerNet/sing-geoip)
