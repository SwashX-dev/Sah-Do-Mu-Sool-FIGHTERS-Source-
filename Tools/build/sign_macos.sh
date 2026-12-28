#!/usr/bin/env bash
# Signs the app from the inside out and verifies the result. Runs on macOS only.
# Usage: sign_macos.sh <path to .app> [identity]     The default identity "-" is an ad-hoc signature.
# The hardened runtime is on, so only two rights are granted: loading the WebRTC library, and asking the player for the
# microphone (voice chat, off by default). This signature replaces the one from Godot's export, including its rights.
set -euo pipefail
APP="$1"; IDENTITY="${2:--}"
HERE="$(cd "$(dirname "$0")" && pwd)"
TIMESTAMP=(--timestamp=none); [ "$IDENTITY" = "-" ] || TIMESTAMP=(--timestamp)
xattr -cr "$APP"
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -mindepth 1 -maxdepth 1 -print0 | while IFS= read -r -d '' item; do
    codesign --force --options runtime "${TIMESTAMP[@]}" --sign "$IDENTITY" "$item"
  done
fi
codesign --force --options runtime "${TIMESTAMP[@]}" --entitlements "$HERE/entitlements.plist" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
codesign --display --verbose=2 --entitlements - "$APP"
for binary in "$APP"/Contents/MacOS/*; do
  lipo "$binary" -verify_arch arm64 x86_64
  test -x "$binary"
done
python3 "$HERE/package.py" check-macos --app "$APP"
