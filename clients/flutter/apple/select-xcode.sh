#!/usr/bin/env bash
# Picks the newest Xcode on a GitHub macOS runner. Apps built with the
# iOS 27.1 SDK (Xcode 27.1) fill iPhone Duo's inner display; older SDKs
# get a scaled, letterboxed window there.
set -euo pipefail
best=$(printf '%s\n' /Applications/Xcode_*.app | grep -E 'Xcode_[0-9.]+\.app$' | sort -V | tail -1 || true)
if [ -n "$best" ]; then
  sudo xcode-select -s "$best/Contents/Developer"
fi
xcodebuild -version
swift --version 2>&1 | head -1
xcrun simctl list devicetypes | grep -iE 'duo|fold' || echo "(no iPhone Duo simulator in this Xcode)"
