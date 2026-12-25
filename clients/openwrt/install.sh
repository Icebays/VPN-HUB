#!/bin/sh
# VPN-HUB client for OpenWrt routers: whole-LAN proxy through sing-box TUN
# with automatic subscription updates, failover and blocked-port reports.
#
#   sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt/install.sh)" -- '<vpnhub://import?... or subscription URL>'
#
# Options: --sing-box VER   --no-bypass (send mainland traffic through the proxy too)
#          --no-theme (keep the current LuCI theme instead of vhOS)   --uninstall
#          --no-setup (do not offer the first-time setup at the end)
set -e
SING_BOX_VERSION="1.14.9"
BYPASS=1
THEME=1
SETUP=1
LINK=""
RAW="https://raw.githubusercontent.com/icebays/vpn-hub/main/clients/openwrt"
REPO="icebays/vpn-hub"
VERSION="latest"

while [ $# -gt 0 ]; do
  case "$1" in
    --sing-box) SING_BOX_VERSION=${2#v}; shift 2 ;;
    --no-bypass) BYPASS=0; shift ;;
    --no-theme) THEME=0; shift ;;
    --no-setup) SETUP=0; shift ;;
    --uninstall)
      /etc/init.d/vpnhub-client stop 2>/dev/null || true
      /etc/init.d/vpnhub-client disable 2>/dev/null || true
      /etc/init.d/vpnhub-router stop 2>/dev/null || true
      /etc/init.d/vpnhub-router disable 2>/dev/null || true
      # The guest Wi-Fi's firewall zone reads a file that goes away now.
      if [ -n "$(uci -q get firewall.vpnhub_guest_zone)" ]; then
        ucode /usr/share/vpnhub-client/router.uc guest-off 2>/dev/null || true
        /etc/init.d/network reload; /etc/init.d/firewall reload 2>/dev/null; wifi reload 2>/dev/null || true
      fi
      rm -f /etc/init.d/vpnhub-client /etc/init.d/vpnhub-router /usr/bin/vpnhub-client /www/cgi-bin/vpnhub /etc/hotplug.d/iface/95-vpnhub-ddns
      rm -rf /usr/share/vpnhub-client /etc/vpnhub-client/setup /etc/vpnhub-client/pending
      for a in $(uci -q get dhcp.@dnsmasq[0].address); do
        case "$a" in /vpnhub-router.internal/*) uci -q del_list "dhcp.@dnsmasq[0].address=$a" ;; esac
      done
      uci -q commit dhcp; /etc/init.d/dnsmasq reload 2>/dev/null || true
      rm -rf /www/luci-static/resources/view/vpnhub-client /usr/share/luci/menu.d/luci-app-vpnhub-client.json /usr/share/rpcd/acl.d/luci-app-vpnhub-client.json /tmp/luci-indexcache*
      rm -rf /www/luci-static/vhos /usr/share/ucode/luci/template/themes/vhos /www/luci-static/resources/menu-vhos.js /www/luci-static/resources/view/status/include/00_vhos_devices.js /www/luci-static/resources/vhos /www/luci-static/resources/view/vhos /usr/share/luci/menu.d/luci-theme-vhos.json /usr/share/rpcd/acl.d/luci-theme-vhos.json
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

# Dependencies come from the OpenWrt feeds (reachable from mainland China);
# an offline install goes on if they are already there.
if command -v apk >/dev/null 2>&1; then PM="apk add"; apk update >/dev/null 2>&1 || true
else PM="opkg install"; opkg update >/dev/null 2>&1 || true; fi
for p in ca-bundle curl kmod-tun kmod-nft-tproxy kmod-nft-socket ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus libustream-mbedtls px5g-mbedtls; do $PM $p >/dev/null 2>&1 || true; done

# Release files: each version's VPN-HUB-Client-OpenWrt-<CPU>.tar.gz (this
# script, the LuCI files and a slim sing-box) is in the "files-<tag>" release
# beside it. Releases before v3.0.1 kept a sing-box-slim archive in the
# release itself.
release_file() { # <name> <output file> [name in releases before v3.0.1]
  if [ -z "${RELEASE_TAG:-}" ]; then
    RELEASE_TAG=$VERSION
    if [ "$RELEASE_TAG" = latest ]; then
      RELEASE_TAG=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") || return 1
      RELEASE_TAG=${RELEASE_TAG##*/}
    fi
  fi
  curl -fsL --retry 3 -o "$2" "https://github.com/$REPO/releases/download/files-$RELEASE_TAG/$1" ||
    curl -fsL --retry 3 -o "$2" "https://github.com/$REPO/releases/download/$RELEASE_TAG/${3:-$1}"
}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Run from an unpacked bundle (offline install), or fetch this CPU's bundle.
# CPUs without one use the files on GitHub and the upstream sing-box.
SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
if [ ! -f "$SELF_DIR/sing-box" ] || [ ! -f "$SELF_DIR/vpnhub-client" ]; then
  echo "==> VPN-HUB-Client-OpenWrt-$ARCH"
  if release_file "VPN-HUB-Client-OpenWrt-$ARCH.tar.gz" "$TMP/bundle.tgz" && tar -xzf "$TMP/bundle.tgz" -C "$TMP" 2>/dev/null \
    && [ -f "$TMP/VPN-HUB-Client-OpenWrt-$ARCH/sing-box" ]; then
    SELF_DIR="$TMP/VPN-HUB-Client-OpenWrt-$ARCH"
  else
    echo "  (no bundle for $ARCH; using the files on GitHub)"
  fi
