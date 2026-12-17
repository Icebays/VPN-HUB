#!/bin/sh
# First start: initialise /etc/vpnhub from environment variables, then serve.
set -e
DIR=${VPNHUB_DIR:-/etc/vpnhub}

if [ "$1" = "serve" ] && [ ! -f "$DIR/state.json" ]; then
  HOST=${VPNHUB_HOST:-}
  if [ -z "$HOST" ]; then
    HOST=$(curl -4fsS --max-time 5 https://api.ipify.org 2>/dev/null || curl -4fsS --max-time 5 https://ifconfig.me 2>/dev/null || true)
  fi
  if [ -z "$HOST" ]; then
    echo "VPNHUB_HOST is not set and the public IP could not be detected." >&2
    exit 1
  fi
  set -- init --dir "$DIR" --host "$HOST" \
    --panel-port "${VPNHUB_PANEL_PORT:-8443}" \
    --panel-tls "${VPNHUB_PANEL_TLS:-self-signed}" \
    --firewall "${VPNHUB_FIREWALL:-auto}" \
    --sing-box /usr/local/bin/sing-box
  [ -n "${VPNHUB_ADMIN_PASS:-}" ] && set -- "$@" --admin-pass "$VPNHUB_ADMIN_PASS"
  [ -n "${VPNHUB_DOMAIN:-}" ] && set -- "$@" --domain "$VPNHUB_DOMAIN"
  [ -n "${VPNHUB_PROTOCOLS:-}" ] && set -- "$@" --protocols "$VPNHUB_PROTOCOLS"
  vpnhub "$@" | tee "$DIR/INITIAL-CREDENTIALS.txt"
  chmod 600 "$DIR/INITIAL-CREDENTIALS.txt"
  if [ -n "${VPNHUB_FIRST_USER:-}" ]; then
    (sleep 3 && vpnhub user add "$VPNHUB_FIRST_USER" >> "$DIR/INITIAL-CREDENTIALS.txt" 2>&1) &
  fi
  exec vpnhub serve --dir "$DIR"
fi

exec vpnhub "$@"
