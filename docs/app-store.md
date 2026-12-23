# App Store 上架資料

App Store Connect 每一欄要填的內容，複製貼上就可以用。字數已按 Apple 的上限計好。

**自動填寫**：GitHub Actions 的「App Store listing」可以經 App Store Connect API 自動填好大部分內容，包括文字、截圖、類別、年齡分級、價格、提供地區、版本和 build，以及審核備註。文字取自 `clients/flutter/ios/appstore/listing.json`。

它不會幫你提交審核。下面幾樣要你自己在網站做：
- App Privacy（API 做不到）
- 審核聯絡人資料
- 最後按 Submit

把測試鏈接加到 repo secret `APPLE_REVIEW_LINK`，備註就會自動附上。

帶 ⚠️ 的位置要你自己填，例如測試伺服器的鏈接。

## 1. App 資料（App Information）

| 欄位 | 內容 |
|---|---|
| 類別（Primary Category） | 工具程式 Utilities |
| 次類別（Secondary） | 生產力 Productivity |
| 私隱政策網址 | `https://github.com/icebays/vpn-hub/blob/main/PRIVACY.md` |
| 年齡分級 | 所有問題答「無」，結果為 4+ |
| 提供地區（Pricing and Availability） | **剔除中國大陸**。VPN App 在中國大陸 App Store 不能上架，留着會被拒。 |
| 價格 | 免費 |

## 2. 商店文字：繁體中文（Chinese, Traditional）

**副標題**（30 字以內）

```
連接你自己的私人伺服器
```

**宣傳文字**（170 字以內，隨時可改，不用重新審核）

```
自架伺服器的專用客戶端：自動選擇最穩定的線路，伺服器更換端口時自動更新，在地圖上一眼看到所有主機。不出售服務，不收集資料。
```

**關鍵字**（100 字元以內，用逗號分隔，不要空格）

```
自架,私人伺服器,客戶端,路由器,OpenWrt,多跳,家庭網絡,遠端連線,端口,協議,管理面板,伺服器管理
```

**描述**

```
VPN-HUB 是 VPN-HUB 伺服器的客戶端。伺服器由你自己或你的管理員架設，可以用 Linux、Docker 或 OpenWrt 路由器。App 本身不提供任何伺服器或 VPN 服務，也不需要註冊帳戶。

加入伺服器
掃描管理員給你的二維碼、點擊分享連結，或用 NFC 一碰就加入。

自動選擇線路
支援多種協議，按你當前的 Wi-Fi 或流動數據，自動選出最穩定、延遲最低的一條。網絡變了會重新選擇。

端口自動更新
伺服器定時更換端口時，App 會自動取得新設定，不用重新匯入。

世界地圖
在地圖上看到所有主機和你大約的位置，直接點選就可以連接。

多跳
如管理員已開啟，可以經你的伺服器再連到其他出口國家，並選擇哪些裝置和網域使用。

暫停
暫停 15 分鐘、30 分鐘或 2 小時，時間到自動恢復。

路由器
尋找和控制家中的 VPN-HUB 路由器，逐部裝置設定使用方式。

伺服器管理
管理員可以在 App 內查看伺服器狀態、管理用戶、更換端口和更新軟件，支援通行密鑰（Face ID）登入。

私隱
不含廣告、分析或追蹤工具。不收集、不出售、不披露任何資料。你的伺服器清單只儲存在你的裝置上。

VPN-HUB 是開放原始碼軟件：https://github.com/icebays/vpn-hub
```

## 3. 商店文字：英文（English (U.S.)）

**Subtitle**

```
Connect to your own server
```

**Promotional Text**

```
The client for servers you run yourself: picks the steadiest line, follows port changes on its own, and shows every server on a map. No service sold, no data collected.
```

**Keywords**

```
self-hosted,private server,client,router,OpenWrt,multi hop,home network,remote access,admin panel
```

**Description**

```
VPN-HUB is the client for VPN-HUB servers that you or your administrator run, on Linux, Docker or an OpenWrt router. The app itself provides no servers and no VPN service, and needs no account.

Add a server
Scan the QR code your administrator gives you, tap a share link, or touch phones with NFC.

Picks the line for you
Several protocols are supported. The app picks the steadiest, fastest one for the Wi-Fi or mobile network you are on, and picks again when the network changes.

Follows port changes
When your server changes its ports, the app fetches the new settings by itself. Nothing to import again.

World map
See every server and your approximate location on a map, and tap one to connect.

Multi Hop
If your administrator has turned it on, go through your server on to another exit country, and choose which devices and domains do.

Pause
Pause for 15 minutes, 30 minutes or 2 hours; it resumes by itself.

Router
Find and control the VPN-HUB router at home, and set each device's mode.

Server admin
Administrators can see the server's status, manage users, change ports and update the software from the app, and sign in with a passkey (Face ID).

Privacy
No ads, analytics or tracking. No data collected, sold or disclosed. Your server list stays on your device.

VPN-HUB is open source: https://github.com/icebays/vpn-hub
```

