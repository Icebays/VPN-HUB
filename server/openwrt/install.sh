#!/bin/sh
# VPN-HUB server installer for OpenWrt 22.03+ (fw4/nftables; opkg or apk).
#
#   sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host <your-wan-ip-or-ddns>
#
# Options: --host H  --panel-port P  --admin-pass PW  --user NAME
#          --protocols LIST  --version TAG  --sing-box VER  --uninstall
#          --package  (set up an install from the .ipk/.apk packages: no downloads;
#                      the packages run this as `vpnhub-setup`)
#
# Runs the same vpnhub + sing-box as the Linux/Docker server. The router
# must have a public IPv4 (or IPv6) address or port forwarding from the
# upstream modem for the rotation range.
set -e

REPO="icebays/vpn-hub"
SING_BOX_VERSION="1.14.9"
VERSION="latest"
HOST=""
PANEL_PORT=8443
ADMIN_PASS=""
FIRST_USER=""
PROTOCOLS=""
DATA_DIR=/etc/vpnhub
BIN_DIR=/usr/bin
PKG_MODE=0

while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST=$2; shift 2 ;;
    --panel-port) PANEL_PORT=$2; shift 2 ;;
    --admin-pass) ADMIN_PASS=$2; shift 2 ;;
    --user) FIRST_USER=$2; shift 2 ;;
    --protocols) PROTOCOLS=$2; shift 2 ;;
    --version) VERSION=$2; shift 2 ;;
    --sing-box) SING_BOX_VERSION=${2#v}; shift 2 ;;
    --package) PKG_MODE=1; shift ;;
    --uninstall)
      /etc/init.d/vpnhub stop 2>/dev/null || true
      /etc/init.d/vpnhub disable 2>/dev/null || true
      rm -f /etc/init.d/vpnhub "$BIN_DIR/vpnhub"
      rm -rf /www/luci-static/resources/view/vpnhub /usr/share/luci/menu.d/luci-app-vpnhub.json /usr/share/rpcd/acl.d/luci-app-vpnhub.json /tmp/luci-indexcache*
      /etc/init.d/rpcd reload 2>/dev/null || true
      nft delete table inet vpnhub 2>/dev/null || true
      while uci -q delete firewall.vpnhub_ports; do :; done
      while uci -q delete firewall.vpnhub_range; do :; done
      while uci -q delete firewall.vpnhub_panel; do :; done
      uci commit firewall; /etc/init.d/firewall reload
      echo "VPN-HUB removed (data kept in $DATA_DIR, sing-box binary kept)."
      exit 0 ;;
    *) echo "unknown option $1"; exit 1 ;;
  esac
done

[ -f /etc/openwrt_release ] || { echo "this script is for OpenWrt"; exit 1; }
. /etc/openwrt_release

# Map OpenWrt package architecture to release asset names.
openwrt_arch() {
  case "$DISTRIB_ARCH" in
    x86_64) echo amd64 ;;
    i386*) echo 386 ;;
    aarch64*) echo arm64 ;;
    arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_cortex-a17*) echo armv7 ;;
    arm_arm1176*|arm_arm11*) echo armv6 ;;
    arm_*) echo armv5 ;;
    mipsel_*) echo mipsle-softfloat ;;
    mips_*) echo mips-softfloat ;;
    mips64el_*) echo mips64le ;;
    mips64_*) echo mips64 ;;
    riscv64*) echo riscv64 ;;
    loongarch64*) echo loong64 ;;
    *) return 1 ;;
  esac
}
ARCH=$(openwrt_arch) || { echo "unsupported architecture $DISTRIB_ARCH"; exit 1; }
echo "==> OpenWrt $DISTRIB_RELEASE ($DISTRIB_ARCH -> $ARCH)"

SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
if [ "$PKG_MODE" = 0 ]; then
# Dependencies come from the OpenWrt feeds (reachable from mainland China);
# an offline install goes on if they are already there.
if command -v apk >/dev/null 2>&1; then PM="apk add"; apk update >/dev/null 2>&1 || true
else PM="opkg install"; opkg update >/dev/null 2>&1 || true; fi
for pkg in ca-bundle curl kmod-nft-nat kmod-tun; do
  $PM $pkg >/dev/null 2>&1 || true
