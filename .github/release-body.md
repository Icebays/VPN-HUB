## 客戶端：一部裝置一個檔案

| 你的裝置 | 下載 | 安裝 |
|---|---|---|
| Android 手機 / 平板 | **[VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Android.apk)** | 打開檔案安裝（64 位元 Android 7 或以上通用，近年的手機都是） |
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

| `DISTRIB_ARCH` 開頭 | 安裝包（客戶端和伺服器都在內） |
|---|---|
| `x86_64` | [VPN-HUB-OpenWrt-amd64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-amd64.tar.gz) |
| `aarch64_` | [VPN-HUB-OpenWrt-arm64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-arm64.tar.gz) |
| `arm_cortex-a7`、`arm_cortex-a9`、`arm_cortex-a15` 等 | [VPN-HUB-OpenWrt-armv7](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-armv7.tar.gz) |
| `mipsel_` | [VPN-HUB-OpenWrt-mipsle-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-mipsle-softfloat.tar.gz) |
| `mips_` | [VPN-HUB-OpenWrt-mips-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-mips-softfloat.tar.gz) |

上載到路由器 `/tmp`，解壓後按檔案內的 `使用方法.txt` 安裝：

```sh
cd /tmp && tar -xzf VPN-HUB-OpenWrt-arm64.tar.gz
sh VPN-HUB-OpenWrt-arm64/install.sh 'vpnhub://import?...'
```

</details>

## @TAG@ 有甚麼新東西

**修正和新功能（v3.7.1）**

- **路由器加入 Surfshark 等 VPN 更可靠**：第一部伺服器沒有回應時，會自動改試另一部；加入時會先看路由器在哪裡，選最近的伺服器。仍然連不到，會寫明原因：伺服器不回應這組金鑰，或者連到伺服器但上不到網。失敗後，全屋馬上恢復上網。
- **路由器網頁清楚見到「加入 VPN」**：未加入 VPN 時，選單和首頁都有按鈕。用 OpenWrt 原本的主題也可以，在「服務 → VPN-HUB」加入 Surfshark、NordVPN、設定檔或分享連結。
- **網頁有開場動畫**，和 App 一樣：伺服器管理面板、路由器網頁和首次設定頁，每個分頁播放一次。系統開了「減少動態效果」就只顯示標誌。

**新功能（v3.7.0）：路由器新介面、路由器自己的 VPN、伺服器和客戶端二合一**

- **路由器管理網頁全新設計（vhOS）**：分「簡易」、「進階」、「高級」，常用的設定一頁就找到；「高級」保留 OpenWrt 全部原有頁面。首頁由左至右是裝置、路由器、互聯網，「裝置」頁畫出每部裝置怎樣連到路由器。App 的路由器頁也是同一個畫法。
- **路由器可以直接加入其他 VPN**：Surfshark、NordVPN、WireGuard / OpenVPN 設定檔，或 vless、vmess、ss、hysteria2 等節點連結，不用經 VPN-HUB 主機。可以加幾個再切換，逐部裝置和逐個網域的分流一樣有效。
- **OpenWrt 伺服器和客戶端二合一**：只有一個安裝包，在路由器網頁或 App 的設定揀「客戶端」或「伺服器」，同一時間只用一個，兩邊的設定各自保留。舊版本如果兩個都裝了，更新後會維持原狀，直到你揀其中一個。
- **沒有加入 VPN 就不顯示 VPN 的設定**，路由器可以只當一般路由器使用。
- **伺服器更新可以揀版本**：有幾個新版本時，在面板或 App 揀要哪一個。只可以升級，不可以裝回舊版。揀了較舊的一個之後，跳過的版本不會自動安裝。
- **「國內網站直連」只在中國境內可以開**：路由器偵測到自己在境外時，開關會變灰，國內網站也會經 VPN。想個別網站直連，請用網域規則。
- **修正：關閉 DDNS 後，公開地址會自動改回公網 IP**。以前會一直停留在 DDNS 的域名，IP 一變用戶就連不上。如果你早已關閉 DDNS，更新後在「設定 → DDNS」按「改用公網 IP」即可；「公開 IP 或域名」留空儲存，也會自動填上公網 IP。
- **新標誌**，iPhone 開 App 時有過場動畫。
- DDNS 用 Cloudflare 時，按一下就打開已選好權限的 Token 頁面。
- **不用開 GitHub 也可以安裝和更新**：你的主機就是下載站。用戶分享頁可以直接下載 Android、Windows、macOS 和 Linux App；面板的用戶頁多了一句「路由器安裝指令」，OpenWrt 路由器貼上就會經主機下載安裝，並加好 VPN；路由器之後按「更新」也先經主機。主機邊收邊傳，不佔空間。主機要先更新到這個版本

