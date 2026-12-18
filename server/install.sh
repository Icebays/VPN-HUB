#!/usr/bin/env bash
# VPN-HUB one-click installer for Linux servers (Debian/Ubuntu/CentOS/Rocky/Alma/Fedora/Arch/Alpine).
#
#   bash <(curl -fsSL https://raw.githubusercontent.com/icebays/vpn-hub/main/server/install.sh)
#
# Options (all optional):
#   --host <ip|domain>      public address clients use (auto-detected)
#   --panel-port <port>     admin panel / subscription port (default 8443)
#   --admin-pass <pw>       admin password (random if omitted)
#   --user <name>           create a first VPN user
#   --protocols <list>      e.g. vless-reality,hysteria2 (default: all)
#   --firewall <backend>    auto | nft | iptables | none
#   --domain <domain>       use Let's Encrypt for the panel (needs port 80)
#   --version <tag>         VPN-HUB release tag (default: latest)
#   --sing-box <version>    sing-box version (default: 1.14.9)
#   --from-source           build vpnhub from this repository with Go instead of downloading
#   --no-bbr                do not enable BBR congestion control
#   --uninstall             remove VPN-HUB (keeps /etc/vpnhub unless --purge)
set -euo pipefail

REPO="icebays/vpn-hub"
SING_BOX_VERSION="1.14.9"
VERSION="latest"
HOST=""
PANEL_PORT=8443
ADMIN_PASS=""
FIRST_USER=""
PROTOCOLS=""
FIREWALL="auto"
DOMAIN=""
FROM_SOURCE=0
BBR=1
UNINSTALL=0
PURGE=0
DATA_DIR=/etc/vpnhub
BIN_DIR=/usr/local/bin

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }
info()  { printf '\033[36m==>\033[0m %s\n' "$*"; }
die()   { red "error: $*"; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST=$2; shift 2 ;;
    --panel-port) PANEL_PORT=$2; shift 2 ;;
    --admin-pass) ADMIN_PASS=$2; shift 2 ;;
    --user) FIRST_USER=$2; shift 2 ;;
    --protocols) PROTOCOLS=$2; shift 2 ;;
    --firewall) FIREWALL=$2; shift 2 ;;
    --domain) DOMAIN=$2; shift 2 ;;
    --version) VERSION=$2; shift 2 ;;
    --sing-box) SING_BOX_VERSION=${2#v}; shift 2 ;;
    --from-source) FROM_SOURCE=1; shift ;;
    --no-bbr) BBR=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --purge) PURGE=1; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
done

[ "$(id -u)" = 0 ] || die "please run as root"

if [ $UNINSTALL = 1 ]; then
  info "Uninstalling VPN-HUB"
  systemctl disable --now vpnhub 2>/dev/null || true
  rm -f /etc/systemd/system/vpnhub.service
  systemctl daemon-reload 2>/dev/null || true
  nft delete table inet vpnhub 2>/dev/null || true
  for t in iptables ip6tables; do
    $t -t nat -D PREROUTING -j VPNHUB-PRE 2>/dev/null || true
    $t -D INPUT -j VPNHUB-IN 2>/dev/null || true
    $t -t nat -F VPNHUB-PRE 2>/dev/null || true; $t -t nat -X VPNHUB-PRE 2>/dev/null || true
    $t -F VPNHUB-IN 2>/dev/null || true; $t -X VPNHUB-IN 2>/dev/null || true
  done
  rm -f "$BIN_DIR/vpnhub" "$BIN_DIR/sing-box"
  [ $PURGE = 1 ] && rm -rf "$DATA_DIR"
  green "VPN-HUB removed."
  exit 0
fi

# ---- detect platform ----
case "$(uname -m)" in
  x86_64|amd64) ARCH=amd64 ;;
  aarch64|arm64) ARCH=arm64 ;;
  armv7*|armv8l) ARCH=armv7 ;;
  armv6*) ARCH=armv6 ;;
  i386|i686) ARCH=386 ;;
  riscv64) ARCH=riscv64 ;;
  *) die "unsupported architecture $(uname -m)" ;;
esac

PM=""
for p in apt-get dnf yum pacman apk zypper; do command -v $p >/dev/null && { PM=$p; break; }; done

