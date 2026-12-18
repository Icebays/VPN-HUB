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

## v3.0.1 有甚麼新東西

**DDNS 動態域名**：伺服器（Linux、Docker、OpenWrt）和 OpenWrt 路由器客戶端都可以自動更新域名，寬頻換 IP 也不用改設定。

- 支援 Cloudflare、DuckDNS、dynv6、No-IP、Dynu、DNSPod（騰訊雲）、其他 DynDNS2 服務和自訂網址，可同時更新 IPv6。
- 伺服器：面板「設定 → DDNS 動態域名」、LuCI「服務 → VPN-HUB → DDNS」或指令 `vpnhub ddns set --provider cloudflare --domain vpn.example.com --token <API Token>`。開啟「用這個域名作為公開地址」後，所有用戶的訂閱自動改用域名。
- 路由器客戶端：LuCI「服務 → VPN-HUB 客戶端 → 設定」，或 `vpnhub-client ddns update`。地址取自路由器的 WAN 介面，不會誤報 VPN 伺服器的 IP；每 5 分鐘和 WAN 重新連線時檢查。

**下載頁面重新整理**：一部裝置一個檔案，名稱直接寫明是客戶端還是伺服器、用在哪種裝置。

| 以前 | 現在 |
|---|---|
| Android 有 arm64 和 x86_64 兩個 APK | 一個通用的 `VPN-HUB-Client-Android.apk` |
| `VPN-HUB-Android.apk`、`VPN-HUB-macOS.dmg` 等 | `VPN-HUB-Client-<裝置>`，一看就知是客戶端 |
| 路由器離線包按 CPU 和套件格式（ipk / apk）分成 10 個，客戶端和伺服器混在一起 | 每款 CPU 一個 `VPN-HUB-Client-OpenWrt-<CPU>` 和一個 `VPN-HUB-Server-OpenWrt-<CPU>`，opkg 和 apk 通用 |
| 伺服器程式 `vpnhub-linux-<CPU>.tar.gz` | `VPN-HUB-Server-Linux-<CPU>.tar.gz`（由安裝指令和面板更新自動下載） |
| 精簡版 sing-box 獨立放一個檔案 | 已放進路由器安裝包 |

這個頁面只放五個 App；安裝指令和面板更新用的檔案放在 [files-@TAG@](https://github.com/icebays/vpn-hub/releases/tag/files-@TAG@)，一般不用理會。

**其他修正**

- OpenWrt 伺服器重新安裝時，防火牆端口按已儲存的設定開放（以前找不到首次安裝記錄時會漏開）。
- OpenWrt 客戶端用安裝指令安裝時，vhOS 主題的「連線裝置」列表也會一併安裝。
- 路由器沒網絡時，安裝腳本不會因為更新軟件源失敗而中止。

**升級注意**

- **Android**：之前的版本每次用不同的簽名，安裝時如果提示「與現有套件衝突」或「未安裝應用程式」，請先解除安裝舊版再安裝（之後重新掃描二維碼匯入）。
- **v2.0.2 或更早的伺服器**：舊版的面板更新認不出新檔名，請重新執行一次上面的安裝指令（設定和用戶會保留），之後面板更新恢復正常。Docker 版執行 `docker compose pull && docker compose up -d`（或 `docker pull ghcr.io/icebays/vpn-hub:latest` 再重新建立容器）。
- **OpenWrt 路由器**：重新執行一次安裝指令即可升級，設定保留。
