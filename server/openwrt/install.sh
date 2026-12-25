#!/bin/sh
# VPN-HUB server installer for OpenWrt 22.03+ (fw4/nftables; opkg or apk).
#
#   sh -c "$(wget -qO- https://raw.githubusercontent.com/icebays/vpn-hub/main/server/openwrt/install.sh)" -- --host <your-wan-ip-or-ddns>
#
# Options: --host H  --panel-port P  --admin-pass PW  --user NAME
#          --protocols LIST  --uninstall
#          and those of clients/openwrt/install.sh, which installs the files:
#          the client and the server are one package, one of them in use.
#          --package  only set the server up (`vpnhub-client mode server` runs this)
#
# Runs the same vpnhub + sing-box as the Linux/Docker server. The router
# must have a public IPv4 (or IPv6) address or port forwarding from the
# upstream modem for the rotation range.
set -e

REPO="icebays/vpn-hub"
HOST=""
PANEL_PORT=8443
ADMIN_PASS=""
FIRST_USER=""
PROTOCOLS=""
DATA_DIR=/etc/vpnhub
BIN_DIR=/usr/bin
PKG_MODE=0

case " $* " in *" --package "*) PKG_MODE=1 ;; esac
if [ "${1:-}" = --uninstall ]; then
  /etc/init.d/vpnhub stop 2>/dev/null || true
  /etc/init.d/vpnhub disable 2>/dev/null || true
  rm -f /etc/init.d/vpnhub "$BIN_DIR/vpnhub"
  rm -rf /www/luci-static/resources/view/vpnhub /usr/share/luci/menu.d/luci-app-vpnhub.json /usr/share/rpcd/acl.d/luci-app-vpnhub.json /tmp/luci-indexcache* /usr/libexec/vpnhub
  /etc/init.d/rpcd reload 2>/dev/null || true
  nft delete table inet vpnhub 2>/dev/null || true
  for r in vpnhub_ports vpnhub_range vpnhub_panel; do uci -q delete "firewall.$r" || true; done
  uci commit firewall; /etc/init.d/firewall reload
  [ ! -x /usr/bin/vpnhub-client ] || /usr/bin/vpnhub-client mode client || true
  echo "VPN-HUB server removed (data kept in $DATA_DIR, sing-box binary kept)."
  exit 0
fi
if [ "$PKG_MODE" = 1 ]; then
  while [ $# -gt 0 ]; do
    case "$1" in
      --host) HOST=$2; shift 2 ;;
      --panel-port) PANEL_PORT=$2; shift 2 ;;
      --admin-pass) ADMIN_PASS=$2; shift 2 ;;
      --user) FIRST_USER=$2; shift 2 ;;
      --protocols) PROTOCOLS=$2; shift 2 ;;
      --package) shift ;;
      *) echo "unknown option $1"; exit 1 ;;
    esac
  done
fi

[ -f /etc/openwrt_release ] || { echo "this script is for OpenWrt"; exit 1; }

# One package holds the client and the server: its installer puts the files in
# place, then runs this script with --package.
if [ "$PKG_MODE" = 0 ]; then
  SELF_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)
  for f in "$SELF_DIR/../install.sh" "$SELF_DIR/../../clients/openwrt/install.sh"; do
    [ ! -f "$f" ] || exec sh "$f" --server "$@"
  done
  RAW="https://raw.githubusercontent.com/$REPO/main/clients/openwrt/install.sh"
  f=$(mktemp)
  curl -fsSL -o "$f" "$RAW" 2>/dev/null || wget -qO "$f" "$RAW" || { echo "could not download $RAW"; exit 1; }
  exec sh "$f" --server "$@"
fi
command -v nft >/dev/null || { echo "nftables (fw4) is required (OpenWrt 22.03+)"; exit 1; }

if [ ! -f "$DATA_DIR/state.json" ]; then
  if [ -z "$HOST" ]; then
    HOST=$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)
    [ -n "$HOST" ] || { echo "pass --host <public ip or ddns name>"; exit 1; }
  fi
  set -- init --dir "$DATA_DIR" --host "$HOST" --panel-port "$PANEL_PORT" --firewall nft --sing-box "$BIN_DIR/sing-box"
  [ -n "$ADMIN_PASS" ] && set -- "$@" --admin-pass "$ADMIN_PASS"
  [ -n "$PROTOCOLS" ] && set -- "$@" --protocols "$PROTOCOLS"
  "$BIN_DIR/vpnhub" "$@" | tee /tmp/vpnhub-credentials.txt
  mv /tmp/vpnhub-credentials.txt "$DATA_DIR/INITIAL-CREDENTIALS.txt"
  chmod 600 "$DATA_DIR/INITIAL-CREDENTIALS.txt"
fi

echo "==> firewall (fw4) rules"
# fw4 drops WAN input by default. The redirect happens in prerouting, so
# fw4's input chain only sees the internal ports: accept those (vpnhub drops
# any packet that hits them directly) plus the panel. The rotation range
# itself is deliberately NOT opened.
# Ports come from the saved settings, so a re-install over existing data
# opens the same ones.
INTERNAL=$(jsonfilter -i "$DATA_DIR/config.json" -e '@.protocols[@.enabled=true].port' 2>/dev/null | tr '\n' ' ' | sed 's/ $//')
LISTEN=$(jsonfilter -i "$DATA_DIR/config.json" -e '@.panel.listen' 2>/dev/null)
[ -n "${LISTEN##*:}" ] && PANEL_PORT=${LISTEN##*:}
while uci -q delete firewall.vpnhub_ports; do :; done
while uci -q delete firewall.vpnhub_range; do :; done
while uci -q delete firewall.vpnhub_panel; do :; done
uci -q batch <<EOF
set firewall.vpnhub_ports=rule
set firewall.vpnhub_ports.name='Allow-VPNHUB-internal'
set firewall.vpnhub_ports.src='wan'
set firewall.vpnhub_ports.proto='tcp udp'
set firewall.vpnhub_ports.dest_port='$INTERNAL'
set firewall.vpnhub_ports.target='ACCEPT'
set firewall.vpnhub_panel=rule
set firewall.vpnhub_panel.name='Allow-VPNHUB-panel'
set firewall.vpnhub_panel.src='wan'
set firewall.vpnhub_panel.proto='tcp'
set firewall.vpnhub_panel.dest_port='$PANEL_PORT'
set firewall.vpnhub_panel.target='ACCEPT'
commit firewall
EOF
/etc/init.d/firewall reload >/dev/null 2>&1 || true

echo "==> procd service"
/etc/init.d/vpnhub enable
/etc/init.d/vpnhub restart
sleep 3

if [ -n "$FIRST_USER" ]; then
  "$BIN_DIR/vpnhub" user add "$FIRST_USER" --dir "$DATA_DIR" || true
fi

echo
echo "VPN-HUB is running on OpenWrt."
grep -E "Admin panel|Username|Password" "$DATA_DIR/INITIAL-CREDENTIALS.txt" 2>/dev/null || echo "Existing data kept: the admin panel and password are unchanged (reset with: vpnhub passwd <new> --dir $DATA_DIR)."
echo "Manage users: LuCI → Services → VPN-HUB, the web panel, or: vpnhub user add <name> --dir $DATA_DIR"
