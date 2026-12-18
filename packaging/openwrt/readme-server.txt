VPN-HUB 路由器伺服器安裝包：@NAME@

路由器連得上 GitHub 時，直接在路由器執行 README 的一行安裝指令更簡單（會自動下載這個安裝包）。
連不上時用這個檔案：

1. 在電腦把檔案上載到路由器：
     scp -O @NAME@.tar.gz root@192.168.1.1:/tmp/
2. SSH 登入路由器，解壓並安裝：
     cd /tmp && tar -xzf @NAME@.tar.gz
     sh @NAME@/install.sh --host <公網 IP 或 DDNS 網域> --user alice
3. 完成後可刪除：rm -r /tmp/@NAME@ /tmp/@NAME@.tar.gz

完成後畫面會顯示管理面板網址和密碼；LuCI「服務 → VPN-HUB」可管理用戶。
路由器需要有公網 IP。kmod-nft-nat 等依賴需要連到 OpenWrt 軟件源。
OpenWrt 24.10 或更舊（opkg）和 25.12 或更新（apk）都適用。
