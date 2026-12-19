#!/usr/bin/env bash
# Builds the SwiftUI demo for the iOS simulator and macOS and takes
# screenshots of every screen into $1 (default: out). Needs Xcode 26 and
# xcodegen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")"
out=$(mkdir -p "${1:-out}" && cd "${1:-out}" && pwd)
# Keep a log next to the screenshots: CI uploads it even if the job stops.
exec > >(tee -a "$out/log.txt") 2>&1
# Runs a command for at most $1 seconds, so one stuck simulator call does
# not use up the job.
w() { local s=$1; shift; perl -e 'alarm shift @ARGV; exec @ARGV or die "exec: $!"' "$s" "$@"; }
step() { echo "[$(date +%H:%M:%S)] $*"; }
# Saves a screenshot of simulator $1 to $2 (more args: simctl options).
# Since Xcode 27 the call can stay running after the file is written, so
# wait for the file rather than for the call.
snap() {
  local u=$1 f=$2
  shift 2
  rm -f "$f"
  xcrun simctl io "$u" screenshot --type=png "$@" "$f" >/dev/null 2>&1 &
  local pid=$!
  for _ in $(seq 60); do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    if [ -s "$f" ]; then sleep 1; break; fi
    sleep 0.5
  done
  # It may ignore a polite stop; never wait for it.
  kill -9 "$pid" 2>/dev/null || true
  [ -s "$f" ]
}
step start
# Trace every command with the time, to see what is slow on CI.
PS4='+[$(date +%H:%M:%S)] '
set -x
xcrun simctl list runtimes || true
xcodegen generate --quiet

step "== iOS"
w 1800 xcodebuild -project VPNHubDemo.xcodeproj -scheme DemoiOS -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build -quiet build
app=build/Build/Products/Debug-iphonesimulator/DemoiOS.app
id=com.vpnhub.demo.ios

udid=$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+ Pro \(' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
[ -n "$udid" ] || udid=$(xcrun simctl list devices available | grep -E '^ +iPhone' | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
step "simulator $udid"
w 300 xcrun simctl boot "$udid" 2>/dev/null || true
w 900 xcrun simctl bootstatus "$udid" -b
w 120 xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
w 300 xcrun simctl install "$udid" "$app"

shoot() { # name appearance status tab detent [extra args]
  w 120 xcrun simctl ui "$udid" appearance "$2"
  w 120 xcrun simctl terminate "$udid" "$id" 2>/dev/null || true
  w 120 xcrun simctl launch "$udid" "$id" -status "$3" -tab "$4" -VPNHubDetent "$5" "${@:6}" >/dev/null
  sleep 7
  snap "$udid" "$out/ios-$1.png" || step "no screenshot for ios-$1"
  step "ios-$1.png"
}
shoot home-light light stopped home medium
shoot home-dark dark stopped home medium
shoot connected-light light connected home small
shoot connected-dark dark connected home small
shoot panel-light light connected home large
shoot profiles-light light connected profiles medium
shoot settings-dark dark connected settings medium
shoot manage-light light stopped manage medium
shoot server-light light stopped manage medium -server s1
# The location arrives after the map is up: the map must move to it.
shoot late-location light stopped home medium -lateMe YES

# iPhone Duo (Xcode 27.1 or later): closed, the outer display (compact
# width, bars on the side); open, the inner display (regular width).
duo=$(xcrun simctl list devices available | grep -F "    iPhone Duo (" | tail -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
if [ -n "$duo" ]; then
  step "iPhone Duo simulator $duo"
  w 300 xcrun simctl boot "$duo" 2>/dev/null || true
  w 900 xcrun simctl bootstatus "$duo" -b || step "iPhone Duo did not finish booting"
  w 120 xcrun simctl status_bar "$duo" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  w 300 xcrun simctl install "$duo" "$app"
  # What this simctl offers for the displays and the hinge.
  w 60 xcrun simctl io "$duo" enumerate 2>&1 | head -60 || true
  xcrun simctl help 2>&1 | grep -iE 'fold|hinge|posture|display|open|close' || true
  xcrun simctl help io 2>&1 | grep -iE 'fold|hinge|posture|display' || true
  udid=$duo
  shoot duo-home-light light stopped home medium
  shoot duo-connected-dark dark connected home small
  shoot duo-manage-light light stopped manage medium
  shoot duo-server-light light stopped manage medium -server s1
  # Each display the simulator reports, if it can capture them apart.
  for d in internal external outer inner; do
    if snap "$duo" "$out/ios-duo-display-$d.png" --display="$d"; then
      echo "ios-duo-display-$d.png"
    fi
  done
  w 120 xcrun simctl shutdown "$duo" || true
fi

# Regular width: iPad, where the VPN box is a side panel and the tabs can
# become a sidebar.
for kind in "iPad Pro 13-inch" "iPad Air 13-inch" "iPad"; do
  wide=$(xcrun simctl list devices available | grep -F "    $kind" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)
  [ -n "$wide" ] && break
done
if [ -n "${wide:-}" ]; then
  step "wide simulator $kind $wide"
  w 300 xcrun simctl boot "$wide" 2>/dev/null || true
  w 900 xcrun simctl bootstatus "$wide" -b
  w 120 xcrun simctl status_bar "$wide" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 || true
  w 300 xcrun simctl install "$wide" "$app"
  udid=$wide
  tag=$(echo "$kind" | tr 'A-Z ' 'a-z-' | sed 's/-13-inch//')
  shoot "$tag-connected-light" light connected home medium
  shoot "$tag-home-dark" dark stopped home medium
fi

step "== macOS"
w 1800 xcodebuild -project VPNHubDemo.xcodeproj -scheme DemoMac -destination 'platform=macOS' \
  -derivedDataPath build -quiet build
mac=build/Build/Products/Debug/DemoMac.app/Contents/MacOS/DemoMac
macshot() { # name style status tab [extra args]
  rm -f /tmp/vpnhub-window
  args=(-status "$3" -tab "$4" -windowFile /tmp/vpnhub-window)
  [ "$2" = dark ] && args+=(-dark YES)
  args+=("${@:5}")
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
macshot manage-dark dark stopped manage
macshot server-light light stopped manage -server s1