done
command -v nft >/dev/null || { echo "nftables (fw4) is required (OpenWrt 22.03+)"; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Release files: each version's VPN-HUB-Server-OpenWrt-<CPU>.tar.gz (this
# script, the LuCI files, vpnhub and a slim sing-box) and
# VPN-HUB-Server-Linux-<CPU>.tar.gz are in the "files-<tag>" release beside
# it. Releases before v3.0.1 used other names, in the release itself.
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

# Run from an unpacked bundle (offline install), or fetch this CPU's bundle.
# CPUs without one get vpnhub and the upstream sing-box separately.
if [ ! -f "$SELF_DIR/vpnhub" ] || [ ! -f "$SELF_DIR/sing-box" ]; then
  echo "==> VPN-HUB-Server-OpenWrt-$ARCH"
  if release_file "VPN-HUB-Server-OpenWrt-$ARCH.tar.gz" "$TMP/bundle.tgz" && tar -xzf "$TMP/bundle.tgz" -C "$TMP" 2>/dev/null \
    && [ -f "$TMP/VPN-HUB-Server-OpenWrt-$ARCH/vpnhub" ]; then
    SELF_DIR="$TMP/VPN-HUB-Server-OpenWrt-$ARCH"
  else
    echo "  (no bundle for $ARCH; downloading vpnhub and sing-box separately)"
  fi
fi

/etc/init.d/vpnhub stop 2>/dev/null || true
if [ -f "$SELF_DIR/sing-box" ]; then
  echo "==> sing-box (slim, $ARCH)"
  cp "$SELF_DIR/sing-box" "$BIN_DIR/sing-box"
else
  echo "==> sing-box $SING_BOX_VERSION"
  # The slim build of releases before v3.0.1, then the upstream release
  # (OpenWrt uses musl: the static -musl build where there is one).
  if release_file "sing-box-slim-${SING_BOX_VERSION}-linux-${ARCH}.tar.gz" "$TMP/sb.tgz" \
    && tar -xzf "$TMP/sb.tgz" -C "$TMP" sing-box 2>/dev/null; then
    cp "$TMP/sing-box" "$BIN_DIR/sing-box"
  else
    SB_ARCH=""
    for v in "$ARCH-musl" "$ARCH"; do
      if curl -fsL --retry 3 -o "$TMP/sb.tgz" \
        "https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}/sing-box-${SING_BOX_VERSION}-linux-${v}.tar.gz"; then
        SB_ARCH=$v; break
      fi
    done
    [ -n "$SB_ARCH" ] || { echo "could not download sing-box $SING_BOX_VERSION for $ARCH"; exit 1; }
    tar -xzf "$TMP/sb.tgz" -C "$TMP"
    cp "$TMP/sing-box-${SING_BOX_VERSION}-linux-${SB_ARCH}/sing-box" "$BIN_DIR/sing-box"
  fi
fi
chmod 755 "$BIN_DIR/sing-box"

echo "==> vpnhub"
if [ -f "$SELF_DIR/vpnhub" ]; then
  cp "$SELF_DIR/vpnhub" "$BIN_DIR/vpnhub"
else
  release_file "VPN-HUB-Server-Linux-$ARCH.tar.gz" "$TMP/vh.tgz" "vpnhub-linux-$ARCH.tar.gz" ||
    { echo "could not download VPN-HUB-Server-Linux-$ARCH.tar.gz ($VERSION)"; exit 1; }
  tar -xzf "$TMP/vh.tgz" -C "$TMP"
  cp "$TMP/vpnhub" "$BIN_DIR/vpnhub"
fi
chmod 755 "$BIN_DIR/vpnhub"
fi
command -v nft >/dev/null || { echo "nftables (fw4) is required (OpenWrt 22.03+)"; exit 1; }

if [ ! -f "$DATA_DIR/state.json" ]; then
  if [ -z "$HOST" ]; then
    HOST=$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)
    [ -n "$HOST" ] || { echo "pass --host <public ip or ddns name>"; exit 1; }
  fi
  set -- init --dir "$DATA_DIR" --host "$HOST" --panel-port "$PANEL_PORT" --firewall nft --sing-box "$BIN_DIR/sing-box"
  [ -n "$ADMIN_PASS" ] && set -- "$@" --admin-pass "$ADMIN_PASS"
  [ -n "$PROTOCOLS" ] && set -- "$@" --protocols "$PROTOCOLS"
  "$BIN_DIR/vpnhub" "$@" | tee /tmp/vpnhub-credentials.txt
  mv /tmp/vpnhub-credentials.txt "$DATA_DIR/INITIAL-CREDENTIALS.txt"
  chmod 600 "$DATA_DIR/INITIAL-CREDENTIALS.txt"
