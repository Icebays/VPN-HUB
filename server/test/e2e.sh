#!/usr/bin/env bash
# End-to-end test of VPN-HUB in two network namespaces.
#
#   [cli netns] 10.200.0.2  <--veth-->  10.200.0.1 [srv netns]
#                                        93.184.216.34  test web server ("internet")
#                                        93.184.216.35  TLS 1.3 site (Reality handshake target)
#
# It runs vpnhub + sing-box in the server namespace with nftables port
# rotation, fetches the client subscription from the client namespace and
# sends HTTP traffic through every protocol, before and after a rotation.
#
# Requirements: root, iproute2, nft, python3, curl, jq, openssl.
# Usage: sudo SING_BOX=/path/to/sing-box VPNHUB=/path/to/vpnhub server/test/e2e.sh
set -euo pipefail

SING_BOX=${SING_BOX:-sing-box}
VPNHUB=${VPNHUB:-vpnhub}
FIREWALL=${FIREWALL:-nft}
WORK=$(mktemp -d /tmp/vpnhub-e2e.XXXXXX)
SRV=vh-srv-$$
CLI=vh-cli-$$
PIDS=()
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY all_proxy NO_PROXY no_proxy

PASS=0
FAIL=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS+1)); }
bad()  { echo "  [FAIL] $*"; FAIL=$((FAIL+1)); }

cleanup() {
  for p in "${PIDS[@]:-}"; do kill "$p" 2>/dev/null || true; done
  # Let killed processes exit before deleting files they may still write.
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && wait "$p" 2>/dev/null || true; done
  sleep 0.5
  ip netns del "$SRV" 2>/dev/null || true
  ip netns del "$CLI" 2>/dev/null || true
  if [ "${KEEP:-0}" = 1 ]; then echo "work dir kept: $WORK"; else rm -rf "$WORK" 2>/dev/null || true; fi
}
trap cleanup EXIT

S() { ip netns exec "$SRV" "$@"; }
C() { ip netns exec "$CLI" "$@"; }

echo "== network namespaces"
ip netns add "$SRV"
ip netns add "$CLI"
ip link add vh0-$$ type veth peer name vh1-$$
ip link set vh0-$$ netns "$SRV"
ip link set vh1-$$ netns "$CLI"
S ip addr add 10.200.0.1/24 dev vh0-$$
C ip addr add 10.200.0.2/24 dev vh1-$$
S ip link set vh0-$$ up; S ip link set lo up
S ip route add default via 10.200.0.2
C ip link set vh1-$$ up; C ip link set lo up
S ip addr add 93.184.216.34/32 dev lo
S ip addr add 93.184.216.35/32 dev lo

echo "== test web server + TLS 1.3 handshake target"
mkdir -p "$WORK/www"
echo "hello-from-the-internet" > "$WORK/www/index.html"
S python3 -m http.server 80 --bind 93.184.216.34 --directory "$WORK/www" >/dev/null 2>&1 &
PIDS+=($!)
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3 \
  -subj "/CN=www.example.com" -addext "subjectAltName=DNS:www.example.com" \
  -keyout "$WORK/site.key" -out "$WORK/site.crt" >/dev/null 2>&1
