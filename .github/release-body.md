## 下載

| 你的裝置 | 下載 | |
|---|---|---|
| Android 手機 | **[VPN-HUB-Android.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Android.apk)** | 打開檔案安裝 |
| iPhone / iPad | **[VPN-HUB-iOS-unsigned.ipa](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-iOS-unsigned.ipa)** | 未簽名：要用自己的 Apple 開發者帳號簽名，見 README「iOS 簽名」 |
| Mac | **[VPN-HUB-macOS.dmg](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-macOS.dmg)** | 拖入「應用程式」，首次打開前執行 `xattr -cr /Applications/VPN-HUB.app` |
| Windows 10 / 11 | **[VPN-HUB-Windows.zip](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Windows.zip)** | 解壓後執行 `vpnhub.exe` |
| Linux 桌面 | **[VPN-HUB-Linux-Desktop.tar.gz](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Linux-Desktop.tar.gz)** | 解壓後執行 `bundle/vpnhub` |
| 伺服器、路由器 | 不用下載檔案 | 用下面的一行指令 |

## 使用

**1. 開伺服器**（境外 VPS）。Linux：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh) --user alice
```

或 Docker：

```bash
docker run -d --name vpnhub --network host --cap-add NET_ADMIN --restart unless-stopped -v /opt/vpnhub:/etc/vpnhub ghcr.io/icebays/vpn-hub:latest && docker logs -f vpnhub
```

完成後會顯示管理面板網址和密碼。在面板「用戶」頁新增用戶，得到二維碼和 `vpnhub://` 鏈接。

**2. 用 App 掃描二維碼**（或貼上鏈接），按連接。第三方客戶端（Shadowrocket、Clash 等）用面板上的訂閱鏈接。

**OpenWrt 路由器全屋翻牆**：SSH 登入路由器執行

```sh
sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- 'vpnhub://import?...'
```

<details>
<summary>路由器連不上 GitHub？用離線安裝包</summary>

在路由器執行 `. /etc/openwrt_release; echo $DISTRIB_ARCH` 查 CPU，在電腦下載對應的安裝包：

| `DISTRIB_ARCH` 開頭 | OpenWrt 24.10 或更舊 | OpenWrt 25.12 或更新 |
|---|---|---|
| `x86_64` | [amd64-ipk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-amd64-ipk.tar.gz) | [amd64-apk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-amd64-apk.tar.gz) |
| `aarch64_` | [arm64-ipk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-arm64-ipk.tar.gz) | [arm64-apk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-arm64-apk.tar.gz) |
| `arm_cortex-a7`、`arm_cortex-a9`、`arm_cortex-a15` 等 | [armv7-ipk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-armv7-ipk.tar.gz) | [armv7-apk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-armv7-apk.tar.gz) |
| `mipsel_` | [mipsle-ipk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-mipsle-softfloat-ipk.tar.gz) | [mipsle-apk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-mipsle-softfloat-apk.tar.gz) |
| `mips_` | [mips-ipk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-mips-softfloat-ipk.tar.gz) | [mips-apk](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-openwrt-mips-softfloat-apk.tar.gz) |

上載到路由器 `/tmp`，解壓後執行 `sh install.sh client 'vpnhub://import?...'`（路由器當伺服器：`sh install.sh server --host <公網 IP>`）。安裝包內附 `使用方法.txt`。

</details>

## 這個版本

- Release 頁面只放五個 App，一部裝置一個檔案；伺服器和路由器用一行指令安裝。安裝腳本和面板自動更新用的檔案移到 [files-@TAG@](https://github.com/icebays/vpn-hub/releases/tag/files-@TAG@)，不用理會。
- Docker 版可在面板「設定 → 軟件更新」直接更新，不用重新拉映像。
- **v2.0.2 或更早的伺服器**：面板更新找不到新版的檔案，請重新執行一次上面的安裝指令（設定和用戶會保留），之後面板更新恢復正常；Docker 版執行 `docker compose pull && docker compose up -d`。
