#!/usr/bin/env bash
# Cross-compiles vpnhub for every Linux/OpenWrt target into
# dist/vpnhub-linux-<arch>.tar.gz (the names install.sh downloads).
#   VERSION=v1.0.0 server/scripts/build-release.sh [arch...]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VERSION="${VERSION:-$(git -C "$ROOT" describe --tags --always 2>/dev/null || echo dev)}"
OUT="$ROOT/dist"
mkdir -p "$OUT"

# name GOARCH GOARM/GOMIPS
TARGETS="
amd64 amd64 -
386 386 -
arm64 arm64 -
armv7 arm 7
armv6 arm 6
armv5 arm 5
mipsle-softfloat mipsle softfloat
mips-softfloat mips softfloat
mips64le mips64le -
mips64 mips64 -
riscv64 riscv64 -
loong64 loong64 -
"

want="$*"
cd "$ROOT/server/hub"
echo "$TARGETS" | while read -r name goarch variant; do
  [ -n "$name" ] || continue
  if [ -n "$want" ] && ! [[ " $want " == *" $name "* ]]; then continue; fi
  env=(CGO_ENABLED=0 GOOS=linux GOARCH="$goarch")
  case "$goarch" in
    arm) env+=(GOARM="$variant") ;;
    mips | mipsle) env+=(GOMIPS="$variant") ;;
  esac
  tmp="$(mktemp -d)"
  env "${env[@]}" go build -trimpath -ldflags "-s -w -X main.version=${VERSION}" -o "$tmp/vpnhub" ./cmd/vpnhub
  tar -C "$tmp" -czf "$OUT/vpnhub-linux-${name}.tar.gz" vpnhub
  rm -rf "$tmp"
  echo "built dist/vpnhub-linux-${name}.tar.gz"
done
