#!/usr/bin/env bash
# Builds a disk image with the app and a link to Applications. Runs on macOS only.
# Usage: make_dmg.sh <path to .app> <output.dmg>
set -euo pipefail
APP="$1"; OUT="$2"
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$(basename "$APP")"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
for attempt in 1 2 3 4; do   # hdiutil sometimes reports "Resource busy" on build machines
  hdiutil create -volname "Sah Do Mu Sool FIGHTERS" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" && break
  [ "$attempt" = 4 ] && exit 1
  sleep 5
done
hdiutil verify "$OUT"