cat > "$WORK/tls_site.py" <<'EOF'
import http.server, ssl, sys
srv = http.server.HTTPServer(("93.184.216.35", 443), http.server.SimpleHTTPRequestHandler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.minimum_version = ssl.TLSVersion.TLSv1_3
ctx.set_alpn_protocols(["h2", "http/1.1"])
ctx.load_cert_chain(sys.argv[1], sys.argv[2])
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
EOF
S python3 "$WORK/tls_site.py" "$WORK/site.crt" "$WORK/site.key" >/dev/null 2>&1 &
PIDS+=($!)

echo "== vpnhub init"
DATA="$WORK/data"
"$VPNHUB" init --dir "$DATA" --host 10.200.0.1 --panel-port 8443 --panel-tls off \
  --admin-pass e2e-password --firewall "$FIREWALL" --sing-box "$SING_BOX" > "$WORK/init.txt"
# Point Reality at the local TLS 1.3 site and allow the test "internet".
jq '.protocols.vless_reality.server_name="www.example.com"
  | .protocols.vless_reality.handshake_server="93.184.216.35"
  | .sing_box.log_level="error" | .rotation.min_rotate_gap="0s"' "$DATA/config.json" > "$DATA/c.tmp" && mv "$DATA/c.tmp" "$DATA/config.json"

echo "== vpnhub serve"
S env VPNHUB_DIR="$DATA" "$VPNHUB" serve > "$WORK/serve.log" 2>&1 &
PIDS+=($!)
for i in $(seq 1 50); do [ -S "$DATA/control.sock" ] && break; sleep 0.2; done
sleep 1
S env VPNHUB_DIR="$DATA" "$VPNHUB" user add alice --note e2e > "$WORK/alice.txt"
sleep 1
TOKEN=$(jq -r '.users[] | select(.name=="alice") | .token' "$DATA/state.json")
BASE="http://10.200.0.1:8443/s/$TOKEN"

# Direct access to the test site must be impossible without the VPN:
# the client namespace has no route to 93.184.216.0/24.
if C curl -s -m 2 http://93.184.216.34/ >/dev/null 2>&1; then bad "client can reach the test site directly"; else ok "client has no direct route to the test site"; fi

# run_client <tag-or-final> <config>: start a sing-box client using one node
check_nodes() {
  local label=$1
  C curl -sf -m 10 "$BASE?format=singbox&mode=socks&bypass=0&port=2080" -o "$WORK/client.json"
  local tags
  mapfile -t tags < <(jq -r '(.outbounds[] | select(.type!="selector" and .type!="urltest" and .type!="direct") | .tag), (.endpoints[]?.tag)' "$WORK/client.json")
  for tag in "${tags[@]}"; do
    jq --arg t "$tag" '.route.final=$t | .dns.servers[0].detour=$t
      | .log.level="error"' "$WORK/client.json" > "$WORK/one.json"
    C "$SING_BOX" run -c "$WORK/one.json" -D "$WORK" > "$WORK/client-run.log" 2>&1 &
    local pid=$!
    local got=""
    for i in $(seq 1 30); do
      got=$(C curl -s -m 3 --socks5-hostname 127.0.0.1:2080 http://93.184.216.34/ 2>/dev/null || true)
      [ "$got" = "hello-from-the-internet" ] && break
      sleep 0.5
    done
    kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true
    if [ "$got" = "hello-from-the-internet" ]; then ok "$label: $tag"; else bad "$label: $tag"; sed 's/^/      /' "$WORK/client-run.log" | tail -5; fi
  done
}

echo "== traffic through every protocol (initial ports)"
check_nodes "initial"

echo "== other subscription formats"
# Capture first: `cmd | grep -q` can SIGPIPE the writer, which pipefail
# reports as a failure.
fetch() { C curl -sf -m 5 "$1" || true; }
grep -q "reality-opts" <<<"$(fetch "$BASE?format=clash")" && ok "clash yaml" || bad "clash yaml"
grep -q '^vless://' <<<"$(fetch "$BASE" | base64 -d 2>/dev/null || true)" && ok "v2ray base64 links" || bad "v2ray base64 links"
grep -q '^\[Peer\]' <<<"$(fetch "$BASE/wireguard.conf")" && ok "wireguard.conf" || bad "wireguard.conf"
grep -q '<tls-crypt>' <<<"$(fetch "$BASE/openvpn.ovpn")" && ok "openvpn.ovpn" || bad "openvpn.ovpn"
code=$(C curl -s -o /dev/null -w '%{http_code}' -m 5 "http://10.200.0.1:8443/s/wrongtoken0123456789")
[ "$code" = 404 ] && ok "unknown token -> 404" || bad "unknown token -> $code"

echo "== internal ports are hidden"
if C curl -s -m 2 "http://10.200.0.1:10080/" -o /dev/null; then bad "internal vmess port reachable"; else ok "internal port 10080 dropped"; fi

if command -v openvpn >/dev/null && [ -e /dev/net/tun ]; then
  echo "== official OpenVPN client against the hub"
  C curl -sf -m 5 "$BASE/openvpn.ovpn" -o "$WORK/alice.ovpn"
  C openvpn --config "$WORK/alice.ovpn" --route-nopull --route 93.184.216.0 255.255.255.0 \
    --dev tun-vh$$ > "$WORK/openvpn.log" 2>&1 &
  OPID=$!
  PIDS+=($OPID)
  got=""
  for i in $(seq 1 40); do
    got=$(C curl -s -m 3 http://93.184.216.34/ 2>/dev/null || true)
    [ "$got" = "hello-from-the-internet" ] && break
    sleep 0.5
  done
  kill $OPID 2>/dev/null || true
  if [ "$got" = "hello-from-the-internet" ]; then ok "openvpn 2.x client"; else bad "openvpn 2.x client"; tail -15 "$WORK/openvpn.log" | sed 's/^/      /'; fi
  sleep 1
fi

echo "== rotation"
OLD_VLESS=$(jq -r '.ports["vless-reality"].current[0].start' "$DATA/state.json")
S env VPNHUB_DIR="$DATA" "$VPNHUB" rotate > "$WORK/rotate.txt"
sleep 1
NEW_VLESS=$(jq -r '.ports["vless-reality"].current[0].start' "$DATA/state.json")
[ "$OLD_VLESS" != "$NEW_VLESS" ] && ok "vless port rotated $OLD_VLESS -> $NEW_VLESS" || bad "vless port unchanged"
check_nodes "after rotation"

echo "== old ports still work during grace"
jq --arg p "$OLD_VLESS" '(.outbounds[] | select(.type=="vless") | .server_port) |= ($p|tonumber)' "$WORK/client.json" > "$WORK/old.json"
jq '.route.final=(.outbounds[] | select(.type=="vless") | .tag) | .log.level="error"' "$WORK/old.json" > "$WORK/old2.json"
C "$SING_BOX" run -c "$WORK/old2.json" -D "$WORK" > /dev/null 2>&1 &
pid=$!
got=""
for i in $(seq 1 20); do got=$(C curl -s -m 3 --socks5-hostname 127.0.0.1:2080 http://93.184.216.34/ 2>/dev/null || true); [ -n "$got" ] && break; sleep 0.5; done
kill $pid 2>/dev/null || true; wait $pid 2>/dev/null || true
[ "$got" = "hello-from-the-internet" ] && ok "retired port $OLD_VLESS still served" || bad "retired port $OLD_VLESS"

echo "== blocked-port report triggers immediate rotation"
CUR_SS=$(jq -r '.ports["shadowsocks"].current[0].start' "$DATA/state.json")
resp=$(C curl -s -m 5 -X POST -H 'Content-Type: application/json' -d "{\"proto\":\"shadowsocks\",\"port\":$CUR_SS}" "$BASE/report")
echo "$resp" | jq -e '.rotated==true' >/dev/null && ok "report rotated shadowsocks" || bad "report: $resp"
NEW_SS=$(jq -r '.ports["shadowsocks"].current[0].start' "$DATA/state.json")
[ "$NEW_SS" != "$CUR_SS" ] && ok "blocked port $CUR_SS replaced by $NEW_SS" || bad "port not replaced"
jq -e --arg p "$CUR_SS" '.burned | keys | any(. == "tcp/"+$p)' "$DATA/state.json" >/dev/null \
  && ok "blocked port $CUR_SS burned" || bad "port not burned"

echo "== protocol / server reports"
CUR_VM=$(jq -r '.ports["vmess-ws"].current | map(.start) | sort | join(",")' "$DATA/state.json")
resp=$(C curl -s -m 5 -X POST -H 'Content-Type: application/json' \
  -d '{"kind":"protocol","proto":"vmess-ws","network":"wifi","detail":"all ports fail"}' "$BASE/report")
NEW_VM=$(jq -r '.ports["vmess-ws"].current | map(.start) | sort | join(",")' "$DATA/state.json")
echo "$resp" | jq -e '.rotated==true' >/dev/null && [ "$NEW_VM" != "$CUR_VM" ] \
  && ok "protocol report rotated all vmess ports ($CUR_VM -> $NEW_VM)" || bad "protocol report: $resp"
resp=$(C curl -s -m 5 -X POST -H 'Content-Type: application/json' -d '{"kind":"server"}' "$BASE/report")
echo "$resp" | jq -e '.accepted==true and .rotated==false' >/dev/null && ok "server report recorded" || bad "server report: $resp"
resp=$(C curl -s -m 5 -X POST -H 'Content-Type: application/json' -d '{"kind":"server"}' "$BASE/report")
echo "$resp" | jq -e '.accepted==false' >/dev/null && ok "duplicate report ignored" || bad "duplicate: $resp"
st=$(S "$VPNHUB" api --dir "$DATA" GET /api/status)
echo "$st" | jq -e '.health.alerts[0].kind=="server" and .health.burned_ports>=1 and .health.protocols["vmess-ws"].protocol_reports==1' >/dev/null \
  && ok "health summary via vpnhub api" || bad "health: $(echo "$st" | jq -c .health)"
S "$VPNHUB" api --dir "$DATA" GET /api/reports | jq -e '.[0].kind=="server" and (map(.network) | index("wifi"))' >/dev/null \
  && ok "reports list kinds" || bad "reports list"
C curl -sf -m 5 "$BASE/info" | jq -e '[.nodes[] | select(.proto=="hysteria2")][0].network=="udp" and [.nodes[] | select(.proto=="vless-reality")][0].network=="tcp"' >/dev/null \
  && ok "info exposes node network" || bad "info network"

# The app signs in to the panel and keeps a long-lived token.
PANEL="http://10.200.0.1:8443$(jq -r '.panel.path' "$DATA/config.json" | sed 's#/$##')"
ADMIN=$(jq -r '.admin_user' "$DATA/state.json")
login=$(C curl -s -m 5 -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"$ADMIN\",\"password\":\"e2e-password\",\"app\":true}" "$PANEL/api/login")
APPTOK=$(echo "$login" | jq -r '.token // empty')
expires=$(date -d "$(echo "$login" | jq -r '.expires')" +%s 2>/dev/null || echo 0)
if [ -n "$APPTOK" ] && [ "$expires" -gt $(( $(date +%s) + 30 * 86400 )) ]; then ok "app sign-in lasts longer than a panel session"; else bad "app login: $login"; fi
C curl -sf -m 5 -H "Authorization: Bearer $APPTOK" "$PANEL/api/users" | jq -e 'map(.name) | index("alice")' >/dev/null \
  && ok "app token reads the users" || bad "app token users"
code=$(C curl -s -o /dev/null -w '%{http_code}' -m 5 -X POST -H 'Content-Type: application/json' \
  -d "{\"username\":\"$ADMIN\",\"password\":\"wrong\",\"app\":true}" "$PANEL/api/login")
[ "$code" = 401 ] && ok "wrong admin password refused" || bad "wrong password: $code"

echo
echo "RESULT: $PASS passed, $FAIL failed"
if [ "$FAIL" -ne 0 ]; then
  echo "--- serve.log"; tail -30 "$WORK/serve.log"
  exit 1
fi
