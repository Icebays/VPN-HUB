#!/usr/bin/env bash
# Downloads the sing-box core (and builds hev-socks5-tunnel for Android)
# into the places the Flutter app expects them.
#
#   scripts/fetch-cores.sh android   # needs ANDROID_NDK_HOME (ndk-build)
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

base="https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}"

fetch_tar() { # <asset-suffix> <dest-file>
  local name="sing-box-${SING_BOX_VERSION}-$1"
  echo "==> ${name}.tar.gz"
  curl -fsSL "${base}/${name}.tar.gz" -o "$TMP/$1.tgz"
  mkdir -p "$TMP/$1"
  tar -xzf "$TMP/$1.tgz" -C "$TMP/$1"
  mkdir -p "$(dirname "$2")"
  install -m 0755 "$TMP/$1/${name}/sing-box" "$2"
}

android() {
  local jni="$ROOT/android/app/src/main/jniLibs"
  # Official releases ship arm64 and amd64 Android builds.
  fetch_tar android-arm64 "$jni/arm64-v8a/libsingbox.so"
  fetch_tar android-amd64 "$jni/x86_64/libsingbox.so"

  local ndk_build="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}/ndk-build"
  [ -x "$ndk_build" ] || { echo "ndk-build not found; set ANDROID_NDK_HOME" >&2; exit 1; }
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
  fetch_tar darwin-arm64 "$TMP/sb-arm64"
  fetch_tar darwin-amd64 "$TMP/sb-amd64"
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
  local name="sing-box-${SING_BOX_VERSION}-windows-amd64"
  echo "==> ${name}.zip"
  curl -fsSL "${base}/${name}.zip" -o "$TMP/w.zip"
  # Git Bash on Windows has no unzip; the GitHub runners have 7-Zip.
  if command -v unzip >/dev/null; then (cd "$TMP" && unzip -q w.zip)
  elif command -v 7z >/dev/null; then (cd "$TMP" && 7z x -y w.zip >/dev/null)
  else powershell.exe -NoProfile -Command "Expand-Archive -Force -Path '$(cygpath -w "$TMP/w.zip")' -DestinationPath '$(cygpath -w "$TMP")'"; fi
  mkdir -p "$ROOT/windows/core"
  cp "$TMP/${name}/sing-box.exe" "$ROOT/windows/core/"
  # Wintun is needed for TUN mode on Windows.
  if [ -f "$TMP/${name}/libcronet.dll" ]; then cp "$TMP/${name}/libcronet.dll" "$ROOT/windows/core/"; fi
  ls -l "$ROOT/windows/core"
}

linux() {
  local arch
  case "$(uname -m)" in x86_64) arch=amd64 ;; aarch64) arch=arm64 ;; *) arch="$(uname -m)" ;; esac
  fetch_tar "linux-${arch}" "$ROOT/linux/core/sing-box"
}

case "${1:-}" in
  android | macos | windows | linux) "$1" ;;
  *) echo "usage: $0 android|macos|windows|linux" >&2; exit 2 ;;
esac
