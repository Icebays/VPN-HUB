這裏的檔案由安裝指令和管理面板「軟件更新」自動下載，**一般不用理會**。

要下載 App（客戶端），請到 [@TAG@](https://github.com/icebays/vpn-hub/releases/tag/@TAG@)。

| 檔案 | 是甚麼 |
|---|---|
| `VPN-HUB-Server-Linux-<CPU>.tar.gz` | Linux 伺服器程式（一行安裝指令、面板自動更新會下載） |
| `VPN-HUB-Server-OpenWrt-<CPU>.tar.gz` | 路由器當伺服器：完整安裝包，可離線安裝，內附 `使用方法.txt` |
| `VPN-HUB-Client-OpenWrt-<CPU>.tar.gz` | 路由器當客戶端（全屋翻牆）：完整安裝包，可離線安裝，內附 `使用方法.txt` |
| `SHA256SUMS` | 所有檔案（包括 App）的 SHA-256 |

路由器 CPU 對照：`x86_64` → amd64，`aarch64_` → arm64，`arm_cortex-a*` → armv7，`mipsel_` → mipsle-softfloat，`mips_` → mips-softfloat（在路由器執行 `. /etc/openwrt_release; echo $DISTRIB_ARCH` 查看）。