fi

echo "==> firewall (fw4) rules"
# fw4 drops WAN input by default. The redirect happens in prerouting, so
# fw4's input chain only sees the internal ports: accept those (vpnhub drops
# any packet that hits them directly) plus the panel. The rotation range
# itself is deliberately NOT opened.
# Ports come from the saved settings, so a re-install over existing data
# opens the same ones.
INTERNAL=$(jsonfilter -i "$DATA_DIR/config.json" -e '@.protocols[@.enabled=true].port' 2>/dev/null | tr '\n' ' ' | sed 's/ $//')
LISTEN=$(jsonfilter -i "$DATA_DIR/config.json" -e '@.panel.listen' 2>/dev/null)
[ -n "${LISTEN##*:}" ] && PANEL_PORT=${LISTEN##*:}
while uci -q delete firewall.vpnhub_ports; do :; done
while uci -q delete firewall.vpnhub_range; do :; done
while uci -q delete firewall.vpnhub_panel; do :; done
uci -q batch <<EOF
set firewall.vpnhub_ports=rule
set firewall.vpnhub_ports.name='Allow-VPNHUB-internal'
set firewall.vpnhub_ports.src='wan'
set firewall.vpnhub_ports.proto='tcp udp'
set firewall.vpnhub_ports.dest_port='$INTERNAL'
set firewall.vpnhub_ports.target='ACCEPT'
set firewall.vpnhub_panel=rule
set firewall.vpnhub_panel.name='Allow-VPNHUB-panel'
set firewall.vpnhub_panel.src='wan'
set firewall.vpnhub_panel.proto='tcp'
set firewall.vpnhub_panel.dest_port='$PANEL_PORT'
set firewall.vpnhub_panel.target='ACCEPT'
commit firewall
EOF
/etc/init.d/firewall reload >/dev/null 2>&1 || true

echo "==> procd service"
if [ "$PKG_MODE" = 0 ]; then
  RAW="https://raw.githubusercontent.com/$REPO/main/server/openwrt"
  if [ -f "$SELF_DIR/files/vpnhub.init" ]; then cp "$SELF_DIR/files/vpnhub.init" /etc/init.d/vpnhub
  else curl -fsSL -o /etc/init.d/vpnhub "$RAW/files/vpnhub.init"; fi
fi
chmod +x /etc/init.d/vpnhub
/etc/init.d/vpnhub enable
/etc/init.d/vpnhub restart
sleep 3

# LuCI app: 服務 → VPN-HUB
if [ "$PKG_MODE" = 0 ] && [ -d /www/luci-static/resources ]; then
  echo "==> luci-app-vpnhub"
  RAW="https://raw.githubusercontent.com/$REPO/main/server/openwrt"
  for f in usr/share/luci/menu.d/luci-app-vpnhub.json usr/share/rpcd/acl.d/luci-app-vpnhub.json \
           www/luci-static/resources/view/vpnhub/overview.js www/luci-static/resources/view/vpnhub/users.js \
           www/luci-static/resources/view/vpnhub/ddns.js; do
    mkdir -p "/$(dirname "$f")"
    if [ -f "$SELF_DIR/luci-app-vpnhub/root/$f" ]; then cp "$SELF_DIR/luci-app-vpnhub/root/$f" "/$f"
    else curl -fsSL -o "/$f" "$RAW/luci-app-vpnhub/root/$f" || echo "  (could not fetch $f)"; fi
  done
  rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null || true
  /etc/init.d/rpcd reload 2>/dev/null || true
fi

if [ -n "$FIRST_USER" ]; then
  "$BIN_DIR/vpnhub" user add "$FIRST_USER" --dir "$DATA_DIR" || true
fi

echo
echo "VPN-HUB is running on OpenWrt."
grep -E "Admin panel|Username|Password" "$DATA_DIR/INITIAL-CREDENTIALS.txt" 2>/dev/null || echo "Existing data kept: the admin panel and password are unchanged (reset with: vpnhub passwd <new> --dir $DATA_DIR)."
echo "Manage users: LuCI → Services → VPN-HUB, the web panel, or: vpnhub user add <name> --dir $DATA_DIR"
