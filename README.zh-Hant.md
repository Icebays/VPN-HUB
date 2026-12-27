<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/brand/wordmark-dark.svg">
    <img src="design/brand/wordmark-light.svg" width="440" alt="VPN-HUB">
  </picture>
</p>

<h3 align="center">你的伺服器，你的 VPN。</h3>

<p align="center">
  一行指令，把 Linux 伺服器或家中的路由器變成有六種協議的 VPN。<br>手機、電腦和全屋裝置，按一下就連上。
</p>

<p align="center">
  <a href="README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-en-dark.svg"><img src="docs/readme/btn/lang-en-light.svg" height="36" alt="English"></picture></a>
  <a href="README.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hant-on-dark.svg"><img src="docs/readme/btn/lang-zh-Hant-on-light.svg" height="36" alt="繁體中文"></picture></a>
  <a href="README.zh-Hans.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/lang-zh-Hans-dark.svg"><img src="docs/readme/btn/lang-zh-Hans-light.svg" height="36" alt="简体中文"></picture></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest"><img src="https://img.shields.io/github/v/release/icebays/vpn-hub?style=flat-square&color=0f2466&label=版本" alt="最新版本"></a>
  <a href="https://github.com/icebays/vpn-hub/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/icebays/vpn-hub/ci.yml?branch=main&style=flat-square&label=測試" alt="測試"></a>
</p>

<p align="center">
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/android-dark.svg"><img src="docs/readme/btn/android-light.svg" height="44" alt="下載 Android 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/macos-dark.svg"><img src="docs/readme/btn/macos-light.svg" height="44" alt="下載 macOS 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/windows-dark.svg"><img src="docs/readme/btn/windows-light.svg" height="44" alt="下載 Windows 版"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/linux-dark.svg"><img src="docs/readme/btn/linux-light.svg" height="44" alt="下載 Linux 版"></picture></a>
  <a href="#router"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/openwrt-dark.svg"><img src="docs/readme/btn/openwrt-light.svg" height="44" alt="安裝到 OpenWrt 路由器"></picture></a>
</p>

<p align="center">
  <a href="#start"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/start-zh-Hant-dark.svg"><img src="docs/readme/btn/start-zh-Hant-light.svg" height="44" alt="開始使用"></picture></a>
  <a href="docs/guide.zh-Hant.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/guide-zh-Hant-dark.svg"><img src="docs/readme/btn/guide-zh-Hant-light.svg" height="44" alt="使用說明"></picture></a>
  <a href="https://github.com/icebays/vpn-hub/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/releases-zh-Hant-dark.svg"><img src="docs/readme/btn/releases-zh-Hant-light.svg" height="44" alt="所有版本"></picture></a>
  <a href="CHANGELOG.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/btn/changelog-zh-Hant-dark.svg"><img src="docs/readme/btn/changelog-zh-Hant-light.svg" height="44" alt="更新紀錄"></picture></a>
</p>

