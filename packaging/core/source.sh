#!/usr/bin/env bash
# Puts the sing-box source with VPN-HUB's "keep" outbound added into a new
# directory. "keep" (clients/mobile-core/keep) watches the line in use by its
# own traffic instead of testing every line all the time.
#
#   packaging/core/source.sh <version> <new dir>
set -euo pipefail

VER=${1:?sing-box version, e.g. 1.14.9}
VER=${VER#v}
DIR=${2:?new directory}
KEEP=$(cd "$(dirname "$0")/../../clients/mobile-core/keep" && pwd)
[ ! -e "$DIR" ] || { echo "$DIR exists" >&2; exit 1; }
mkdir -p "$DIR"
DIR=$(cd "$DIR" && pwd)

# The module from the Go proxy: the same source as the upstream tag.
src=$(cd "$DIR" && GOFLAGS=-mod=mod go mod download -json "github.com/sagernet/sing-box@v$VER" | sed -n 's/^[[:space:]]*"Dir": "\(.*\)",$/\1/p' | sed 's|\\\\|/|g')
[ -d "$src" ] || { echo "could not fetch sing-box v$VER" >&2; exit 1; }
cp -r "$src/." "$DIR/"
chmod -R u+w "$DIR"

mkdir -p "$DIR/protocol/keep"
cp "$KEEP/keep.go" "$DIR/protocol/keep/"
reg="$DIR/include/registry.go"
perl -pi -e 's|^(\s*)"github.com/sagernet/sing-box/protocol/http"|$1"github.com/sagernet/sing-box/protocol/keep"\n$&|; s|^(\s*)group\.RegisterURLTest\(registry\)|$&\n$1keep.Register(registry)|' "$reg"
if [ "$(grep -c 'protocol/keep"\|keep.Register(registry)' "$reg")" != 2 ]; then
  echo "include/registry.go has changed: could not add the keep outbound" >&2
  exit 1
fi
