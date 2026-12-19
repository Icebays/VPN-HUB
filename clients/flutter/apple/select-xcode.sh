#!/usr/bin/env bash
# Picks the newest released Xcode on a GitHub macOS runner (the xcode-27
# image has 27.0 to 27.3; release candidates and betas are skipped). Apps
# built with the iOS 27.1 SDK (Xcode 27.1) or later fill iPhone Duo's inner
# display and get its side bars; older SDKs get a letterboxed window there.
set -euo pipefail
best=""
for app in $(printf '%s\n' /Applications/Xcode_*.app | grep -E 'Xcode_[0-9.]+\.app$' | sort -V -r); do
  real=$(cd "$app" && pwd -P)
  case "$real" in *Release_Candidate*|*[Bb]eta*) continue ;; esac
  best=$app
  break
done
if [ -n "$best" ]; then
  sudo xcode-select -s "$best/Contents/Developer"
fi
xcodebuild -version
swift --version 2>&1 | head -1
xcrun simctl list devicetypes | grep -iE 'duo|fold' || echo "(no iPhone Duo simulator in this Xcode)"
