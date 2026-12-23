VPN-HUB 路由器客戶端（全屋翻牆）安裝包：@NAME@

路由器連得上 GitHub 時，直接在路由器執行 README 的一行安裝指令更簡單（會自動下載這個安裝包）。
連不上時用這個檔案：

1. 在電腦把檔案上載到路由器：
     scp -O @NAME@.tar.gz root@192.168.1.1:/tmp/
2. SSH 登入路由器，解壓並安裝：
     cd /tmp && tar -xzf @NAME@.tar.gz
     sh @NAME@/install.sh 'vpnhub://import?...'
   （vpnhub:// 鏈接由伺服器管理員提供，也可以之後在 LuCI 貼上。）
3. 最後會問「要重設網絡設定嗎？」
   答 No：完成安裝，不改任何設定。
   答 Yes（再確認一次）：路由器重新啟動，進入首次設定。用手機連接畫面上的 Wi-Fi，
   會彈出設定網頁；沒有彈出就用瀏覽器打開畫面上的地址。之後想再做：vpnhub-client setup
4. 完成後可刪除：rm -r /tmp/@NAME@ /tmp/@NAME@.tar.gz

裝好後在 LuCI「服務 → VPN-HUB 客戶端」管理。kmod-tun 等依賴需要連到 OpenWrt 軟件源。
OpenWrt 24.10 或更舊（opkg）和 25.12 或更新（apk）都適用。
