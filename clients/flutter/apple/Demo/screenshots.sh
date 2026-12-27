#!/usr/bin/env bash
# Builds the SwiftUI demo for the iOS simulator and macOS and takes
# screenshots of every screen into $1 (default: out). Needs Xcode 26 and
# xcodegen (brew install xcodegen). ONLY=duo: just the iPhone Duo shots
# (needs Xcode 27.1 or later, and hinge or duoctl to open it). ONLY=store:
# just the App Store screenshots of iPhone and iPad; ONLY=store-duo: those
# of iPhone Duo. ONLY=film: material for the promotional films.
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
  xcrun simctl io "$u" screenshot --type=png "$@" "$f" >/dev/null 2>"$f.err" &
  local pid=$!
  for _ in $(seq 60); do
    if ! kill -0 "$pid" 2>/dev/null; then break; fi
    if [ -s "$f" ]; then sleep 1; break; fi
    sleep 0.5
  done
  # It may ignore a polite stop; never wait for it.
  kill -9 "$pid" 2>/dev/null || true
  cat "$f.err" 2>/dev/null || true
  rm -f "$f.err"
  [ -s "$f" ]
}
# Extra simctl screenshot options for the device in use (a display).
snap_args=()
# The language of the next shots.
lang=zh-HK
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

# One simulator at a time: the CI machine is small, and two booted
# simulators (or a first boot of a new iOS) can slow it to a crawl.
w 300 xcrun simctl shutdown all || true

find_sim() { # name pattern (grep -E), first or last match
  xcrun simctl list devices available | grep -E "$1" | "$2" -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true
}

use() { # udid: boot it, set the status bar, install the app
  udid=$1
  step "simulator $udid"
  w 600 xcrun simctl boot "$udid" 2>/dev/null || true
  w 1200 xcrun simctl bootstatus "$udid" -b || { step "did not finish booting"; return 1; }
  w 300 xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
  w 600 xcrun simctl install "$udid" "$app" || { step "install failed"; return 1; }
}

fold() { # posture (open, close or an angle) orientation: fold the iPhone Duo
  if command -v hinge >/dev/null; then
    w 180 hinge "$1" || { step "hinge $1 failed"; return 1; }
    w 120 hinge orient "$2" || step "hinge orient $2 failed"
    sleep 10
    w 60 hinge posture || true
  elif command -v duoctl >/dev/null && [ "$1" != "${1#[oc]}" ]; then
    w 180 duoctl "$1" || { step "duoctl $1 failed"; return 1; }
    w 120 duoctl rotate "$2" || step "duoctl rotate $2 failed"
    sleep 10
    w 60 duoctl state || true
  else
    step "no fold tool for $1"
    return 1
  fi
  w 120 xcrun simctl io "$udid" enumerate 2>&1 | grep -E "Port:|Power state|Display class|Default width|Default height" || true
}

done_with() {
  w 300 xcrun simctl shutdown "$udid" || true
}

shoot() { # name appearance status tab detent [extra args]; a failure skips the shot only
  w 300 xcrun simctl ui "$udid" appearance "$2" || true
  w 300 xcrun simctl terminate "$udid" "$id" 2>/dev/null || true
  if ! w 600 xcrun simctl launch "$udid" "$id" -status "$3" -tab "$4" -VPNHubDetent "$5" -AppleLanguages "($lang)" "${@:6}" >/dev/null; then
    step "launch failed: ios-$1"
    return 0
  fi
  # The App Store ones wait longer: the map draws a second hop last.
  case "$1" in store-*) sleep 16 ;; *) sleep 8 ;; esac
  local try
  for try in 1 2; do
    if ! snap "$udid" "$out/ios-$1.png" ${snap_args[@]+"${snap_args[@]}"}; then step "no screenshot: ios-$1"; return 0; fi
    # A nearly empty picture: the app has not drawn yet on a busy machine.
    if [ "$(wc -c < "$out/ios-$1.png")" -ge 90000 ]; then break; fi
    step "empty ($try): ios-$1"
    sleep 10
  done
  step "ios-$1.png"
}

film() { # name appearance seconds [launch args]: a video of the app moving
  w 300 xcrun simctl ui "$udid" appearance "$2" || true
  w 300 xcrun simctl terminate "$udid" "$id" 2>/dev/null || true
  rm -f "$out/film-$1.mp4"
  xcrun simctl io "$udid" recordVideo --codec=h264 --force "$out/film-$1.mp4" >/dev/null 2>&1 &
  local pid=$!
  sleep 3
  w 600 xcrun simctl launch "$udid" "$id" -tab home -AppleLanguages "($lang)" "${@:4}" >/dev/null || step "launch failed: film-$1"
  sleep "$3"
  # An interrupt ends the file properly.
  kill -INT "$pid" 2>/dev/null || true
  for _ in $(seq 40); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
  kill -9 "$pid" 2>/dev/null || true
  step "film-$1.mp4 $(wc -c < "$out/film-$1.mp4" 2>/dev/null)"
}

