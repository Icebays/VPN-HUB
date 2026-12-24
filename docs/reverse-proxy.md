# 用 CDN 或反向代理放面板

管理面板和訂閱網址可以放在 Cloudflare 或 nginx、Caddy 後面。代理協議（VLESS-Reality、Hysteria2 等）的端口不經 CDN，仍然直連伺服器。

## vpnhub 會自動處理的事

- **登入**：登入後除了 cookie，面板也會用 token 驗證，所以代理改寫路徑或丟掉 cookie 時仍能登入。
- **訪客 IP**：來自本機、內網地址和 Cloudflare 的請求，會讀 `CF-Connecting-IP`、`X-Real-IP` 或 `X-Forwarded-For` 取得真正的訪客 IP。登入失敗的限制按訪客計算，不會因一個人輸錯密碼而鎖住所有人。
- **http 與 https 共用端口**：面板端口同時接受 HTTPS 和來自受信任代理的 HTTP。Cloudflare 的 Flexible 和 Full 模式都能用。不受信任的 HTTP 請求會被轉到 https。

其他代理的地址可以在「設定 → 面板與防火牆 → 信任的反向代理」加入，例如 `203.0.113.5, 198.51.100.0/24`。

## Cloudflare

1. 新增 DNS 記錄 `vpn.example.com`，指向伺服器 IP，並開啟代理（橙色雲）。
2. 面板端口要用 Cloudflare 支援的端口：HTTPS 可用 443、2053、2083、2087、2096、**8443**（預設值）。
3. SSL/TLS 模式選 **Full**。自簽證書也可以；不要選 Full (strict)，除非面板使用 `acme` 或自己的證書（在「設定 → TLS / SSL 證書」用 DNS 驗證免費申請，或貼上、上載，Cloudflare Origin 證書也可以）。
4. 在面板設定「對外訂閱網址」填 `https://vpn.example.com:8443`，訂閱鏈接和二維碼就會用這個網址。
5. 如有開啟 Rocket Loader，面板的腳本已標示略過，無需理會。

想隱藏端口，可以用 Origin Rules 把 `https://vpn.example.com` 轉到源站的 8443。

## nginx

```nginx
server {
    listen 443 ssl http2;
    server_name vpn.example.com;
    # ssl_certificate ...

    location / {
        proxy_pass https://127.0.0.1:8443;   # 面板為 tls=off 時改用 http://
        proxy_ssl_verify off;                # 本機自簽證書
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

想只讓代理連到面板，可以把面板的 TLS 設為 `off`、監聽地址設為 `127.0.0.1:8443`。這兩項改動要重新啟動 vpnhub 才生效。

## Caddy

```caddy
vpn.example.com {
    reverse_proxy https://127.0.0.1:8443 {
        transport http {
            tls_insecure_skip_verify
        }
    }
}
```

## 仍然無法登入時

- 頁面出現「伺服器錯誤 5xx」：代理連不到源站，檢查端口和 SSL 模式。
- 一直回到登入頁：確認代理有轉發 `Authorization` 標頭（大多數代理預設會轉發）。
- 「too many attempts」：等幾分鐘。如果代理不在上面的信任範圍內，請把它的地址加入「信任的反向代理」。
