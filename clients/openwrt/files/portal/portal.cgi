#!/bin/sh
# Any address asked for during the first-time setup ends up here (the
# portal web server's 404 handler). Phones and computers look at a known
# page to see whether they are online: until they are told so, they get
# sent to the setup page, which makes them open it by themselves.
OK=/tmp/vpnhub-client/portal_ok
IP=$(uci -q get network.lan.ipaddr | cut -d/ -f1 | awk '{print $1}')

page() { printf 'Status: %s\r\nContent-Type: %s\r\nCache-Control: no-store\r\n\r\n%s' "$1" "$2" "$3"; exit 0; }

if grep -qxF "$REMOTE_ADDR" "$OK" 2>/dev/null; then
	case "$REQUEST_URI" in
		*generate_204*|*gen_204*) printf 'Status: 204 No Content\r\nCache-Control: no-store\r\n\r\n'; exit 0 ;;
		*hotspot-detect*|*/library/test/success*) page "200 OK" text/html '<HTML><HEAD><TITLE>Success</TITLE></HEAD><BODY>Success</BODY></HTML>' ;;
		*connecttest.txt*) page "200 OK" text/plain 'Microsoft Connect Test' ;;
		*ncsi.txt*) page "200 OK" text/plain 'Microsoft NCSI' ;;
		*canonical.html*) page "200 OK" text/html '<meta http-equiv="refresh" content="0;url=https://support.mozilla.org/kb/captive-portal"/>' ;;
		*success.txt*) page "200 OK" text/plain 'success' ;;
	esac
fi
printf 'Status: 302 Found\r\nLocation: http://%s/\r\nCache-Control: no-store\r\nContent-Type: text/html\r\n\r\n<html><body><a href="http://%s/">VPN-HUB</a></body></html>\n' "$IP" "$IP"