duo_panels() { # sets outer and inner: the iPhone Duo's displays
  # Its screens: simctl needs one named. The device's own panels are
  # display class 0 (the others are for capture and TV out): the larger
  # is the inner display, the other the outer one. It starts closed: the
  # outer display on, the inner one off.
  w 120 xcrun simctl io "$udid" enumerate > "$out/duo-displays.txt" 2>&1 || true
  panels=$(awk '/^Port:/ {u=""; c=""} /UUID:/ && u=="" {u=$2} /Display class:/ {c=$3} /Default width:/ && c=="0" {print $3, u}' "$out/duo-displays.txt" | sort -n)
  step "panels (width uuid): $(echo "$panels" | tr '\n' ' ')"
  outer=$(echo "$panels" | head -1 | cut -d' ' -f2)
  inner=$(echo "$panels" | tail -1 | cut -d' ' -f2)
}

# ONLY=film: pictures and videos for the promotional films: from China to
# Tokyo, and from Bangkok by way of Hong Kong to Seoul.
if [ "${ONLY:-}" = film ]; then
  iphone=$(find_sim '^ +iPhone [0-9]+ Pro \(' head)
  use "$iphone" || exit 1
  # In English, with the sample names too. `-noRouter`: nothing but the map
  # and the button on the home page.
  lang=en
  mode=light
  cn=(-restricted YES -active nrt -store YES -noRouter YES)
  hop=(-hop YES -store YES -noRouter YES)
  shoot "film-cn-off" "$mode" stopped home small "${cn[@]}"
  film "cn" "$mode" 13 -status stopped -VPNHubDetent small "${cn[@]}" -connectAfter 4
  film "hop" "$mode" 15 -status stopped -VPNHubDetent small "${hop[@]}" -connectAfter 4
  shoot "film-cn-on" "$mode" connected home small "${cn[@]}"
  shoot "film-cn-status" "$mode" connected home small "${cn[@]}" -statusCard YES
  shoot "film-hop-off" "$mode" stopped home small "${hop[@]}"
  shoot "film-hop-on" "$mode" connected home small "${hop[@]}"
  shoot "film-hop-status" "$mode" connected home small "${hop[@]}" -statusCard YES
  shoot "film-exits" "$mode" connected home medium "${hop[@]}" -VPNHubSheet exits
  shoot "film-lines" "$mode" connected home medium "${hop[@]}" -VPNHubSheet lines
  shoot "film-profiles" "$mode" stopped profiles medium -store YES
  shoot "film-server" "$mode" stopped manage medium -server s1 -store YES
  shoot "film-user" "$mode" stopped manage medium -server s1 -user u1 -store YES
  shoot "film-router" "$mode" stopped manage medium -router r1 -store YES
  shoot "film-router-devices" "$mode" stopped manage medium -router r1 -routerSpot 0 -store YES
  shoot "film-router-general" "$mode" stopped manage medium -router r1 -routerTab 1 -store YES
  shoot "film-router-vpns" "$mode" stopped manage medium -router r1 -routerPage vpns -store YES
  film "opening" "$mode" 7 -status stopped -VPNHubDetent small "${cn[@]}" -opening play
  done_with
  step "finished"
  exit 0
fi

# ONLY=store: App Store screenshots at the sizes App Store Connect asks
# for: iPhone 6.9" (Pro Max, 1320 x 2868) and iPad 13" (2064 x 2752),
# in English, demo data only. Saved as ios-store-iphone-N.png and ios-store-ipad-N.png.
if [ "${ONLY:-}" = store ]; then
  lang=en
  big=$(find_sim '^ +iPhone [0-9]+ Pro Max \(' tail)
  if [ -n "$big" ] && use "$big"; then
    shoot store-iphone-1 light connected home small -store YES
    shoot store-iphone-2 light connected home small -hop YES -store YES
    shoot store-iphone-3 light connected home medium -hop YES -VPNHubSheet exits -store YES
    shoot store-iphone-4 light connected home medium -VPNHubSheet lines -store YES
    shoot store-iphone-5 light stopped manage medium -server s1 -store YES
    shoot store-iphone-6 light stopped manage medium -router r1 -routerTab 1 -store YES
    shoot store-iphone-7 dark connected home small -store YES
    done_with
  fi
  pad=$(find_sim '^ +iPad Pro 13-inch' tail)
  if [ -n "$pad" ] && use "$pad"; then
    shoot store-ipad-1 light connected home medium -store YES
    shoot store-ipad-2 light connected home medium -hop YES -store YES
    shoot store-ipad-3 light stopped manage medium -server s1 -store YES
    shoot store-ipad-4 light stopped manage medium -router r1 -routerTab 1 -store YES
    shoot store-ipad-5 dark connected home medium -store YES
    done_with
  fi
  step "finished"
  exit 0