**新功能（v3.6.2）：阿里雲 DDNS、免費證書、Android 固定簽名**

- **Android 只需再刪除一次舊 App**。由這一版起，Android App 固定用同一條 key 簽名，之後的更新可以直接覆蓋安裝，不用再刪除。由 3.6.1 或之前的版本更新，要先刪除手機上的舊 App 再安裝，然後重新匯入訂閱。請先更新伺服器：之後 App 的更新提示會打開一個網頁，照着做就可以裝好並把訂閱加回去。
- **DDNS 支援阿里雲**：用 AccessKey 更新網域，伺服器（面板、命令列、OpenWrt）和路由器（App、LuCI）都可以用。App 的路由器 DDNS 頁同時加入 Dynu 和 DNSPod。
- **一鍵申請 Let's Encrypt 證書**：在面板「設定 → TLS / SSL 證書」或 App「管理 → 伺服器 → TLS 證書」。DNS 驗證支援 Cloudflare、DNSPod、阿里雲和 DuckDNS，不用開端口；也可以用 80 端口驗證。證書即時生效，到期前自動續期，用 IP 匯入的 App 和路由器不受影響。

**改進（v3.6.1）：低調偵測**

以前 App 和路由器不停測試所有線路，等於每隔幾十秒就用每種協議連一次主機。在會偵測翻牆的地區，這樣容易令主機被發現。現在改為：

- **線路用得就不測試**。核心直接看平時上網有沒有回應；沒有回應才測試使用中的線路，真的不通才逐條試其他線路，由最難被識別的一種開始。iPhone App 在背景時也一樣。
- **App 和路由器每 4–9 分鐘（時間隨機）只看一次使用中的線路**，用來顯示延遲。其他線路在你打開線路頁、按「重新偵測線路」或斷線時才測試。
- **WireGuard 和 OpenVPN 選用了才會啟動**，平時不會向主機發出任何東西，線路頁顯示「—」。智能選擇不會自動改用它們。
- **被封後更快恢復**：在測試環境，封掉使用中的端口後約 7 秒恢復，整個協議被封約 13 秒。正在打開的連線會自動改經新線路。
- 智能選擇改為由最難被識別的線路開始用。「最低延遲」只在連接時和轉換網絡時測試所有線路。
- **第三方客戶端**（用訂閱鏈接）的自動測速由 30 秒改為 3 分鐘一次。它們仍然會測試所有協議，而且會啟動 WireGuard 和 OpenVPN；在敏感地區，建議用 VPN-HUB App，或在面板關掉用不到的協議。

伺服器、App 和路由器都要更新。App 和路由器改用自己編譯的 sing-box 核心（官方原始碼加上本專案的 `keep` 模組，原始碼在 `clients/mobile-core/keep`）。這個版本減少了主機被發現的機會，但不能保證不會被封。

**新功能（v3.6.1）**

- **受限制網絡提示**：在中國內地等會封鎖 VPN 的地區，主頁會用紅字提示「你處於受限制網絡，連線可能受影響」。線路列表先列 VLESS-Reality、Hysteria2 和 Shadowsocks，其他線路標紅並註明可能不適用，仍然可以點選。如果只是網絡封鎖 UDP，標紅的是用 UDP 的線路。
- **iPhone VPN 自動連返**：VPN 意外停止後，iOS 會自動重新啟動它，手機重新開機後也一樣；要關閉請在 App 按「斷開」。「最近動態」會寫明停止的時間、記憶體用量和已知原因（只記錄在手機內）。「Internal error」等系統英文訊息改為中文說明。
- **App 更新提醒**：有新版本時主頁會提示，可以按「稍後」。管理員可在面板「設定 → 客戶端」填 App 最低版本，更舊的 App 要更新才能連接。3.6.1 或以後的 App 每日有 30 分鐘可以連線下載更新；3.6.0 或之前的 App 會直接連不到。iPhone 的最低版本另外填，留空就不限。
- **Android 開不到 GitHub 也可以更新**：在 App 按「更新」，會經你自己的主機下載，完成後由系統詢問是否安裝；中途斷線會接着下載。第一次安裝的人在用戶分享連結的頁面按「下載 App」也一樣。主機只轉送檔案，不會存到硬碟，OpenWrt 主機也可以用；每次約用 80 MB 流量。

