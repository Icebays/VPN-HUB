VPN-HUB OpenWrt 離線安裝包：@NAME@

適合路由器連不上 GitHub 的情況。能連上的話，用 README 的一行安裝指令更簡單。

1. 把這個 .tar.gz 上載到路由器的 /tmp，例如在電腦執行：
     scp -O @NAME@.tar.gz root@192.168.1.1:/tmp/
2. SSH 登入路由器，解壓：
     cd /tmp && tar -xzf @NAME@.tar.gz
3. 安裝其中一種：
   全屋翻牆（客戶端）：
     sh /tmp/@NAME@/install.sh client 'vpnhub://import?...'
   路由器當伺服器：
     sh /tmp/@NAME@/install.sh server --host <公網 IP 或 DDNS> --user alice
4. 完成後可刪除：rm -r /tmp/@NAME@ /tmp/@NAME@.tar.gz

客戶端裝好後在 LuCI「服務 → VPN-HUB 客戶端」管理；伺服器在「服務 → VPN-HUB」。
安裝依賴（kmod-tun 等）需要連到 OpenWrt 軟件源。