fi

# ONLY=store-duo: iPhone Duo's own App Store screenshots, open (inner
# display, 2007 x 2853) and closed (outer display, 1398 x 2034).
if [ "${ONLY:-}" = store-duo ]; then
  lang=en
  duo=$(find_sim '^ +iPhone Duo \(' tail)
  if [ -z "$duo" ] || ! use "$duo"; then
    step "no iPhone Duo simulator"
    exit 1
  fi
  duo_panels
  snap_args=(--display="$outer")
  shoot store-duo-5 light connected home small -store YES
  shoot store-duo-6 dark connected home small -hop YES -store YES
  snap_args=(--display="$inner")
  fold open landscape-left
  shoot store-duo-1 light connected home medium -store YES
  shoot store-duo-2 light connected home medium -hop YES -store YES
  shoot store-duo-3 light stopped manage medium -server s1 -store YES
  shoot store-duo-4 light stopped manage medium -router r1 -routerTab 1 -store YES
  fold close portrait || true
  done_with
  step "finished"
  exit 0
fi

# iPhone Duo first (Xcode 27.1 or later): closed, the outer display
# (compact width, bars on the side); open, the inner display (regular
# width). The simulator starts in one of them; the log shows its displays.
duo=$(find_sim '^ +iPhone Duo \(' tail)
if [ -n "$duo" ] && use "$duo"; then
  duo_panels

  # Closed: the outer display.
  snap_args=(--display="$outer")
  shoot duo-closed-home-light light stopped home medium
  shoot duo-closed-connected-dark dark connected home small
  shoot duo-closed-status-light light connected home small -statusCard YES
  shoot duo-closed-manage-light light stopped manage medium

  # Open: simctl has no fold command, so hinge (or duoctl) sends Device
  # Hub's hinge-angle event: 180 open, 110 partly open (a book), 0 closed.
  # The inner display is a quarter turn from the outer one: landscape-left
  # shows it upright (portrait), portrait shows it on its side (landscape).
  if [ -n "$inner" ] && [ "$inner" != "$outer" ]; then
    snap_args=(--display="$inner")
    if fold open landscape-left; then
      shoot duo-open-home-light light stopped home medium
      shoot duo-open-connected-dark dark connected home small
      shoot duo-open-status-light light connected home medium -statusCard YES
      shoot duo-open-manage-light light stopped manage medium
      shoot duo-open-server-light light stopped manage medium -server s1
    fi
    if fold open portrait; then
      shoot duo-open-landscape-light light connected home medium
    fi
    if fold 110 landscape-left; then
      shoot duo-half-home-light light connected home medium
    fi
    if fold 110 portrait; then
      shoot duo-half-landscape-dark dark stopped home medium
    fi
    fold close portrait || true
  fi
  snap_args=()
  done_with
fi
# ONLY=duo: just the iPhone Duo (its own CI job).
if [ "${ONLY:-}" = duo ]; then
  step "finished"
  exit 0
fi

