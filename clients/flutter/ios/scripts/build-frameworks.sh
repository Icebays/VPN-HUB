#!/usr/bin/env bash
# Builds the two static frameworks the PacketTunnel extension links (macOS + Xcode):
#   ios/Frameworks/Vpnhubcore.xcframework       sing-box (clients/mobile-core, gomobile)
#   ios/Frameworks/HevSocks5Tunnel.xcframework  hev-socks5-tunnel (utun <-> SOCKS)
# PLATFORM=macos: for the Mac app instead of the iPhone's.
set -euo pipefail

HEV_VERSION="${HEV_VERSION:-2.21.0}"
IOS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CORE_DIR="$(cd "$IOS_DIR/../../mobile-core" && pwd)"
OUT="$IOS_DIR/Frameworks"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

case "${PLATFORM:-ios}" in
  ios) TARGET=(-target ios,iossimulator -iosversion 15.0) ;;
  macos) TARGET=(-target macos); export MACOSX_DEPLOYMENT_TARGET=13.0 ;;
  *) echo "PLATFORM: ios or macos" >&2; exit 1 ;;
esac

TAGS="with_gvisor,with_quic,with_wireguard,with_utls,with_clash_api,with_openvpn,badlinkname,tfogo_checklinkname0"

echo "==> Vpnhubcore.xcframework"
export PATH="$(go env GOPATH)/bin:$PATH"
go install golang.org/x/mobile/cmd/gomobile@latest
go install golang.org/x/mobile/cmd/gobind@latest
gomobile init
(
  cd "$CORE_DIR"
  rm -rf "$OUT/Vpnhubcore.xcframework"
  gomobile bind -v "${TARGET[@]}" -tags "$TAGS" \
    -ldflags "-s -w -checklinkname=0" -trimpath \
    -o "$OUT/Vpnhubcore.xcframework" .
)

echo "==> HevSocks5Tunnel.xcframework ${HEV_VERSION}"
git clone -q --depth 1 --branch "$HEV_VERSION" --recursive --shallow-submodules \
  https://github.com/heiher/hev-socks5-tunnel "$TMP/hev"
(
  cd "$TMP/hev"
  ./build-apple.sh
)
rm -rf "$OUT/HevSocks5Tunnel.xcframework"
cp -R "$TMP/hev/HevSocks5Tunnel.xcframework" "$OUT/"
ls "$OUT"
