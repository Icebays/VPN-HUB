#!/usr/bin/env bash
# Builds the OpenWrt installers, one per router CPU:
#
#   VPN-HUB-OpenWrt-<cpu>.tar.gz   client (whole-home VPN) and server in one;
#                                  the router is one of them at a time
#
# Each holds the install script and LuCI files from this checkout plus the
# binaries (slim sing-box, vpnhub for the server), so it installs without
# GitHub. The online install scripts download the same bundles. Works with
# opkg (OpenWrt 24.10 and older) and apk (25.12 and newer) alike.
#
#   UPX_BIN=/path/to/upx packaging/openwrt/make-bundles.sh <sing-box dir> <dist dir> <out dir> [cpu...]
#
# <sing-box dir>: sing-box-<cpu> from build-sing-box.sh.
# <dist dir>: vpnhub-linux-<cpu>.tar.gz from server/scripts/build-release.sh.
# UPX_BIN (optional) packs the server's vpnhub (about 2.5 MB instead of 9 MB).
# VERSION (optional, e.g. v3.4.0) goes into each bundle as VERSION; the
# router's `vpnhub-client upgrade` compares it with the latest release.
set -euo pipefail

SB=$(cd "${1:?sing-box dir}" && pwd)
DIST=$(cd "${2:?dist dir}" && pwd)
OUT=${3:?out dir}
shift 3
CPUS=${*:-"amd64 arm64 armv7 mipsle-softfloat mips-softfloat"}
UPX_BIN=${UPX_BIN:-}
VERSION=${VERSION:-}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pack() { # <bundle name>
  tar --owner=0 --group=0 --numeric-owner -C "$WORK" -czf "$OUT/$1.tar.gz" "$1"
  echo "$1.tar.gz  $(du -h "$OUT/$1.tar.gz" | cut -f1)"
}

for cpu in $CPUS; do
  name=VPN-HUB-OpenWrt-$cpu
  d=$WORK/$name
  mkdir -p "$d/server"
  cp -r "$ROOT/clients/openwrt/." "$d/"
  rm -rf "$d/test"
  install -m755 "$SB/sing-box-$cpu" "$d/sing-box"
  cp -r "$ROOT/server/openwrt/." "$d/server/"
  tar -xzf "$DIST/vpnhub-linux-$cpu.tar.gz" -C "$d/server" vpnhub
  chmod 755 "$d/server/vpnhub"
  if [ -n "$UPX_BIN" ]; then "$UPX_BIN" -q --lzma --best "$d/server/vpnhub" >/dev/null; fi
  sed "s/@NAME@/$name/g" "$ROOT/packaging/openwrt/readme.txt" > "$d/使用方法.txt"
  if [ -n "$VERSION" ]; then echo "$VERSION" > "$d/VERSION"; fi
  pack "$name"

  # Routers on v3.6.2 and older ask for this name (vpnhub-client upgrade).
  mv "$d" "$WORK/VPN-HUB-Client-OpenWrt-$cpu"
  pack "VPN-HUB-Client-OpenWrt-$cpu"
done