**支援網址（Support URL）**：`https://github.com/icebays/vpn-hub/issues`

## 4. App 私隱（App Privacy）

「Data Collection」揀 **No, we do not collect data from this app**。

App 只連接三類地方：你加入的伺服器、網絡測試網址和 Cloudflare 的位置判斷。三者都不會把資料交給開發者或用作追蹤，所以符合 Apple 對「不收集」的定義。

## 5. 審核資料（App Review Information）

**登入資料**：不用填帳戶和密碼，因為 App 沒有帳戶。剔走「Sign-in required」。

**測試伺服器**（⚠️ 必須提供，否則審核員連接不到，會以「功能不完整」拒絕）：

1. 在你的伺服器管理面板新增一個用戶，例如叫 `apple-review`。
2. 有效期設 90 日或以上，然後複製它的分享鏈接。
3. 貼到下面備註的 ⚠️ 位置。審核期間不要停用這個用戶。

**備註（Notes）**，用英文：

```
VPN-HUB is a client for self-hosted servers. It does not offer a VPN service.

- We do not operate any VPN servers, sell any subscriptions or service, or have user accounts. There are no in-app purchases.
- Users connect only to servers that they, or their own organization, run with the open-source VPN-HUB server software (https://github.com/icebays/vpn-hub). The server address and keys come from that server's administrator as a QR code or link.
- The tunnel uses NETunnelProviderManager with a packet tunnel extension.
- The app collects no data, and does not sell, use or disclose any data to third parties. Privacy policy: https://github.com/icebays/vpn-hub/blob/main/PRIVACY.md
- The "Multi Hop" feature only appears when the administrator of the user's own server has set it up with their own provider account on that server.

How to test (the interface follows the device's language: English, Traditional Chinese, Simplified Chinese or Cantonese; the names below are the English ones):
1. Copy this link on the test device: ⚠️ <paste the apple-review share link here>
2. Open VPN-HUB, tap Paste a link, and allow the VPN configuration when iOS asks.
3. Tap Connect. The status changes to Protected and the map draws a line to the server.
4. Optional: the chip at the top right (Line) lists the protocols; Pause pauses the tunnel.

The test server stays online during review. Thank you.
```

**聯絡資料**：填你的名字、電話和電郵。只有審核團隊看得到，不會公開。

## 6. 出口合規（Export Compliance）

上載的 build 會問這幾條。App 用標準加密協議（TLS、WireGuard 等），不是自己發明的加密，建議這樣答：

1. 「Does your app use encryption?」→ **Yes**
2. 「Does your app qualify for any of the exemptions…?」→ **No**。VPN 加密的是用戶的流量，不屬於只用作驗證或 HTTPS 的豁免。
3. 「Does your app implement any encryption algorithms that are proprietary or not accepted as standards?」→ **No**，揀「Standard encryption algorithms instead of, or in addition to, using or accessing the encryption within Apple's operating system」。
4. 如問到法國：在法國上架要先向法國當局申報。未申報就在提供地區剔除法國。

答完之後，TestFlight 的 build 就可以安裝。

美國出口規定：這類用標準加密的大眾市場軟件，每年 2 月 1 日前要向美國商務部 BIS 提交一份年度自我分類報告（電郵 CSV）。

上面是常見做法，不是法律意見。最終怎樣答由你決定。

## 7. 截圖

| 裝置 | 尺寸 | 要求 |
|---|---|---|
| iPhone 6.9 吋 | 1320 × 2868 | 一定要有 iPhone 截圖。較細的型號由 Apple 自動縮放 |
| iPad 13 吋 | 2064 × 2752 | App 支援 iPad，所以一定要有 |
| iPhone Duo 打開（內屏） | 2007 × 2853 | 用 iOS 27.1 SDK 或以上的 App，2027 年 4 月起一定要有。交了之後，商店頁會顯示「為 iPhone Duo 而設」的標記 |
| iPhone Duo 合上（外屏） | 1398 × 2034 | 同上 |

尺寸和日期以 Apple 的 [Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) 為準。

加好標題的圖在 `clients/flutter/ios/appstore/screenshots`。「App Store listing」有三個選項：

- `framed`：上載上面這批圖
- `plain`：即場用模擬器拍新的，直接上載，不加標題
- `take`：只拍新的，不改動 App Store Connect

iPhone Duo 的圖經 App Asset Library 上載，因為舊的截圖 API 沒有這個型號。

截圖裏不要出現「翻牆」等字眼，也不要出現真實伺服器的 IP 地址。

## 被拒的話

如以 5.4 拒絕（「VPN 只限機構帳戶」），在 Resolution Center 回覆，重申 App 不提供 VPN 服務，只連接用戶自己架設的伺服器，引用上面的備註。

仍然不接受的話，可以上訴到 App Review Board。最後一步是把開發者帳戶轉為機構帳戶，bundle ID 和 App 都會保留。