**新功能（v3.6.0）**

- **App 可以設定整部路由器**：「管理」→ 路由器，分「總覽」、「一般」、「進階」三頁。
  - **Wi-Fi**：名稱、密碼、加密方式、隱藏名稱；每個頻段各自的開關、頻道和頻道闊度，名稱可以共用或分開。改完要用新設定連回來確認，5 分鐘內沒有確認就自動還原。
  - **寬頻**：自動取得 IP、撥號（PPPoE）或固定 IP，另有 DNS、VLAN、MTU、MAC 地址和 IPv6。
  - **端口開放**：把外部端口轉到家中裝置，或開放路由器本身的端口。
  - **裝置**：用量、暫停上網、每日時間表、新裝置的預設上網方式。
  - **訪客 Wi-Fi**、Wi-Fi 二維碼、常用服務一鍵分流（YouTube、Netflix、ChatGPT、香港銀行等）。
  - 導入訂閱連結、DDNS、備份和還原、通知、重新啟動、網絡診斷（附修復按鈕）。
- **首次設定**：安裝完成後，SSH 會問要不要重設網絡設定（問兩次；答 No 就完成安裝，不改任何設定）。進入後路由器開一個 `VPN-HUB-Setup-XXXX` Wi-Fi，手機連上會彈出設定網頁：有 App 就轉到 App，沒有就在網頁設定寬頻、Wi-Fi、路由器密碼和 VPN。
- **在 App 重設路由器**：要輸入路由器密碼；清除所有設定並返回首次設定，已安裝的套件會保留。
- **按地圖左上角的狀態按鈕，它會原地放大成卡片**（iPhone、iPad、Mac、Android、Windows、Linux 一樣），用一條線畫出你的流量怎樣走，好像 Tor 瀏覽器的線路圖：
  - 這部裝置 → 本機網絡 → 主機 → 多跳出口 → 互聯網。每一站都有 IP、國旗和地區。
  - 綠色實線是 VPN 加密的一段，旁邊寫明所用協議；紫色是多跳；虛線是直接連線。光點沿着線流動（系統開了「減少動態效果」時不會動）。
  - 未連接時，線會直接由本機網絡去互聯網，主機另外列在下面。
  - 主機和出口是同一個 IP 時，會合成一站。
  - 下面顯示即時下載和上載速度。
  - 再按一次，或按地圖其他地方，就會縮回按鈕。
- **Android 主頁和 iPhone 一樣**：連接卡伸到畫面底，包住導覽列。向下拉只留狀態和按鈕，看到更多地圖；向上拉顯示主機、國家、網絡和所有線路。開始連接時會自動收細。
  - 地圖上方只有左右兩粒一樣高的按鈕：狀態和線路。「重新偵測線路」移到「網絡」一欄。
- **地圖顯示你的實際位置**：App 開啟時 VPN 已經連接，也會查詢這部裝置的位置（不經 VPN），所以由你到主機的線不會因此消失或畫錯。
- iPhone Duo：英文介面下，地圖上的按鈕放不下時會縮短，不再折行。
- 查詢 IP 用 Cloudflare 公開的 `cdn-cgi/trace`，只在卡片打開時查詢，不會儲存。
- **四種語言**：繁體中文、简体中文、廣東話、English。App 預設跟隨手機，可在「設定」更改；設定網頁右上角可以選；路由器的通知用 App 的語言。

