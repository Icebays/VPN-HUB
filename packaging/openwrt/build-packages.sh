#!/usr/bin/env bash
# Builds OpenWrt packages for VPN-HUB, in both formats:
#   .ipk  for opkg       (OpenWrt 22.03 – 24.10)
#   .apk  for apk-tools 3 (OpenWrt 25.12+)
#
#   VERSION=v1.0.0 APK=/path/to/apk packaging/openwrt/build-packages.sh <dist-dir> <out-dir>
#
# <dist-dir> holds vpnhub-linux-<arch>.tar.gz from server/scripts/build-release.sh.
# SB_DIR: sing-box-<arch> binaries from build-sing-box.sh (slim build); without it
# they are built here. UPX_BIN: path to upx; packs vpnhub (and a sing-box built here).
# Without APK (an apk-tools 3 binary) only .ipk files are built.
#
# Packages:
#   vpnhub-client, luci-app-vpnhub-client, luci-app-vpnhub,
#   luci-theme-vhos                                           any CPU
#   vpnhub, sing-box-vpnhub                                   one file per CPU family
# A router is a client or a server, one at a time: `vpnhub-client mode`.
#
# The per-CPU packages are marked "all"/"noarch" so that one file covers every
# OpenWrt target of that CPU family (aarch64_cortex-a53, aarch64_generic...);
# their pre-install script refuses a router of another family.
set -euo pipefail

DIST=${1:?dist dir}
OUT=${2:?out dir}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
VER=${VERSION:-v0.0.0}
VER=${VER#v}
[[ $VER =~ ^[0-9]+(\.[0-9]+)*$ ]] || VER=0.0.0
SB_VER=${SING_BOX_VERSION:-1.14.9}
ARCHES=${ARCHES:-"amd64 arm64 armv7 mipsle-softfloat mips-softfloat"}
APK=${APK:-}
MAINT="VPN-HUB <https://github.com/icebays/vpn-hub>"
URL="https://github.com/icebays/vpn-hub"

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SB_DIR=${SB_DIR:-$WORK/sb}

# OpenWrt package architecture -> release CPU family (same table as the installers).
ARCH_CHECK='[ -n "$IPKG_INSTROOT" ] && exit 0
[ -f /etc/openwrt_release ] || exit 0
. /etc/openwrt_release
case "$DISTRIB_ARCH" in
  x86_64) have=amd64 ;; i386*) have=386 ;; aarch64*) have=arm64 ;;
  arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_cortex-a17*) have=armv7 ;;
  arm_arm1176*|arm_arm11*) have=armv6 ;; arm_*) have=armv5 ;;
  mipsel_*) have=mipsle-softfloat ;; mips_*) have=mips-softfloat ;;
  mips64el_*) have=mips64le ;; mips64_*) have=mips64 ;; riscv64*) have=riscv64 ;;
  *) have=unknown ;;
esac
if [ "$have" != "@ARCH@" ]; then
  echo "This package is for @ARCH@ routers, but this router is $DISTRIB_ARCH ($have)." >&2
  echo "Download the file whose name ends in _$have from the release page." >&2
  exit 1
fi'

# ---- package scripts -------------------------------------------------------

CLIENT_POSTINST='[ -n "$IPKG_INSTROOT" ] && exit 0
mkdir -p /etc/vpnhub-client
[ -f /etc/config/vpnhub_client ] || touch /etc/config/vpnhub_client
/usr/bin/vpnhub-client announce >/dev/null 2>&1 || true
touch /etc/crontabs/root
sed -i "/vpnhub-client/d" /etc/crontabs/root
echo "*/30 * * * * /usr/bin/vpnhub-client update >/dev/null 2>&1" >> /etc/crontabs/root
echo "*/3 * * * * /usr/bin/vpnhub-client check quiet >/dev/null 2>&1" >> /etc/crontabs/root
echo "*/5 * * * * /usr/bin/vpnhub-client ddns update >/dev/null 2>&1" >> /etc/crontabs/root
echo "* * * * * ucode /usr/share/vpnhub-client/router.uc tick >/dev/null 2>&1" >> /etc/crontabs/root
/etc/init.d/cron enable 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true
/etc/init.d/vpnhub-client enable
/etc/init.d/vpnhub-router enable
/etc/init.d/vpnhub-router restart 2>/dev/null
if [ -f /etc/vpnhub-client/sing-box.json ]; then
  /etc/init.d/vpnhub-client restart 2>/dev/null
