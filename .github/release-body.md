[English](#english) · [繁體中文](#繁體中文) · [简体中文](#简体中文)

### English

- The router's web pages no longer show a 403 error after you update from them. If your router already shows it, run `chmod -R a+rX /www/luci-static` over SSH, then update as usual.
- Surfshark and other VPNs that do connect are no longer taken for broken and removed after about a minute.
- A VPN that fails its test stays in the list with the reason. Tap to try again, or pick another place without pasting the key again.
- While a VPN is being tested it now says so. It only says Connected once the test has passed.
- If the router runs out of space, it tells you and keeps the VPNs you already have.

### 繁體中文

- 在路由器網頁按「更新」之後，網頁不再出現 403。如果你的路由器已經出現這個錯誤，用 SSH 執行 `chmod -R a+rX /www/luci-static`，之後照常更新。
- Surfshark 等 VPN 明明連得到，卻被當成連不到，約一分鐘後被取消，現已修正。
- 測試不成功的 VPN 會留在列表並寫明原因，按一下就可以再試，也可以直接換地區，不用重新貼上金鑰。
- 測試期間會寫明「測試中」，成功後才顯示「已連接」。
- 路由器空間不足時會提示，並保留已有的 VPN。

### 简体中文

- 在路由器网页按“更新”之后，网页不再出现 403。如果你的路由器已经出现这个错误，用 SSH 运行 `chmod -R a+rX /www/luci-static`，之后照常更新。
- Surfshark 等 VPN 明明连得上，却被当成连不上，约一分钟后被取消，现已修复。
- 测试不成功的 VPN 会留在列表并写明原因，点一下就可以再试，也可以直接换地区，不用重新粘贴密钥。
- 测试期间会写明“测试中”，成功后才显示“已连接”。
- 路由器空间不足时会提示，并保留已有的 VPN。

## Download · 下載 · 下载

| Device · 裝置 · 设备 | App |
|---|---|
| Android | [VPN-HUB-Client-Android.apk](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Android.apk) |
| Mac | [VPN-HUB-Client-macOS.dmg](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-macOS.dmg) |
| Windows | [VPN-HUB-Client-Windows.zip](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Windows.zip) |
| Linux | [VPN-HUB-Client-Linux.tar.gz](https://github.com/icebays/vpn-hub/releases/download/@TAG@/VPN-HUB-Client-Linux.tar.gz) |

How to install · 安裝方法 · 安装方法: [English](https://github.com/icebays/vpn-hub/blob/main/README.md#start) · [繁體中文](https://github.com/icebays/vpn-hub/blob/main/README.zh-Hant.md#start) · [简体中文](https://github.com/icebays/vpn-hub/blob/main/README.zh-Hans.md#start)

<details>
<summary>OpenWrt router that cannot reach GitHub · 路由器連不上 GitHub · 路由器连不上 GitHub</summary>

Find your processor with this command, then download the matching file. · 用這句指令查 CPU，再下載對應的檔案。 · 用这句命令查 CPU，再下载对应的文件。

```sh
. /etc/openwrt_release; echo $DISTRIB_ARCH
```

| `DISTRIB_ARCH` | File · 檔案 · 文件 |
|---|---|
| `x86_64` | [VPN-HUB-OpenWrt-amd64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-amd64.tar.gz) |
| `aarch64_…` | [VPN-HUB-OpenWrt-arm64](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-arm64.tar.gz) |
| `arm_cortex-a…` | [VPN-HUB-OpenWrt-armv7](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-armv7.tar.gz) |
| `mipsel_…` | [VPN-HUB-OpenWrt-mipsle-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-mipsle-softfloat.tar.gz) |
| `mips_…` | [VPN-HUB-OpenWrt-mips-softfloat](https://github.com/icebays/vpn-hub/releases/download/files-@TAG@/VPN-HUB-OpenWrt-mips-softfloat.tar.gz) |

Copy it to `/tmp` on the router. · 上載到路由器的 `/tmp`。 · 上传到路由器的 `/tmp`。

```sh
cd /tmp && tar -xzf VPN-HUB-OpenWrt-arm64.tar.gz
sh VPN-HUB-OpenWrt-arm64/install.sh 'vpnhub://import?...'
```

</details>