fi

if [ -f "$SELF_DIR/sing-box" ]; then
  echo "==> sing-box (slim, $ARCH)"
  cp "$SELF_DIR/sing-box" /usr/bin/sing-box.new && mv /usr/bin/sing-box.new /usr/bin/sing-box
  chmod 755 /usr/bin/sing-box
elif ! sing-box version 2>/dev/null | grep -q "$SING_BOX_VERSION"; then
  echo "==> sing-box $SING_BOX_VERSION ($ARCH)"
  # The slim build of releases before v3.0.1, then the upstream release
  # (OpenWrt uses musl: the static -musl build where there is one).
  if release_file "sing-box-slim-${SING_BOX_VERSION}-linux-${ARCH}.tar.gz" "$TMP/sb.tgz" \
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
fi

echo "==> vpnhub-client"
if [ -f "$SELF_DIR/vpnhub-client" ]; then cp "$SELF_DIR/vpnhub-client" /usr/bin/vpnhub-client
else curl -fsSL -o /usr/bin/vpnhub-client "$RAW/vpnhub-client"; fi
chmod 755 /usr/bin/vpnhub-client
mkdir -p /etc/vpnhub-client
# The release these files come from, for `vpnhub-client upgrade`.
mkdir -p /usr/share/vpnhub-client
if [ -f "$SELF_DIR/VERSION" ]; then cp "$SELF_DIR/VERSION" /usr/share/vpnhub-client/version
elif [ -n "${RELEASE_TAG:-}" ]; then echo "$RELEASE_TAG" > /usr/share/vpnhub-client/version; fi

# Per-device and per-domain rules, and what the app's router page needs:
# Wi-Fi, ports, diagnosis, the first-time setup...
for f in compose.uc router.uc own.uc services.json lang.json guest.nft defaults/dhcp defaults/firewall portal/index.html portal/portal.cgi; do
  mkdir -p "/usr/share/vpnhub-client/$(dirname "$f")"
  if [ -f "$SELF_DIR/files/$f" ]; then cp "$SELF_DIR/files/$f" "/usr/share/vpnhub-client/$f"
  else curl -fsSL -o "/usr/share/vpnhub-client/$f" "$RAW/files/$f"; fi
done

# LAN API for the app (pairing and remote control): /cgi-bin/vpnhub
mkdir -p /www/cgi-bin
if [ -f "$SELF_DIR/vpnhub-router-api" ]; then cp "$SELF_DIR/vpnhub-router-api" /www/cgi-bin/vpnhub
else curl -fsSL -o /www/cgi-bin/vpnhub "$RAW/vpnhub-router-api"; fi
chmod 755 /www/cgi-bin/vpnhub
/usr/bin/vpnhub-client announce || true