else
  echo "VPN-HUB client installed. Import your link: vpnhub-client import '"'"'vpnhub://import?...'"'"'"
  echo "(or LuCI -> Services -> VPN-HUB)"
  echo "New router? First-time setup from a phone: vpnhub-client setup"
fi
exit 0'

CLIENT_PRERM='[ -n "$IPKG_INSTROOT" ] && exit 0
/etc/init.d/vpnhub-client stop 2>/dev/null || true
/etc/init.d/vpnhub-client disable 2>/dev/null || true
/etc/init.d/vpnhub-router stop 2>/dev/null || true
/etc/init.d/vpnhub-router disable 2>/dev/null || true
sed -i "/vpnhub-client/d" /etc/crontabs/root 2>/dev/null || true
/etc/init.d/cron restart 2>/dev/null || true
for a in $(uci -q get dhcp.@dnsmasq[0].address); do
  case "$a" in /vpnhub-router.internal/*) uci -q del_list "dhcp.@dnsmasq[0].address=$a" ;; esac
done
uci -q commit dhcp
/etc/init.d/dnsmasq reload 2>/dev/null || true
exit 0'

SERVER_POSTINST='[ -n "$IPKG_INSTROOT" ] && exit 0
if [ -f /etc/vpnhub/state.json ]; then
  /etc/init.d/vpnhub enable
  /etc/init.d/vpnhub restart 2>/dev/null
else
  echo "VPN-HUB server installed. Make this router a server (its client stops) with:"
  echo "  vpnhub-setup --host <public IP or DDNS name> [--user alice]"
fi
exit 0'

SERVER_PRERM='[ -n "$IPKG_INSTROOT" ] && exit 0
/etc/init.d/vpnhub stop 2>/dev/null || true
/etc/init.d/vpnhub disable 2>/dev/null || true
nft delete table inet vpnhub 2>/dev/null || true
exit 0'

LUCI_POSTINST='[ -n "$IPKG_INSTROOT" ] && exit 0
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd reload 2>/dev/null
exit 0'

# ---- builders --------------------------------------------------------------

# script <file> <body>: writes an executable /bin/sh script.
script() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod 755 "$1"; }

# ipk <name> <version> <arch-label> <depends> <description> <root> [preinst] [postinst] [prerm]
ipk() {
  local name=$1 version=$2 label=$3 depends=$4 desc=$5 root=$6 preinst=${7:-} postinst=${8:-} prerm=${9:-}
  local d="$WORK/ipk-$name-$label"
  rm -rf "$d"; mkdir -p "$d/control"
  local size; size=$(du -sk "$root" | cut -f1)
  {
    echo "Package: $name"
    echo "Version: $version-1"
    [ -n "$depends" ] && echo "Depends: $depends"
    [ "$name" = sing-box-vpnhub ] && echo "Provides: sing-box"
    echo "Section: net"
    echo "Architecture: all"
    echo "Installed-Size: $((size * 1024))"
    echo "Maintainer: $MAINT"
    echo "License: MIT"
    echo "Source: $URL"
    echo "Description: $desc"
  } > "$d/control/control"
  [ -n "$preinst" ] && script "$d/control/preinst" "$preinst"
  [ -n "$postinst" ] && script "$d/control/postinst" "$postinst"
  [ -n "$prerm" ] && script "$d/control/prerm" "$prerm"
  echo "2.0" > "$d/debian-binary"
  local tarflags=(--format=gnu --numeric-owner --owner=0 --group=0 --sort=name --mtime=@0)
  tar "${tarflags[@]}" -C "$d/control" -czf "$d/control.tar.gz" .
  tar "${tarflags[@]}" -C "$root" -czf "$d/data.tar.gz" .
  tar "${tarflags[@]}" -C "$d" -czf "$OUT/${name}_${version}-1_${label}.ipk" ./debian-binary ./data.tar.gz ./control.tar.gz
  echo "built ${name}_${version}-1_${label}.ipk"
}

# apkpkg: same arguments as ipk.
apkpkg() {
  [ -n "$APK" ] || return 0
  local name=$1 version=$2 label=$3 depends=$4 desc=$5 root=$6 preinst=${7:-} postinst=${8:-} prerm=${9:-}
  local d="$WORK/apk-$name-$label"
  rm -rf "$d"; mkdir -p "$d"
  local args=(mkpkg --info "name:$name" --info "version:$version-r1" --info "arch:noarch"
    --info "description:$desc" --info "license:MIT" --info "url:$URL" --info "maintainer:$MAINT"
    --info "origin:vpnhub" --files "$root")
  [ -n "$depends" ] && args+=(--info "depends:${depends//,/}")
  [ "$name" = sing-box-vpnhub ] && args+=(--info "provides:sing-box=$version-r1")
  if [ -n "$preinst" ]; then script "$d/pre-install" "$preinst"; args+=(--script "pre-install:$d/pre-install" --script "pre-upgrade:$d/pre-install"); fi
  if [ -n "$postinst" ]; then script "$d/post-install" "$postinst"; args+=(--script "post-install:$d/post-install" --script "post-upgrade:$d/post-install"); fi
  if [ -n "$prerm" ]; then script "$d/pre-deinstall" "$prerm"; args+=(--script "pre-deinstall:$d/pre-deinstall"); fi
  local file="${name}-${version}-r1"
  [ "$label" != all ] && file+="_$label"
  "$APK" "${args[@]}" --output "$OUT/$file.apk"
  echo "built $file.apk"
}

pkg() { ipk "$@"; apkpkg "$@"; }

# ---- arch-independent packages ---------------------------------------------

r="$WORK/root-client"
install -Dm755 "$ROOT/clients/openwrt/vpnhub-client" "$r/usr/bin/vpnhub-client"
install -Dm755 "$ROOT/clients/openwrt/files/vpnhub-client.init" "$r/etc/init.d/vpnhub-client"
install -Dm755 "$ROOT/clients/openwrt/vpnhub-router-api" "$r/www/cgi-bin/vpnhub"
install -Dm755 "$ROOT/clients/openwrt/files/vpnhub-router.init" "$r/etc/init.d/vpnhub-router"
for f in compose.uc router.uc own.uc services.json lang.json guest.nft defaults/dhcp defaults/firewall portal/index.html portal/portal.cgi; do
  install -Dm644 "$ROOT/clients/openwrt/files/$f" "$r/usr/share/vpnhub-client/$f"
done
echo "v$VER" > "$r/usr/share/vpnhub-client/version"
install -Dm644 "$ROOT/clients/openwrt/files/vpnhub-ddns.hotplug" "$r/etc/hotplug.d/iface/95-vpnhub-ddns"
pkg vpnhub-client "$VER" all "sing-box-vpnhub, curl, ca-bundle, kmod-tun, ucode, ucode-mod-fs, ucode-mod-uci, ucode-mod-ubus" \
  "VPN-HUB router client: whole-LAN proxy with automatic node selection and blocked-port reports" \
  "$r" "" "$CLIENT_POSTINST" "$CLIENT_PRERM"

r="$WORK/root-luci-client"
mkdir -p "$r"; cp -a "$ROOT/clients/openwrt/luci-app-vpnhub-client/root/." "$r/" && python3 "$ROOT/packaging/openwrt/minify.py" "$r"
pkg luci-app-vpnhub-client "$VER" all "vpnhub-client, luci-base" \
  "LuCI app for the VPN-HUB router client (Services -> VPN-HUB)" "$r" "" "$LUCI_POSTINST"

r="$WORK/root-luci-server"
mkdir -p "$r"; cp -a "$ROOT/server/openwrt/luci-app-vpnhub/root/." "$r/" && python3 "$ROOT/packaging/openwrt/minify.py" "$r"
pkg luci-app-vpnhub "$VER" all "vpnhub, luci-app-vpnhub-client, luci-base" \
  "LuCI pages of the VPN-HUB server (Services -> VPN-HUB)" "$r" "" "$LUCI_POSTINST"

THEME_POSTINST='[ -n "$IPKG_INSTROOT" ] && exit 0
f=/etc/uci-defaults/30_luci-theme-vhos
[ -f "$f" ] && sh "$f" && rm -f "$f"
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/* 2>/dev/null
exit 0'

THEME_PRERM='[ -n "$IPKG_INSTROOT" ] && exit 0
[ "$1" = upgrade ] && exit 0
uci -q delete luci.themes.vhOS
[ "$(uci -q get luci.main.mediaurlbase)" = /luci-static/vhos ] && uci -q set luci.main.mediaurlbase=/luci-static/bootstrap
uci -q commit luci
exit 0'

r="$WORK/root-luci-theme"
mkdir -p "$r"; cp -a "$ROOT/clients/openwrt/luci-theme-vhos/root/." "$r/" && python3 "$ROOT/packaging/openwrt/minify.py" "$r"
pkg luci-theme-vhos "$VER" all "luci-base" \
  "vhOS: the VPN-HUB theme for LuCI (sidebar layout, follows the system light/dark mode)" "$r" "" "$THEME_POSTINST" "$THEME_PRERM"

# ---- per-CPU packages ------------------------------------------------------

for arch in $ARCHES; do
  check=${ARCH_CHECK//@ARCH@/$arch}

  r="$WORK/root-vpnhub-$arch"
  mkdir -p "$r/usr/bin"
  tar -xzf "$DIST/vpnhub-linux-$arch.tar.gz" -C "$r/usr/bin" vpnhub
  chmod 755 "$r/usr/bin/vpnhub"
  # Packed with UPX when UPX_BIN is set: about a third of the size on flash.
  if [ -n "${UPX_BIN:-}" ]; then "$UPX_BIN" -q --lzma --best "$r/usr/bin/vpnhub" >/dev/null; fi
  install -Dm755 "$ROOT/server/openwrt/files/vpnhub.init" "$r/etc/init.d/vpnhub"
  install -Dm755 "$ROOT/server/openwrt/install.sh" "$r/usr/libexec/vpnhub/install.sh"
  mkdir -p "$r/usr/sbin"
  script "$r/usr/sbin/vpnhub-setup" '/usr/bin/vpnhub-client mode server "$@" || { cat /tmp/vpnhub-client/mode.log; exit 1; }
grep -E "Admin panel|Username|Password|Existing data" /tmp/vpnhub-client/mode.log'
  pkg vpnhub "$VER" "$arch" "vpnhub-client, sing-box-vpnhub, curl, ca-bundle, kmod-nft-nat" \
    "VPN-HUB server: multi-protocol proxy hub with port rotation (run vpnhub-setup after installing)" \
    "$r" "$check" "$SERVER_POSTINST" "$SERVER_PRERM"

  r="$WORK/root-sb-$arch"
  mkdir -p "$r/usr/bin"
  # Slim build: only the protocols VPN-HUB uses, about a tenth of the upstream size with UPX.
  if [ ! -f "$SB_DIR/sing-box-$arch" ]; then
    "$ROOT/packaging/openwrt/build-sing-box.sh" "$SB_VER" "$SB_DIR" "$arch"
  fi
  install -m755 "$SB_DIR/sing-box-$arch" "$r/usr/bin/sing-box"
  pkg sing-box-vpnhub "$SB_VER" "$arch" "" \
    "sing-box $SB_VER, slim build for VPN-HUB (VLESS-Reality, VMess, Shadowsocks, Hysteria2, WireGuard, OpenVPN, TUN)" "$r" "$check"
done

ls -la "$OUT"
