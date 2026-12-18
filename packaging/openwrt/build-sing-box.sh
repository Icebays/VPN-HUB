#!/usr/bin/env bash
# Builds a slim sing-box for routers: only what VPN-HUB uses
# (VLESS-Reality, VMess, Shadowsocks, Hysteria2, WireGuard, OpenVPN, TUN, Clash API).
# The upstream release also carries Tailscale, Cloudflared, NaiveProxy, OpenConnect,
# DHCP, ACME and more, and is about twice the size.
#
#   UPX_BIN=/path/to/upx packaging/openwrt/build-sing-box.sh <version> <out-dir> [arch...]
#
# arch: amd64 arm64 armv7 mipsle-softfloat mips-softfloat (default: all five).
# With UPX_BIN set, each binary is also packed with UPX (LZMA), about a fifth of the
# size on flash; it is unpacked into RAM when it starts.
# Writes <out-dir>/sing-box-<arch> and sing-box-slim-<version>-linux-<arch>.tar.gz
# (the release asset the OpenWrt install scripts download).
set -euo pipefail

SB_VER=${1:?sing-box version, e.g. 1.14.9}
SB_VER=${SB_VER#v}
OUT=${2:?out dir}
shift 2
ARCHES=${*:-"amd64 arm64 armv7 mipsle-softfloat mips-softfloat"}
UPX_BIN=${UPX_BIN:-}
TAGS="with_gvisor,with_quic,with_wireguard,with_utls,with_clash_api,with_openvpn,badlinkname,tfogo_checklinkname0"

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# The module from the Go proxy: the same source as the upstream tag.
export GOTOOLCHAIN=${GOTOOLCHAIN:-auto} GOFLAGS=-mod=mod
src=$(cd "$WORK" && go mod download -json "github.com/sagernet/sing-box@v$SB_VER" | sed -n 's/^[[:space:]]*"Dir": "\(.*\)",$/\1/p')
[ -d "$src" ] || { echo "could not fetch sing-box v$SB_VER" >&2; exit 1; }
cp -r "$src" "$WORK/src"; chmod -R u+w "$WORK/src"
cd "$WORK/src"
LDFLAGS="-X 'github.com/sagernet/sing-box/constant.Version=$SB_VER' $(cat release/LDFLAGS) -s -w -buildid="

for arch in $ARCHES; do
  env=(CGO_ENABLED=0 GOOS=linux)
  case "$arch" in
    amd64)            env+=(GOARCH=amd64) ;;
    arm64)            env+=(GOARCH=arm64) ;;
    armv7)            env+=(GOARCH=arm GOARM=7) ;;
    mipsle-softfloat) env+=(GOARCH=mipsle GOMIPS=softfloat) ;;
    mips-softfloat)   env+=(GOARCH=mips GOMIPS=softfloat) ;;
    *) echo "unknown arch $arch" >&2; exit 1 ;;
  esac
  bin="$OUT/sing-box-$arch"
  env "${env[@]}" go build -trimpath -tags "$TAGS" -ldflags "$LDFLAGS" -o "$bin" ./cmd/sing-box
  if [ -n "$UPX_BIN" ]; then "$UPX_BIN" -q --lzma --best "$bin" >/dev/null; fi
  tar --owner=0 --group=0 --numeric-owner -C "$OUT" -czf "$OUT/sing-box-slim-$SB_VER-linux-$arch.tar.gz" \
    --transform "s|sing-box-$arch|sing-box|" "sing-box-$arch"
  echo "built sing-box-$arch: $(stat -c %s "$bin") bytes"
done