伺服器、App 和路由器都要更新到這個版本，才有齊以上功能。彈出網頁能不能直接轉到 App 視乎手機系統；轉不到的話，網頁有步驟教你自己打開 App。

**新功能（v3.5.0）**

- **自己的 TLS / SSL 證書**：在面板「設定 → TLS / SSL 證書」貼上或上載證書和私鑰（PEM；證書也可以是 DER），即時生效，不用重新啟動。
  - 會先檢查私鑰和證書是否一對、有沒有過期、欠不欠中間證書、包不包括你的網域、DNS 有沒有指向這部伺服器。
  - 證書只用於它包括的網域。用 IP 匯入的 App 和路由器仍然收到原來的自簽證書，不受影響。
  - 證書過期前 21 日，面板總覽會提醒；過期後面板暫時用自簽證書。
  - 有了有效證書就可以開啟通行密鑰。
- 如果 OpenWrt 路由器是用**網域**匯入、當時伺服器用自簽證書，請先更新路由器，再換證書。

**修正（v3.4.3）**

- **取消多跳後上不到網**：管理員准許用戶用多跳，但用戶沒有選出口（或取消了），App 仍把全部流量交給多跳，主機沒有出口可送，全部拒絕。App 顯示「已受保護」，但任何網站都打不開；揀返一個國家就正常。現在沒有選出口時，流量直接由主機上網。
- **只更新伺服器已經修正**，舊版 App、路由器和第三方客戶端都適用；App 也建議更新。
- 多跳出口連不上時，「最近動態」會寫明。
- 定時更新設定時，若只是線路次序不同，不再重新連接。

**修正（v3.4.2）**

- **單連主機上不到網、開多跳就可以**，修正兩個成因：
  - 主機連不到 `1.1.1.1` 時，手機查不到任何域名。現在同時問 `1.1.1.1` 和 `8.8.8.8`，用先回答的一個，都不行就用主機自己的 DNS。自己改過「遠端 DNS」的話，不會同時問 `8.8.8.8`。
  - 所選線路被封後，App 會一直守住它。現在會自動改用另一條可用的線路，App 在背景時也一樣，通常約一分鐘內恢復；「最近動態」會寫明，原來的線路恢復後會轉回去。OpenWrt 路由器手動選線也會這樣做。
  - 如果主機的寬頻本身連不到某個網站，仍然要用多跳出口。
- 選了 WireGuard 或 OpenVPN 線路時，第一次連接可能啟動失敗。
- 電腦版代理模式開多跳時，域名改由出口國家查詢，不再由主機查詢。
- 連接主機時，管理該主機的連線改為直接連去，不經 VPN。
- 管理面板顯示的使用中協議，不再把測速當成使用。
- iPhone：卡片拉到最頂時，連接按鈕不再跌到畫面外。
- 伺服器和 App 都要更新：伺服器在面板按「更新」，路由器重新執行安裝指令。

**改進（v3.4.0、v3.4.1）**

- 管理員可以在 App 逐位用戶開關多跳；路由器可以選多跳出口和一鍵更新（App 和 OpenWrt 網頁都可以）。
- 使用途中換線路、換出口、暫停或斷開，會先完全停止再重新連接，不會與舊連線相撞；所選協議會記住，未連接時也可以先選。

**改進（v3.3.1）**

