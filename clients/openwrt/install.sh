#!/bin/sh
# VPN-HUB client for OpenWrt routers: whole-LAN proxy through sing-box TUN
# with automatic subscription updates, failover and blocked-port reports.
#
#   sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- '<vpnhub://import?... or subscription URL>'
#
# Options: --sing-box VER   --no-bypass (send mainland traffic through the proxy too)
#          --no-theme (keep the current LuCI theme instead of vhOS)   --uninstall
set -e
SING_BOX_VERSION="1.14.9"
BYPASS=1
THEME=1
LINK=""
RAW="https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt"

while [ $# -gt 0 ]; do
  case "$1" in
    --sing-box) SING_BOX_VERSION=${2#v}; shift 2 ;;
    --no-bypass) BYPASS=0; shift ;;
    --no-theme) THEME=0; shift ;;
    --uninstall)
      /etc/init.d/vpnhub-client stop 2>/dev/null || true
      /etc/init.d/vpnhub-client disable 2>/dev/null || true
      rm -f /etc/init.d/vpnhub-client /usr/bin/vpnhub-client /www/cgi-bin/vpnhub /usr/share/vpnhub-client/compose.uc
      for a in $(uci -q get dhcp.@dnsmasq[0].address); do
        case "$a" in /vpnhub-router.internal/*) uci -q del_list "dhcp.@dnsmasq[0].address=$a" ;; esac
      done
      uci -q commit dhcp; /etc/init.d/dnsmasq reload 2>/dev/null || true
      rm -rf /www/luci-static/resources/view/vpnhub-client /usr/share/luci/menu.d/luci-app-vpnhub-client.json /usr/share/rpcd/acl.d/luci-app-vpnhub-client.json /tmp/luci-indexcache*
      rm -rf /www/luci-static/vhos /usr/share/ucode/luci/template/themes/vhos /www/luci-static/resources/menu-vhos.js
      uci -q delete luci.themes.vhOS
      [ "$(uci -q get luci.main.mediaurlbase)" = /luci-static/vhos ] && uci -q set luci.main.mediaurlbase=/luci-static/bootstrap
      uci -q commit luci
      /etc/init.d/rpcd reload 2>/dev/null || true
      sed -i '/vpnhub-client/d' /etc/crontabs/root 2>/dev/null || true
      /etc/init.d/cron restart 2>/dev/null || true
      echo "removed (settings kept in /etc/config/vpnhub_client and /etc/vpnhub-client)"; exit 0 ;;
    *) LINK=$1; shift ;;
  esac
done

[ -f /etc/openwrt_release ] || { echo "this script is for OpenWrt"; exit 1; }
. /etc/openwrt_release
case "$DISTRIB_ARCH" in
  x86_64) ARCH=amd64 ;; i386*) ARCH=386 ;; aarch64*) ARCH=arm64 ;;
  arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_cortex-a17*) ARCH=armv7 ;;
  arm_arm1176*|arm_arm11*) ARCH=armv6 ;; arm_*) ARCH=armv5 ;;
  mipsel_*) ARCH=mipsle-softfloat ;; mips_*) ARCH=mips-softfloat ;;
  mips64el_*) ARCH=mips64le ;; mips64_*) ARCH=mips64 ;; riscv64*) ARCH=riscv64 ;;
  *) echo "unsupported architecture $DISTRIB_ARCH"; exit 1 ;;
esac

if command -v apk >/dev/null 2>&1; then apk update >/dev/null; PM="apk add"; else opkg update >/dev/null; PM="opkg install"; fi
for p in ca-bundle curl kmod-tun kmod-nft-tproxy kmod-nft-socket ucode ucode-mod-fs ucode-mod-uci; do $PM $p >/dev/null 2>&1 || true; done

if ! sing-box version 2>/dev/null | grep -q "$SING_BOX_VERSION"; then
  echo "==> sing-box $SING_BOX_VERSION ($ARCH)"
  TMP=$(mktemp -d)
  # First the slim build from the VPN-HUB release (about 10 MB instead of 90 MB),
  # then the upstream release (OpenWrt uses musl: the static -musl build where there is one).
  if curl -fsL --retry 3 -o "$TMP/sb.tgz" "https://github.com/icebays/vpn-hub/releases/latest/download/sing-box-slim-${SING_BOX_VERSION}-linux-${ARCH}.tar.gz" \
    && tar -xzf "$TMP/sb.tgz" -C "$TMP" sing-box 2>/dev/null; then
    cp "$TMP/sing-box" /usr/bin/sing-box
  else
    SB_ARCH=""
    for v in "$ARCH-musl" "$ARCH"; do
      if curl -fsL --retry 3 -o "$TMP/sb.tgz" "https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}/sing-box-${SING_BOX_VERSION}-linux-${v}.tar.gz"; then
        SB_ARCH=$v; break
      fi
    done
    [ -n "$SB_ARCH" ] || { echo "could not download sing-box $SING_BOX_VERSION for $ARCH"; exit 1; }
    tar -xzf "$TMP/sb.tgz" -C "$TMP"
    cp "$TMP/sing-box-${SING_BOX_VERSION}-linux-${SB_ARCH}/sing-box" /usr/bin/sing-box
  fi
  chmod 755 /usr/bin/sing-box
  rm -rf "$TMP"
fi

echo "==> vpnhub-client"
SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
if [ -f "$SELF_DIR/vpnhub-client" ]; then cp "$SELF_DIR/vpnhub-client" /usr/bin/vpnhub-client
else curl -fsSL -o /usr/bin/vpnhub-client "$RAW/vpnhub-client"; fi
chmod 755 /usr/bin/vpnhub-client
mkdir -p /etc/vpnhub-client

# Per-device and per-domain rules (vpnhub-client device / domain)
mkdir -p /usr/share/vpnhub-client
if [ -f "$SELF_DIR/files/compose.uc" ]; then cp "$SELF_DIR/files/compose.uc" /usr/share/vpnhub-client/compose.uc
else curl -fsSL -o /usr/share/vpnhub-client/compose.uc "$RAW/files/compose.uc"; fi

# LAN API for the app (pairing and remote control): /cgi-bin/vpnhub
mkdir -p /www/cgi-bin
if [ -f "$SELF_DIR/vpnhub-router-api" ]; then cp "$SELF_DIR/vpnhub-router-api" /www/cgi-bin/vpnhub
else curl -fsSL -o /www/cgi-bin/vpnhub "$RAW/vpnhub-router-api"; fi
chmod 755 /www/cgi-bin/vpnhub
/usr/bin/vpnhub-client announce || true

if [ -f "$SELF_DIR/files/vpnhub-client.init" ]; then cp "$SELF_DIR/files/vpnhub-client.init" /etc/init.d/vpnhub-client
else curl -fsSL -o /etc/init.d/vpnhub-client "$RAW/files/vpnhub-client.init"; fi
chmod +x /etc/init.d/vpnhub-client
/etc/init.d/vpnhub-client enable

# LuCI app: 服務 → VPN-HUB 客戶端
if [ -d /www/luci-static/resources ]; then
  echo "==> luci-app-vpnhub-client"
  LUCI_FILES="usr/share/luci/menu.d/luci-app-vpnhub-client.json
usr/share/rpcd/acl.d/luci-app-vpnhub-client.json
www/luci-static/resources/view/vpnhub-client/overview.js
www/luci-static/resources/view/vpnhub-client/settings.js
www/luci-static/resources/vpnhub-client/qrcode.js"
  for f in $LUCI_FILES; do
    mkdir -p "/$(dirname "$f")"
    if [ -f "$SELF_DIR/luci-app-vpnhub-client/root/$f" ]; then cp "$SELF_DIR/luci-app-vpnhub-client/root/$f" "/$f"
    else curl -fsSL -o "/$f" "$RAW/luci-app-vpnhub-client/root/$f"; fi
  done
  # vhOS: the VPN-HUB look for LuCI (LuCI 23.05 or newer, which renders ucode templates).
  if [ "$THEME" = 1 ] && [ -d /usr/share/ucode/luci/template ]; then
    echo "==> luci-theme-vhos"
    THEME_FILES="usr/share/ucode/luci/template/themes/vhos/header.ut
usr/share/ucode/luci/template/themes/vhos/footer.ut
usr/share/ucode/luci/template/themes/vhos/sysauth.ut
www/luci-static/vhos/cascade.css
www/luci-static/vhos/logo.svg
www/luci-static/vhos/fonts/barlow-sc-400.woff2
www/luci-static/vhos/fonts/barlow-sc-500.woff2
www/luci-static/vhos/fonts/barlow-sc-600.woff2
www/luci-static/vhos/fonts/OFL.txt
www/luci-static/resources/menu-vhos.js
etc/uci-defaults/30_luci-theme-vhos"
    for f in $THEME_FILES; do
      mkdir -p "/$(dirname "$f")"
      if [ -f "$SELF_DIR/luci-theme-vhos/root/$f" ]; then cp "$SELF_DIR/luci-theme-vhos/root/$f" "/$f"
      else curl -fsSL -o "/$f" "$RAW/luci-theme-vhos/root/$f"; fi
    done
    sh /etc/uci-defaults/30_luci-theme-vhos && rm -f /etc/uci-defaults/30_luci-theme-vhos
  fi
  rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
  /etc/init.d/rpcd reload 2>/dev/null || true
fi

# Refresh the profile every 30 min; probe the nodes every 3 min.
touch /etc/crontabs/root
sed -i '/vpnhub-client/d' /etc/crontabs/root
echo "*/30 * * * * /usr/bin/vpnhub-client update >/dev/null 2>&1" >> /etc/crontabs/root
echo "*/3 * * * * /usr/bin/vpnhub-client check >/dev/null 2>&1" >> /etc/crontabs/root
/etc/init.d/cron enable 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true

if [ -n "$LINK" ]; then
  BYPASS_CN_OVERRIDE=$BYPASS /usr/bin/vpnhub-client import "$LINK"
else
  echo "Now run: vpnhub-client import '<your vpnhub:// link or subscription URL>'"
fi
echo "Done. Status: vpnhub-client status, or LuCI → Services → VPN-HUB 客戶端"
