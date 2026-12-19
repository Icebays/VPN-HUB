#!/usr/bin/env bash
# Builds the SwiftUI demo for the iOS simulator and macOS and takes
# screenshots of every screen into $1 (default: out). Needs Xcode 26 and
# xcodegen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")"
out=$(mkdir -p "${1:-out}" && cd "${1:-out}" && pwd)
xcodegen generate --quiet

echo "== iOS"
xcodebuild -project VPNHubDemo.xcodeproj -scheme DemoiOS -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build -quiet build
app=build/Build/Products/Debug-iphonesimulator/DemoiOS.app
id=com.vpnhub.demo.ios

udid=$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+ Pro \(' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
[ -n "$udid" ] || udid=$(xcrun simctl list devices available | grep -E '^ +iPhone' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
echo "simulator $udid"
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
xcrun simctl install "$udid" "$app"

shoot() { # name appearance status tab detent [extra args]
  xcrun simctl ui "$udid" appearance "$2"
  xcrun simctl terminate "$udid" "$id" 2>/dev/null || true
  xcrun simctl launch "$udid" "$id" -status "$3" -tab "$4" -VPNHubDetent "$5" "${@:6}" >/dev/null
  sleep 7
  xcrun simctl io "$udid" screenshot --type=png "$out/ios-$1.png" >/dev/null
  echo "ios-$1.png"
}
shoot home-light light stopped home medium
shoot home-dark dark stopped home medium
shoot connected-light light connected home small
shoot connected-dark dark connected home small
shoot panel-light light connected home large
shoot profiles-light light connected profiles medium
shoot settings-dark dark connected settings medium
# The location arrives after the map is up: the map must move to it.
shoot late-location light stopped home medium -lateMe YES

echo "== macOS"
xcodebuild -project VPNHubDemo.xcodeproj -scheme DemoMac -destination 'platform=macOS' \
  -derivedDataPath build -quiet build
mac=build/Build/Products/Debug/DemoMac.app/Contents/MacOS/DemoMac
macshot() { # name style status tab
  rm -f /tmp/vpnhub-window
  args=(-status "$3" -tab "$4" -windowFile /tmp/vpnhub-window)
  [ "$2" = dark ] && args+=(-dark YES)
  "$mac" "${args[@]}" &
  pid=$!
  for _ in $(seq 30); do [ -s /tmp/vpnhub-window ] && break; sleep 0.5; done
  sleep 5
  if [ -s /tmp/vpnhub-window ]; then
    screencapture -x -o -l"$(cat /tmp/vpnhub-window)" "$out/mac-$1.png" || echo "screencapture failed"
  else
    echo "no window"; screencapture -x "$out/mac-$1-screen.png" || true
  fi
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  echo "mac-$1.png"
}
macshot home-light light connected home
macshot home-dark dark stopped home
macshot settings-light light connected settings
macshot profiles-dark dark connected profiles
