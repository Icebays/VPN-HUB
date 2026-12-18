#!/bin/sh
# VPN-HUB 離線安裝（OpenWrt），用於 VPN-HUB-openwrt-<CPU>-<ipk|apk>.tar.gz：
#   全屋翻牆（客戶端）：sh install.sh client ['vpnhub://import?...' 或訂閱網址]
#   路由器當伺服器：    sh install.sh server --host <公網 IP 或 DDNS> [--user 名稱]
set -e
cd "$(dirname "$0")"

usage() {
  sed -n '2,4p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

ROLE=${1:-}
[ $# -gt 0 ] && shift
case "$ROLE" in
  client) PKGS="sing-box-vpnhub vpnhub-client luci-app-vpnhub-client luci-theme-vhos" ;;
  server) PKGS="sing-box-vpnhub vpnhub luci-app-vpnhub" ;;
  *) usage ;;
esac

if ls ./*.ipk >/dev/null 2>&1; then
  FMT=ipk
  command -v opkg >/dev/null 2>&1 || {
    echo "這是 OpenWrt 24.10 或更舊版本用的 ipk 套件，但這部路由器用 apk（OpenWrt 25.12 或更新）。請改用 -apk.tar.gz。" >&2
    exit 1
  }
else
  FMT=apk
  command -v apk >/dev/null 2>&1 || {
    echo "這是 OpenWrt 25.12 或更新版本用的 apk 套件，但這部路由器用 opkg（OpenWrt 24.10 或更舊）。請改用 -ipk.tar.gz。" >&2
    exit 1
  }
fi

FILES=""
for p in $PKGS; do
  # "vpnhub_2.0.1-1_arm64.ipk" but not "vpnhub-client_2.0.1-1_all.ipk".
  f=""
  for c in ./"$p"[_-][0-9]*."$FMT"; do
    [ -f "$c" ] && f=$c && break
  done
  [ -n "$f" ] || { echo "套件不齊全：缺少 $p" >&2; exit 1; }
  FILES="$FILES $f"
done

# kmod-tun and the other dependencies come from the OpenWrt feeds, which
# routers in mainland China can usually reach even when GitHub is blocked.
echo "==> 更新軟件源（安裝 kmod-tun 等依賴）"
if [ "$FMT" = ipk ]; then
  opkg update >/dev/null 2>&1 || echo "（軟件源更新失敗；若依賴已安裝可忽略）"
  # shellcheck disable=SC2086
  opkg install $FILES
else
  apk update >/dev/null 2>&1 || echo "（軟件源更新失敗；若依賴已安裝可忽略）"
  # shellcheck disable=SC2086
  apk add --allow-untrusted $FILES
fi

echo
if [ "$ROLE" = client ]; then
  if [ -n "${1:-}" ]; then
    /usr/bin/vpnhub-client import "$1"
  else
    echo "已安裝。請在 LuCI「服務 → VPN-HUB 客戶端」貼上管理員給你的 vpnhub:// 鏈接，"
    echo "或執行：vpnhub-client import 'vpnhub://import?...'"
  fi
else
  if [ $# -gt 0 ]; then
    vpnhub-setup "$@"
  else
    echo "已安裝。請執行：vpnhub-setup --host <公網 IP 或 DDNS> [--user 名稱]"
    echo "之後在 LuCI「服務 → VPN-HUB」管理用戶。"
  fi
fi