pkg_install() {
  case "$PM" in
    apt-get) DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" ;;
    dnf|yum) $PM install -y -q "$@" ;;
    pacman) pacman -Sy --noconfirm --needed "$@" ;;
    apk) apk add --no-cache "$@" ;;
    zypper) zypper -n install "$@" ;;
    *) red "cannot install $* automatically; please install it yourself" ;;
  esac
}

info "Installing dependencies"
need=()
command -v curl >/dev/null || need+=(curl)
command -v tar >/dev/null || need+=(tar)
if [ "$FIREWALL" != none ] && ! command -v nft >/dev/null && ! command -v iptables >/dev/null; then need+=(nftables); fi
[ ${#need[@]} -gt 0 ] && pkg_install "${need[@]}"
command -v systemctl >/dev/null || die "systemd is required (on Alpine use the Docker image instead)"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Release files: each version's VPN-HUB-Server-Linux-<CPU>.tar.gz is in the
# "files-<tag>" release beside it (the release itself only has the apps).
# Releases before v3.0.1 had vpnhub-linux-<CPU>.tar.gz in the release itself.
release_file() { # <name> <output file> [name in releases before v3.0.1]
  if [ -z "${RELEASE_TAG:-}" ]; then
    RELEASE_TAG=$VERSION
    if [ "$RELEASE_TAG" = latest ]; then
      RELEASE_TAG=$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest") || return 1
      RELEASE_TAG=${RELEASE_TAG##*/}
    fi
  fi
  curl -fsL --retry 3 -o "$2" "https://github.com/$REPO/releases/download/files-$RELEASE_TAG/$1" ||
    curl -fsL --retry 3 -o "$2" "https://github.com/$REPO/releases/download/$RELEASE_TAG/${3:-$1}"
}

# ---- sing-box ----
info "Installing sing-box $SING_BOX_VERSION ($ARCH)"
# The -musl builds are static (the plain amd64/arm64 ones need glibc); not
# every CPU has one, so fall back to the plain build.
SB_ARCH=""
for v in "$ARCH-musl" "$ARCH"; do
  SB_URL="https://github.com/SagerNet/sing-box/releases/download/v${SING_BOX_VERSION}/sing-box-${SING_BOX_VERSION}-linux-${v}.tar.gz"
  if curl -fsL --retry 3 -o "$TMP/sb.tgz" "$SB_URL"; then SB_ARCH=$v; break; fi
done
[ -n "$SB_ARCH" ] || die "could not download sing-box $SING_BOX_VERSION for $ARCH"
tar -xzf "$TMP/sb.tgz" -C "$TMP"
install -m 755 "$TMP/sing-box-${SING_BOX_VERSION}-linux-${SB_ARCH}/sing-box" "$BIN_DIR/sing-box"
"$BIN_DIR/sing-box" version | head -1

# ---- vpnhub ----
if [ $FROM_SOURCE = 1 ]; then
  info "Building vpnhub from source"
  command -v go >/dev/null || die "--from-source needs Go 1.26+ (https://go.dev/dl/)"
  SRC=$(cd "$(dirname "$0")/hub" 2>/dev/null && pwd) || die "run --from-source from a checkout of the repository"
  (cd "$SRC" && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -X main.version=source" -o "$TMP/vpnhub" ./cmd/vpnhub)
else
  info "Downloading vpnhub ($ARCH)"
  release_file "VPN-HUB-Server-Linux-$ARCH.tar.gz" "$TMP/vpnhub.tgz" "vpnhub-linux-$ARCH.tar.gz" ||
    die "could not download VPN-HUB-Server-Linux-$ARCH.tar.gz ($VERSION) from github.com/$REPO (no release yet? use --from-source)"
  tar -xzf "$TMP/vpnhub.tgz" -C "$TMP"
fi
install -m 755 "$TMP/vpnhub" "$BIN_DIR/vpnhub"

# ---- kernel tuning ----
if [ $BBR = 1 ] && [ -w /etc/sysctl.d ]; then
  info "Enabling BBR + larger UDP buffers"
  cat > /etc/sysctl.d/99-vpnhub.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.core.rmem_max = 16777216
net.core.wmem_max = 16777216
net.ipv4.tcp_fastopen = 3
EOF
  sysctl -q -p /etc/sysctl.d/99-vpnhub.conf 2>/dev/null || true
fi

# ---- initialise ----
if [ ! -f "$DATA_DIR/state.json" ]; then
  if [ -z "$HOST" ]; then
    HOST=$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || curl -4fsS --max-time 5 https://ifconfig.me 2>/dev/null || true)
    [ -n "$HOST" ] || die "could not detect the public IP, pass --host"
  fi
  info "Initialising $DATA_DIR (host $HOST)"
  args=(init --dir "$DATA_DIR" --host "$HOST" --panel-port "$PANEL_PORT" --firewall "$FIREWALL" --sing-box "$BIN_DIR/sing-box")
  [ -n "$ADMIN_PASS" ] && args+=(--admin-pass "$ADMIN_PASS")
  [ -n "$PROTOCOLS" ] && args+=(--protocols "$PROTOCOLS")
  [ -n "$DOMAIN" ] && args+=(--panel-tls acme --domain "$DOMAIN")
  "$BIN_DIR/vpnhub" "${args[@]}" | tee "$DATA_DIR.credentials.txt"
  mv "$DATA_DIR.credentials.txt" "$DATA_DIR/INITIAL-CREDENTIALS.txt"
  chmod 600 "$DATA_DIR/INITIAL-CREDENTIALS.txt"
else
  info "Existing installation in $DATA_DIR kept"
fi

# ---- host firewall (ufw / firewalld) ----
open_ports() {
  local ports
  ports=$(sed -n 's/^  [a-z0-9-]* *\(tcp+udp\|tcp\|udp\)\/\([0-9]*\)$/\1 \2/p' "$DATA_DIR/INITIAL-CREDENTIALS.txt" 2>/dev/null || true)
  if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
    info "Opening ports in ufw"
    ufw allow "$PANEL_PORT/tcp" >/dev/null
    while read -r l4 port; do
      [ -z "$port" ] && continue
      case $l4 in tcp+udp) ufw allow "$port" >/dev/null ;; *) ufw allow "$port/$l4" >/dev/null ;; esac
    done <<< "$ports"
  fi
  if command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    info "Opening ports in firewalld"
    firewall-cmd -q --permanent --add-port="$PANEL_PORT/tcp"
    while read -r l4 port; do
      [ -z "$port" ] && continue
      case $l4 in
        tcp+udp) firewall-cmd -q --permanent --add-port="$port/tcp"; firewall-cmd -q --permanent --add-port="$port/udp" ;;
        *) firewall-cmd -q --permanent --add-port="$port/$l4" ;;
      esac
    done <<< "$ports"
    firewall-cmd -q --reload
  fi
}
open_ports
cat <<EOF

