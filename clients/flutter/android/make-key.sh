#!/bin/sh
# Makes the key that signs the Android app, on your own computer (macOS or
# Linux; needs only openssl). Run it once and keep the folder for ever:
# Android installs an update only when it has the same key.
#
#   sh make-key.sh [folder]      default: ~/VPN-HUB-Android-key
set -eu
umask 077
dir=${1:-$HOME/VPN-HUB-Android-key}
key=$dir/vpnhub.p12
pass=$dir/password.txt

if [ -e "$key" ]; then
	echo "已有簽名 key：${key}（不會覆蓋）"
else
	mkdir -p "$dir"
	tmp=$(mktemp -d "$dir/.tmp.XXXXXX")
	trap 'rm -r "$tmp"' EXIT
	openssl rand -hex 24 > "$pass"
	openssl req -x509 -newkey rsa:4096 -sha256 -days 18250 -nodes -subj /CN=VPN-HUB \
		-keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
	openssl pkcs12 -export -name vpnhub -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -out "$tmp/key.p12" -passout "file:$pass"
	openssl pkcs12 -in "$tmp/key.p12" -passin "file:$pass" -nokeys >/dev/null 2>&1 || { echo "openssl 產生的 key 打不開" >&2; exit 1; }
	mv "$tmp/key.p12" "$key"
	echo "已產生簽名 key：$key"
fi

if command -v pbcopy >/dev/null; then clip=pbcopy
elif command -v wl-copy >/dev/null; then clip=wl-copy
elif command -v xclip >/dev/null; then clip="xclip -selection clipboard"
else clip=""; fi

give() { # <secret's name> <command that prints it> <its file>
	echo
	if [ -n "$clip" ] && [ -t 0 ]; then
		$2 | tr -d '\n' | $clip
		echo "$1 已複製到剪貼簿。"
		printf '在 GitHub 新增這個 Secret，貼上並儲存，然後按 Enter 繼續。'
		read -r _
	else
		$2 | tr -d '\n' > "$3"
		echo "$1 的內容在 $3"
	fi
}
b64() { openssl base64 -in "$key"; }
word() { cat "$pass"; }

echo
echo "打開 https://github.com/icebays/vpn-hub/settings/secrets/actions"
echo "按 New repository secret，新增以下兩個。不要把內容傳給任何人。"
give ANDROID_KEYSTORE_BASE64 b64 "$dir/ANDROID_KEYSTORE_BASE64.txt"
give ANDROID_KEYSTORE_PASSWORD word "$dir/ANDROID_KEYSTORE_PASSWORD.txt"
[ -z "$clip" ] || [ ! -t 0 ] || printf '' | $clip
echo
echo "完成。請把整個資料夾備份好（例如放進密碼管理工具）："
echo "  $dir"
echo "遺失後，之後的 App 不能覆蓋更新，所有人都要刪除舊 App 重裝。"