# iPhone.
iphone=$(find_sim '^ +iPhone [0-9]+ Pro \(' head)
[ -n "$iphone" ] || iphone=$(find_sim '^ +iPhone [0-9]' head)
if use "$iphone"; then
  shoot home-light light stopped home medium
  shoot home-dark dark stopped home medium
  shoot connected-light light connected home small
  shoot connected-dark dark connected home small
  shoot panel-light light connected home large
  shoot status-light light connected home small -statusCard YES -hop YES
  shoot status-dark dark stopped home medium -statusCard YES
  shoot profiles-light light connected profiles medium
  # The opening animation, moments of it.
  for t in 0.0 0.4 1.0 1.4 1.55; do
    shoot "opening-$t" light stopped home medium -opening "$t"
  done
  shoot opening-dark dark stopped home medium -opening 1.4
  shoot settings-dark dark connected settings medium
  shoot manage-light light stopped manage medium
  shoot server-light light stopped manage medium -server s1
  shoot server-updates light stopped manage medium -server s1 -serverUpdates YES
  shoot user-light light stopped manage medium -server s1 -user u1
  shoot certificate-light light stopped manage medium -server s1 -certificate YES
  shoot router-light light stopped manage medium -router r1
  shoot router-devices light stopped manage medium -router r1 -routerSpot 0
  shoot router-internet dark stopped manage medium -router r1 -routerSpot 2
  shoot router-none light stopped manage medium -router r1 -routerVpn none
  shoot router-own dark stopped manage medium -router r1 -routerVpn own
  shoot router-own-advanced light stopped manage medium -router r1 -routerVpn own -region HK -routerTab 2
  shoot router-server light stopped manage medium -router r1 -routerVpn none -routerMode server
  shoot router-mode dark stopped manage medium -router r1 -routerPage mode -toServer YES
  shoot router-vpns light stopped manage medium -router r1 -routerPage vpns
  shoot router-add light stopped manage medium -router r1 -routerPage add
  shoot router-add-surfshark light stopped manage medium -router r1 -routerPage add -vpnForm surfshark
  shoot router-general light stopped manage medium -router r1 -routerTab 1
  shoot router-advanced dark stopped manage medium -router r1 -routerTab 2
  for p in wifi wan lan ports routes clock log qr diagnose notices; do
    shoot "router-$p" light stopped manage medium -router r1 -routerPage "$p"
  done
  # First-time setup, step by step.
  for lang in yue-HK en; do
    for mode in light dark; do
      if [ "$lang $mode" = "en dark" ]; then continue; fi
      n="router-setup-${lang%-HK}-$mode"
      for s in 0 1 2 3 4; do
        shoot "$n-$((s + 1))" "$mode" stopped manage medium -router r1 -setup YES -setupStep "$s"
      done
      shoot "$n-2-each" "$mode" stopped manage medium -router r1 -setup YES -setupStep 1 -setupEach YES
    done
  done
  lang=zh-HK
  # The location arrives after the map is up: the map must move to it.
  shoot late-location light stopped home medium -lateMe YES
  # Multi Hop: the second line from the host on to the exit.
  shoot hop-light light connected home small -hop YES
  shoot hop-dark dark connected home small -hop YES
  shoot hop-settings-light light connected settings medium -hop YES
  shoot hop-card-dark dark connected home medium -hop YES
  shoot exits-light light connected home medium -hop YES -VPNHubSheet exits
  shoot exits-dark dark connected home medium -hop YES -VPNHubSheet exits
  shoot lines-light light connected home medium -VPNHubSheet lines
  # A network that blocks VPNs, and an old version of the app.
  shoot restricted-light light stopped home medium -restricted YES
  shoot restricted-dark dark stopped home small -restricted YES
  shoot restricted-lines light stopped home medium -restricted YES -VPNHubSheet lines
  shoot update-light light stopped home medium -oldApp new
  shoot update-dark dark stopped home medium -oldApp tooOld
  done_with
fi

# Regular width: iPad, where the VPN box is a side panel and the tabs can
# become a sidebar.
for kind in "iPad Pro 13-inch" "iPad Air 13-inch" "iPad"; do
  wide=$(find_sim "^ +$kind" head)
  [ -n "$wide" ] && break
done
if [ -n "${wide:-}" ] && use "$wide"; then
  tag=$(echo "$kind" | tr 'A-Z ' 'a-z-' | sed 's/-13-inch//')
  shoot "$tag-connected-light" light connected home medium
  shoot "$tag-home-dark" dark stopped home medium
  done_with
fi

step "== macOS"
w 1800 xcodebuild -project VPNHubDemo.xcodeproj -scheme DemoMac -destination 'platform=macOS' \
  -derivedDataPath build -quiet build
mac=build/Build/Products/Debug/DemoMac.app/Contents/MacOS/DemoMac
macshot() { # name style status tab [extra args]
  rm -f /tmp/vpnhub-window
  args=(-status "$3" -tab "$4" -windowFile /tmp/vpnhub-window -AppleLanguages "($lang)")
  [ "$2" = dark ] && args+=(-dark YES)
  if [ $# -gt 4 ]; then args+=("${@:5}"); fi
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
macshot status-light light connected home -statusCard YES
macshot home-dark dark stopped home
macshot settings-light light connected settings
macshot manage-dark dark stopped manage
macshot server-light light stopped manage -server s1
macshot server-updates light stopped manage -server s1 -serverUpdates YES
macshot router-dark dark stopped manage -router r1
macshot router-devices light stopped manage -router r1 -routerSpot 0
macshot router-mode light stopped manage -router r1 -routerPage mode -toServer YES
macshot router-vpns light stopped manage -router r1 -routerPage vpns
macshot router-wifi light stopped manage -router r1 -routerPage wifi
macshot hop-dark dark connected home -hop YES