for i in vpnhub-client vpnhub-router; do
  if [ -f "$SELF_DIR/files/$i.init" ]; then cp "$SELF_DIR/files/$i.init" "/etc/init.d/$i"
  else curl -fsSL -o "/etc/init.d/$i" "$RAW/files/$i.init"; fi
  chmod +x "/etc/init.d/$i"
  "/etc/init.d/$i" enable
done
/etc/init.d/vpnhub-router restart 2>/dev/null || true
# HTTPS for the app: OpenWrt makes the web server's certificate when it
# starts and has none yet.
[ -s "$(uci -q get uhttpd.main.cert || echo /etc/uhttpd.crt)" ] || /etc/init.d/uhttpd restart 2>/dev/null || true

# DDNS: update the domain when the WAN comes up (and from cron below).
mkdir -p /etc/hotplug.d/iface
if [ -f "$SELF_DIR/files/vpnhub-ddns.hotplug" ]; then cp "$SELF_DIR/files/vpnhub-ddns.hotplug" /etc/hotplug.d/iface/95-vpnhub-ddns
else curl -fsSL -o /etc/hotplug.d/iface/95-vpnhub-ddns "$RAW/files/vpnhub-ddns.hotplug" || true; fi

# LuCI app: 服務 → VPN-HUB 客戶端
if [ -d /www/luci-static/resources ]; then
  echo "==> luci-app-vpnhub-client"
  LUCI_FILES="usr/share/luci/menu.d/luci-app-vpnhub-client.json
usr/share/rpcd/acl.d/luci-app-vpnhub-client.json
www/luci-static/resources/view/vpnhub-client/overview.js
www/luci-static/resources/view/vpnhub-client/settings.js
www/luci-static/resources/view/vpnhub-client/hop.js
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
usr/share/ucode/luci/template/themes/vhos/wordmark.ut
usr/share/luci/menu.d/luci-theme-vhos.json
usr/share/rpcd/acl.d/luci-theme-vhos.json
www/luci-static/vhos/cascade.css
www/luci-static/vhos/logo.svg
www/luci-static/vhos/fonts/barlow-sc-400.woff2
www/luci-static/vhos/fonts/barlow-sc-500.woff2
www/luci-static/vhos/fonts/barlow-sc-600.woff2
www/luci-static/vhos/fonts/OFL.txt
www/luci-static/resources/menu-vhos.js
www/luci-static/resources/vhos/kit.js
www/luci-static/resources/view/vhos/home.js
www/luci-static/resources/view/vhos/wan.js
www/luci-static/resources/view/vhos/wifi.js
www/luci-static/resources/view/vhos/devices.js
www/luci-static/resources/view/vhos/vpn.js
www/luci-static/resources/view/vhos/guest.js
www/luci-static/resources/view/vhos/ports.js
www/luci-static/resources/view/vhos/ddns.js
www/luci-static/resources/view/vhos/split.js
www/luci-static/resources/view/vhos/backup.js
www/luci-static/resources/view/status/include/00_vhos_devices.js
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

# Refresh the profile every 30 min; probe the nodes every 3 min; DDNS every
# 5 min; schedules, usage and notices every minute.
touch /etc/crontabs/root
sed -i '/vpnhub-client/d' /etc/crontabs/root
echo "*/30 * * * * /usr/bin/vpnhub-client update >/dev/null 2>&1" >> /etc/crontabs/root
echo "*/3 * * * * /usr/bin/vpnhub-client check quiet >/dev/null 2>&1" >> /etc/crontabs/root
echo "*/5 * * * * /usr/bin/vpnhub-client ddns update >/dev/null 2>&1" >> /etc/crontabs/root
echo "* * * * * ucode /usr/share/vpnhub-client/router.uc tick >/dev/null 2>&1" >> /etc/crontabs/root
/etc/init.d/cron enable 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true

if [ -n "$LINK" ]; then
  BYPASS_CN_OVERRIDE=$BYPASS /usr/bin/vpnhub-client import "$LINK"
else
  echo "Now run: vpnhub-client import '<your vpnhub:// link or subscription URL>'"
fi
echo "Done. Status: vpnhub-client status, or LuCI → Services → VPN-HUB 客戶端"

# At a terminal: offer the first-time setup (asked twice; "no" ends here).
if [ "$SETUP" = 1 ] && [ -t 0 ] && [ -t 1 ]; then /usr/bin/vpnhub-client setup ask; fi
