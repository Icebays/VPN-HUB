#!/bin/sh
# Packs the OpenWrt packages into one download per CPU and package format,
# so a release has a few router files instead of thirty:
#
#   VPN-HUB-openwrt-<cpu>-ipk.tar.gz   OpenWrt 24.10 and older (opkg)
#   VPN-HUB-openwrt-<cpu>-apk.tar.gz   OpenWrt 25.12 and newer (apk)
#
# Each holds that CPU's packages, the CPU-independent ones, install.sh
# (bundle-install.sh) and 使用方法.txt.
#
#   packaging/openwrt/make-bundles.sh <dir with .ipk/.apk files> <out dir>
set -eu
SRC=${1:?package dir}
OUT=${2:?out dir}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

n=0
for sb in "$SRC"/sing-box-vpnhub*_*.ipk "$SRC"/sing-box-vpnhub*_*.apk; do
  [ -f "$sb" ] || continue
  base=${sb##*/}
  fmt=${base##*.}
  cpu=${base##*_}
  cpu=${cpu%.*}
  name=VPN-HUB-openwrt-$cpu-$fmt
  dir=$WORK/$name
  mkdir -p "$dir"
  for p in "$SRC"/*."$fmt"; do
    pb=${p##*/}
    case "$pb" in
      sing-box-vpnhub* | vpnhub* | luci-app-vpnhub* | luci-theme-vhos*) ;;
      *) continue ;; # not ours (e.g. the Android app, also an .apk)
    esac
    case "$pb" in
      *_"$cpu"."$fmt" | *_all.ipk) cp "$p" "$dir/" ;;
      *_*) ;; # another CPU
      *) cp "$p" "$dir/" ;; # .apk without a CPU suffix: any CPU
    esac
  done
  cp "$HERE/bundle-install.sh" "$dir/install.sh"
  chmod 755 "$dir/install.sh"
  sed "s/@NAME@/$name/g" "$HERE/bundle-readme.txt" > "$dir/使用方法.txt"
  tar -C "$WORK" -czf "$OUT/$name.tar.gz" "$name"
  echo "$OUT/$name.tar.gz"
  n=$((n + 1))
done
[ "$n" -gt 0 ] || { echo "no sing-box-vpnhub packages in $SRC" >&2; exit 1; }