Note: internal ports are only reachable through the rotating public ports
(direct hits are dropped). If your cloud provider has a security group,
allow TCP+UDP $(jq -r '"\(.rotation.port_min)-\(.rotation.port_max)"' "$DATA_DIR/config.json" 2>/dev/null || echo 20000-60000) and TCP $PANEL_PORT there.
EOF

# ---- systemd ----
info "Installing systemd service"
cat > /etc/systemd/system/vpnhub.service <<EOF
[Unit]
Description=VPN-HUB control plane (sing-box + port rotation)
After=network-online.target nss-lookup.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$BIN_DIR/vpnhub serve --dir $DATA_DIR
Restart=always
RestartSec=3
LimitNOFILE=1048576
Environment=VPNHUB_DIR=$DATA_DIR

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable vpnhub >/dev/null 2>&1
systemctl restart vpnhub
sleep 2
systemctl is-active --quiet vpnhub || { journalctl -u vpnhub -n 30 --no-pager; die "vpnhub failed to start"; }

if [ -n "$FIRST_USER" ]; then
  info "Creating user $FIRST_USER"
  "$BIN_DIR/vpnhub" user add "$FIRST_USER" --dir "$DATA_DIR" || true
fi

echo
green "VPN-HUB is running."
grep -E "Admin panel|Username|Password|Panel cert" "$DATA_DIR/INITIAL-CREDENTIALS.txt" 2>/dev/null || true
cat <<EOF

Useful commands:
  vpnhub status                 show protocols and current public ports
  vpnhub user add <name>        add a user and print the subscription links
  vpnhub user show <name>       print a user's links again
  vpnhub rotate                 rotate all public ports now
  journalctl -u vpnhub -f       follow logs
EOF