<!-- VIDEO 1 (ad-tc.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/zh-Hant/film.jpg" width="100%" alt="Windows、Android、Mac、iPhone 和 iPad 上的 VPN-HUB"></p>
<!-- END VIDEO 1 -->

## 有甚麼功能

<table>
<tr>
<td width="50%" valign="top"><img src="docs/readme/zh-Hant/route.jpg" alt="流量經過的路線"><br><b>每一跳都看得見</b><br>App 畫出流量怎樣走，每一站都有 IP 和國家。</td>
<td width="50%" valign="top"><img src="docs/readme/zh-Hant/country.jpg" alt="出口國家清單"><br><b>想在哪裏，就在哪裏</b><br>把 NordVPN、Surfshark 或任何 WireGuard 設定檔加到伺服器，就可以在 App 揀出口國家。</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="docs/readme/zh-Hant/home.jpg" alt="全屋裝置經一部路由器"><br><b>全屋都連上</b><br>一部 OpenWrt 路由器連起全屋裝置，逐部揀全局、分流或直連。</td>
<td width="50%" valign="top"><img src="docs/readme/zh-Hant/all.jpg" alt="VPN-HUB 的全部功能"><br><b>用手機管理</b><br>用戶、端口、證書、更新和路由器設定，全部在 App 內。</td>
</tr>
</table>

**為會封鎖 VPN 的網絡而設**

- **端口會自己換。** 每種協議每 6 小時換一批公開端口，舊端口保留 48 小時。
- **線路會自己轉。** 線路被封，App 就轉用另一條並通知伺服器，伺服器隨即換端口。
- **少做測試。** 線路用得就不測試其他線路，每 4–9 分鐘只看一次，伺服器較難被發現。

<a id="start"></a>

## 開始使用

### 1. 開伺服器

三種方法揀一種。完成後畫面會顯示管理面板的網址、用戶名和密碼。

**Linux 伺服器**

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

**有公網 IP 的 OpenWrt 路由器**

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)"
```

**Docker**

```bash
docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest && docker logs -f vpnhub
```

> [!IMPORTANT]
> 雲端伺服器要在服務商的防火牆放行 **TCP 8443** 和 **TCP + UDP 20000–60000**。

### 2. 安裝 App

| 裝置 | 下載 | 備註 |
|---|---|---|
| Android | [VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Android.apk) | Android 7 或以上，64 位元 |
| Mac | [VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-macOS.dmg) | macOS 13 或以上，首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows | [VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Windows.zip) | Windows 10 或以上，解壓後打開 `vpnhub.exe` |
| Linux | [VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/latest/download/VPN-HUB-Client-Linux.tar.gz) | 解壓後執行 `VPN-HUB/vpnhub` |
| iPhone, iPad | 暫時不提供下載 | 用 Apple Developer 帳戶[自行編譯](docs/guide.zh-Hant.md#iphone) |

### 3. 新增用戶，連接

1. 在 App 打開「管理」，按「新增伺服器」，用第 1 步的網址、用戶名和密碼登入。
2. 新增用戶，每位用戶都有自己的二維碼和連結。
3. 用對方的手機掃描二維碼，按「連接」。

<!-- VIDEO 2 (setup-tc.mp4): put the video link on its own line here, and delete the picture line below. -->
<p align="center"><img src="docs/readme/zh-Hant/tutorial.jpg" width="100%" alt="六步設定 VPN-HUB"></p>
<!-- END VIDEO 2 -->

<a id="router"></a>

## 全屋上網

在 OpenWrt 路由器執行，把連結換成用戶頁上的那一條。

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

- **連不上 GitHub？** 管理面板的用戶頁有一句安裝指令，經你自己的伺服器下載。
- **沒有 VPN-HUB 伺服器？** 路由器也可以直接用 Surfshark、NordVPN、WireGuard / OpenVPN 設定檔或其他節點連結。
- **在 App 設定路由器。** Wi-Fi、寬頻、訪客網絡、端口開放和時間表。用路由器密碼或二維碼配對一次就可以。

## 協議怎麼選

App 會自動選擇，也可以自己揀。

| 協議 | 抗封鎖 | 速度 | 適合 |
|---|:---:|:---:|---|
| **VLESS-Reality** | ★★★★★ | ★★★★ | 首選，看起來像瀏覽普通 HTTPS 網站 |
| **Hysteria2** | ★★★★ | ★★★★★ | 線路差、掉包多的網絡 |
| **Shadowsocks 2022** | ★★★ | ★★★★ | 路由器和細裝置 |
| **VMess-WS** | ★★★ | ★★★ | 舊款 App |
| **WireGuard** | ★ | ★★★★★ | 不封鎖 VPN 的網絡 |
| **OpenVPN** | ★ | ★★ | 只支援 OpenVPN 的裝置 |

其他 App 也可以用：Shadowrocket、Clash、sing-box、v2rayN 等，加入管理面板上的訂閱連結即可。

## 使用前要知道

- 如果伺服器的 **IP** 被封，換端口沒有用，要換 IP。
- WireGuard 和 OpenVPN 容易被識別，在封鎖 VPN 的地區不要依賴它們。
- 沒有 VPN 可以保證永遠不會被封。
- App 有英文、繁體中文、簡體中文和廣東話。管理面板和路由器網頁是繁體中文。
- 請遵守你和伺服器所在地的法律。

## 畫面

<table>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-home.png" alt="路由器首頁"><br>路由器</td>
<td align="center" width="50%"><img src="docs/screenshots/luci/vhos-devices.png" alt="路由器裝置頁"><br>家中裝置</td>
</tr>
<tr>
<td align="center" width="50%"><img src="docs/screenshots/panel/desk-users.png" alt="管理面板的用戶頁"><br>管理面板</td>
<td align="center" width="50%"><img src="docs/screenshots/app/ios-connected.png" width="150" alt="iPhone"> <img src="docs/screenshots/app/android-home.png" width="152" alt="Android"><br>iPhone, Android</td>
</tr>
</table>

[看全部畫面](docs/screenshots.zh-Hant.md)

## 更多

| | |
|---|---|
| [使用說明](docs/guide.zh-Hant.md) | 全部選項和指令、DDNS、證書、多跳、從源碼編譯 |
| [更新紀錄](CHANGELOG.md) | 每個版本的改動 |
| [CDN 和反向代理](docs/reverse-proxy.md) | 把管理面板放在 Cloudflare、nginx 或 Caddy 後面 |
| [私隱](PRIVACY.md) | App 儲存和傳送甚麼資料 |

## 致謝

[sing-box](https://github.com/SagerNet/sing-box) (GPL-3.0) · [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) (MIT) · [Natural Earth](https://www.naturalearthdata.com/) · [sing-geosite](https://github.com/SagerNet/sing-geosite) · [sing-geoip](https://github.com/SagerNet/sing-geoip) · [Flagpack](https://github.com/Yummygum/flagpack-core) (MIT) · [Inter](https://github.com/rsms/inter) (OFL) · [Simple Icons](https://github.com/simple-icons/simple-icons) (CC0)

影片音樂：人聲取自 Wilkins 等人的 [VocalSet](https://zenodo.org/records/1193957)（CC BY 4.0，經過改動），樂器取自 VSCO 2 Community Edition（CC0）。
