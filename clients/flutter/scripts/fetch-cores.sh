#!/usr/bin/env bash
# Builds the sing-box core (and hev-socks5-tunnel for Android) into the
# places the Flutter app expects them. Needs Go. The core is upstream's
# source plus the "keep" outbound (packaging/core/source.sh), which the
# app's profiles use: an upstream binary does not run them.
#
#   scripts/fetch-cores.sh android   # needs ANDROID_NDK_HOME
#   scripts/fetch-cores.sh macos     # universal binary -> macos/Runner/core/sing-box
#   scripts/fetch-cores.sh windows   # -> windows/core/sing-box.exe
#   scripts/fetch-cores.sh linux     # -> linux/core/sing-box
#
# Env: SING_BOX_VERSION (default below), HEV_VERSION (git tag of hev-socks5-tunnel).
set -euo pipefail

SING_BOX_VERSION="${SING_BOX_VERSION:-1.14.9}"
HEV_VERSION="${HEV_VERSION:-2.21.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

TAGS="with_gvisor,with_quic,with_wireguard,with_utls,with_clash_api,with_openvpn,badlinkname,tfogo_checklinkname0"
export GOTOOLCHAIN="${GOTOOLCHAIN:-auto}" GOFLAGS=-mod=mod

core() { # <os> <arch> <dest file>; CC and CGO_ENABLED from the caller
  [ -d "$TMP/core" ] || "$ROOT/../../packaging/core/source.sh" "$SING_BOX_VERSION" "$TMP/core"
  echo "==> sing-box ${SING_BOX_VERSION} $1/$2"
  mkdir -p "$(dirname "$3")"
  (
    cd "$TMP/core"
    GOOS=$1 GOARCH=$2 go build -trimpath -tags "$TAGS" \
      -ldflags "-X 'github.com/sagernet/sing-box/constant.Version=${SING_BOX_VERSION}' $(cat release/LDFLAGS) -s -w -buildid=" \
      -o "$TMP/core-$1-$2" ./cmd/sing-box
  )
  install -m 0755 "$TMP/core-$1-$2" "$3"
}

android() {
  local jni="$ROOT/android/app/src/main/jniLibs"
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
  local ndk_build="$ndk/ndk-build"
  [ -x "$ndk_build" ] || { echo "ndk-build not found; set ANDROID_NDK_HOME" >&2; exit 1; }
  local cc
  cc=$(echo "$ndk"/toolchains/llvm/prebuilt/*/bin)
  CGO_ENABLED=1 CC="$cc/aarch64-linux-android24-clang" core android arm64 "$jni/arm64-v8a/libsingbox.so"
  CGO_ENABLED=1 CC="$cc/x86_64-linux-android24-clang" core android amd64 "$jni/x86_64/libsingbox.so"

  echo "==> hev-socks5-tunnel ${HEV_VERSION}"
  git clone -q --depth 1 --branch "$HEV_VERSION" --recursive --shallow-submodules \
    https://github.com/heiher/hev-socks5-tunnel "$TMP/hev/jni"
  (
    cd "$TMP/hev"
    # Register the JNI natives for com.vpnhub.vpnhub.TProxyService.
    "$ndk_build" -s \
      NDK_PROJECT_PATH=. APP_BUILD_SCRIPT=jni/Android.mk NDK_APPLICATION_MK=jni/Application.mk \
      APP_ABI="arm64-v8a x86_64" APP_PLATFORM=android-24 \
      APP_CFLAGS="-O3 -DPKGNAME=com/vpnhub/vpnhub -DCLSNAME=TProxyService" \
      -j"$(nproc 2>/dev/null || echo 4)"
  )
  for abi in arm64-v8a x86_64; do
    install -m 0644 "$TMP/hev/libs/$abi/libhev-socks5-tunnel.so" "$jni/$abi/"
  done
  ls -l "$jni"/*
}

macos() {
  local out="$ROOT/macos/Runner/core/sing-box"
  CGO_ENABLED=1 core darwin arm64 "$TMP/sb-arm64"
  CGO_ENABLED=1 core darwin amd64 "$TMP/sb-amd64"
  mkdir -p "$(dirname "$out")"
  if command -v lipo >/dev/null; then
    lipo -create "$TMP/sb-arm64" "$TMP/sb-amd64" -output "$out"
  else
    install -m 0755 "$TMP/sb-arm64" "$out"
  fi
  chmod 0755 "$out"
  ls -l "$out"
}

windows() {
  # Wintun, which TUN mode needs, is inside the core.
  CGO_ENABLED=0 core windows amd64 "$ROOT/windows/core/sing-box.exe"
  ls -l "$ROOT/windows/core"
}

linux() {
  local arch
  case "$(uname -m)" in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; *) arch="$(uname -m)" ;; esac
  CGO_ENABLED=0 core linux "$arch" "$ROOT/linux/core/sing-box"
}

case "${1:-}" in
  android | macos | windows | linux) "$1" ;;
  *) echo "usage: $0 android|macos|windows|linux" >&2; exit 2 ;;
esac