- **主頁張卡**：原本的「線路」改為「國家」：顯示多跳出口國家的國旗、名稱和負載，按一下就可以換國家；管理員未開多跳時不顯示。線路改在右上角的「線路」按鈕選擇，按鈕同時顯示目前線路和網絡狀況（iPhone、iPad、Mac、Android、Windows、Linux 一樣）。
- **國旗改用圖片**：不再用 emoji，改用為細尺寸簡化的國旗圖（[Flagpack](https://github.com/Yummygum/flagpack-core)，MIT 授權），共 254 個國家和地區，用 Apple 的連續圓角。
- **出口國家清單**：上百個國家也容易找：可以搜尋國家或城市；先列推薦（日本、台灣、新加坡、香港、美國、南韓、英國），再按洲分組；按國家自動用負載最低的伺服器，按箭咀可以展開城市逐個揀。

**新功能（v3.3.0）**

- **管理員通行密鑰（二步驗證，可選）**：在面板「設定 → 通行密鑰（二步驗證）」或 App「管理 → 伺服器 → 通行密鑰」加入通行密鑰（Face ID、Touch ID、指紋、Windows Hello 或實體鎖匙），再開啟「登入時需要通行密鑰」。之後登入要先輸入密碼，再用通行密鑰確認。手機 App 確認一次就記住登入（90 日，經常使用會自動續期），不用每次再登入。開啟時，其他已登入的瀏覽器和 App 會被登出。通行密鑰只支援有網域和有效憑證的伺服器：先在「DDNS 動態域名」設好網域，再把面板 TLS 設為 Let's Encrypt（`acme`）或自己的憑證。用自簽憑證或 IP 地址的伺服器不能開啟。萬一遺失所有通行密鑰，在伺服器執行 `vpnhub passkey off` 關閉。
- **一鍵把伺服器加到手機 App**：面板「總覽」按「加到手機 App」，用手機掃二維碼，或在手機上直接按「在 App 打開」，App 會自動把這部伺服器加入「管理」；如已開啟通行密鑰，App 會請你確認一次。連結 10 分鐘內有效，只可以用一次。
- **分享連結一按就開 App**：每位用戶有一條 `https://<伺服器>/s/open#…` 分享連結，用 WhatsApp、Telegram、WeChat 或電郵傳給用戶，用戶一按就打開 App 並加入主機。未安裝 App 的話，Android 會轉到 GitHub 下載頁，iPhone 會轉到 App Store（上架之前先轉到 GitHub，網址可以在「設定 → 面板與防火牆 → iPhone / Android App 下載網址」更改）。在 WeChat 內打開會提示改用瀏覽器。面板和 App 的用戶頁都有「分享」「複製分享連結」「在 App 打開」。
- **NFC 傳送訂閱**：管理員在 Android App 的用戶頁按「NFC 傳送」，手機就變成一張 NFC 卡；用戶在 App「訂閱」頁按「NFC 獲取」，兩部手機背對背貼近，就會加入主機。用戶用 Android 或 iPhone 都可以讀取。iPhone 不能當作 NFC 卡（Apple 只開放付款、門匙等指定用途），所以 iPhone 管理員可以「寫入 NFC 貼紙」：把分享連結寫入一張普通的 NTAG 貼紙或卡，用戶的手機一貼就打開 App（未安裝的話會打開下載頁）。Android 也可以寫貼紙。
- **多跳 Multi Hop（高級）**：用戶先連到你的伺服器，再由伺服器經 NordVPN、Surfshark 或其他 WireGuard 伺服器去其他國家，用戶不用自己上網找設定檔。管理員在面板「設定 → 多跳 Multi Hop」：NordVPN 按「取得權杖」登入 Nord Account 產生一個存取權杖（access token），貼上一次就可以，伺服器會自己取得 WireGuard（NordLynx）金鑰和所有城市；Surfshark 按「取得金鑰」在 Surfshark 網站產生一對 WireGuard 金鑰，貼上私鑰（或整個 .conf 檔），所有 Surfshark 地點都會列出來；其他服務（Proton、Mullvad 等）可以上載 WireGuard 設定檔。然後在「用戶」頁逐位用戶開啟「多跳」，可以替用戶揀出口，或者讓用戶在 App 自己揀。用戶在 App「設定 → 高級 → 多跳」揀出口國家（可以搜尋），再揀這部裝置哪些流量經出口：全部、只限某些網域、某些網域以外，或者不使用。OpenWrt 路由器的每部裝置可以設為「多跳」，網域規則多了「經多跳出口」。連接後地圖會畫兩條線：先由你的位置到主機，再由主機到出口國家，線上有細小的光點慢慢流過去（系統開了「減少動態效果」時不會動）。多跳經 VLESS、VMess、Shadowsocks 和 Hysteria2 線路；只用 WireGuard 或 OpenVPN 線路時不會多跳。同一位用戶的所有裝置共用一個出口；出口未準備好時連線會被拒絕，不會改經主機直接上網。伺服器每天自動更新出口清單和出口伺服器。
- 伺服器和 App 都要更新：伺服器在面板按「更新」。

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
