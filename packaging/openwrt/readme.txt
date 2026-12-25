VPN-HUB 路由器安裝包：@NAME@
客戶端（全屋翻牆）和伺服器都在這個檔案，同一時間只會使用其中一個。

路由器連得上 GitHub 時，直接在路由器執行 README 的一行安裝指令更簡單（會自動下載這個安裝包）。
連不上時用這個檔案：

1. 在電腦把檔案上載到路由器：
     scp -O @NAME@.tar.gz root@192.168.1.1:/tmp/
2. SSH 登入路由器，解壓：
     cd /tmp && tar -xzf @NAME@.tar.gz
3. 選一種安裝：
   做客戶端（vpnhub:// 鏈接由伺服器管理員提供，也可以之後在網頁貼上）：
     sh @NAME@/install.sh 'vpnhub://import?...'
   做伺服器（路由器需要有公網 IP；完成後畫面會顯示管理面板網址和密碼）：
     sh @NAME@/install.sh --server --host <公網 IP 或 DDNS 網域> --user alice
4. 客戶端最後會問「要重設網絡設定嗎？」
   答 No：完成安裝，不改任何設定。
   答 Yes（再確認一次）：路由器重新啟動，進入首次設定。用手機連接畫面上的 Wi-Fi，
   會彈出設定網頁；沒有彈出就用瀏覽器打開畫面上的地址。之後想再做：vpnhub-client setup
5. 完成後可刪除：rm -r /tmp/@NAME@ /tmp/@NAME@.tar.gz

之後想由客戶端改做伺服器（或相反）：在路由器網頁或 App 的設定更改，或執行 vpnhub-client mode server。
空間太小的路由器只會安裝客戶端。kmod-tun 等依賴需要連到 OpenWrt 軟件源。
OpenWrt 24.10 或更舊（opkg）和 25.12 或更新（apk）都適用。
