package web

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net/http"
	"strings"

	"github.com/icebays/vpn-hub/server/hub/internal/core"
)

// VPN-HUB for a router that cannot reach GitHub: one command, and all of it
// comes through the user's own hub (appdownload.go).

// The script is the same as long as the user's link is, so that the command
// can name its checksum: that is what makes it safe to fetch from a hub
// whose certificate OpenWrt does not know.
const routerScript = `#!/bin/sh
# VPN-HUB for OpenWrt, downloaded through the hub of this subscription.
set -e
HUB=@HUB@
PIN=@PIN@
LINK=@LINK@
[ -f /etc/openwrt_release ] || { echo "這個指令要在 OpenWrt 路由器上執行"; exit 1; }
. /etc/openwrt_release
case "$DISTRIB_ARCH" in
  x86_64) ARCH=amd64 ;; aarch64*) ARCH=arm64 ;;
  arm_cortex-a5*|arm_cortex-a7*|arm_cortex-a8*|arm_cortex-a9*|arm_cortex-a15*|arm_cortex-a17*) ARCH=armv7 ;;
  mipsel_*) ARCH=mipsle-softfloat ;; mips_*) ARCH=mips-softfloat ;;
  *) echo "這部路由器的 CPU（$DISTRIB_ARCH）沒有現成的安裝包"; exit 1 ;;
esac
if ! command -v curl >/dev/null 2>&1; then
  echo "==> curl"
  if command -v apk >/dev/null 2>&1; then apk update && apk add curl ca-bundle
  else opkg update && opkg install curl ca-bundle; fi >/dev/null 2>&1 || true
  command -v curl >/dev/null 2>&1 || { echo "安裝不到 curl，請檢查路由器的網絡"; exit 1; }
fi
get() { # <path> <file>
  if [ -n "$PIN" ]; then curl -fsSL -k --pinnedpubkey "sha256//$PIN" --retry 3 --connect-timeout 20 --speed-limit 500 --speed-time 60 -o "$2" "$HUB/get/$1"
  else curl -fsSL --retry 3 --connect-timeout 20 --speed-limit 500 --speed-time 60 -o "$2" "$HUB/get/$1"; fi
}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
get latest "$T/version" || { echo "連不上主機"; exit 1; }
V=$(cat "$T/version") N=VPN-HUB-OpenWrt-$ARCH
echo "==> $N $V"
get "SHA256SUMS?v=$V" "$T/sums" && get "$N.tar.gz?v=$V" "$T/b.tgz" || { echo "下載不到安裝包，請稍後再試"; exit 1; }
WANT=$(awk -v f="$N.tar.gz" '$2 == f || $2 == "*" f {print $1}' "$T/sums")
[ -n "$WANT" ] && [ "$WANT" = "$(sha256sum "$T/b.tgz" | cut -d' ' -f1)" ] || { echo "檔案校驗不符"; exit 1; }
tar -xzf "$T/b.tgz" -C "$T"
rm -f "$T/b.tgz"
[ -f "$T/$N/VERSION" ] || echo "$V" > "$T/$N/VERSION"
sh "$T/$N/install.sh" "$@" "$LINK"
`

func shQuote(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

// routerInstall is the user's script and the command that runs it; empty
// without HTTPS, where anyone on the way could change what a router runs.
func routerInstall(set core.Settings, st *core.State, u *core.User) (script, command string) {
	sub := BaseURL(set) + "/s/" + u.Token
	if !strings.HasPrefix(sub, "https://") {
		return "", ""
	}
	fp, pin := linkPin(set, st)
	script = strings.NewReplacer("@HUB@", shQuote(sub), "@PIN@", shQuote(pin), "@LINK@", shQuote(AppImportLink(set, st, sub))).Replace(routerScript)
	at := shQuote(sub + "/router.sh")
	if fp == "" {
		return script, "wget -O /tmp/vpnhub.sh " + at + " && sh /tmp/vpnhub.sh"
	}
	sum := sha256.Sum256([]byte(script))
	return script, "wget --no-check-certificate -O /tmp/vpnhub.sh " + at +
		" && echo '" + hex.EncodeToString(sum[:]) + "  /tmp/vpnhub.sh' | sha256sum -c && sh /tmp/vpnhub.sh"
}

func routerCommand(set core.Settings, st *core.State, u *core.User) string {
	_, c := routerInstall(set, st, u)
	return c
}

func (s *Server) handleRouterScript(w http.ResponseWriter, r *http.Request) {
	u, ok := s.userByToken(w, r)
	if !ok {
		return
	}
	var script string
	s.Hub.Store.Read(func(set *core.Settings, st *core.State) { script, _ = routerInstall(*set, st, u) })
	if script == "" || s.Updater == nil {
		writeErr(w, http.StatusNotFound, errors.New("主機要先開啟 HTTPS"))
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	_, _ = w.Write([]byte(script))
}
