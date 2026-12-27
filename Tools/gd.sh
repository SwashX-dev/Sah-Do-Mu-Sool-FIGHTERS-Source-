#!/usr/bin/env bash
# Runs the pinned Godot editor binary against Source/. Serialises imports so parallel runs do not corrupt .godot/.
# Usage: Tools/gd.sh import | Tools/gd.sh test res://Tests/x/test_foo.gd [args] | Tools/gd.sh run [args]
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-$ROOT/../tools/godot/Godot_v4.7.2-stable_win64_console.exe}"
SRC="$ROOT/Source"; command -v cygpath >/dev/null && SRC="$(cygpath -m "$SRC")"
LOCK="$ROOT/../.godot-import.lock"
lock() { for _ in $(seq 1 240); do mkdir "$LOCK" 2>/dev/null && { trap 'rmdir "$LOCK" 2>/dev/null' EXIT; return; }; sleep 1; done; rmdir "$LOCK" 2>/dev/null; mkdir "$LOCK"; trap 'rmdir "$LOCK" 2>/dev/null' EXIT; }
case "${1:-run}" in
  import) lock; "$GODOT" --headless --path "$SRC" --import ;;
  test) shift; s="$1"; shift; "$GODOT" --headless --path "$SRC" -s "$s" -- "$@" ;;
  run) shift; "$GODOT" --path "$SRC" "$@" ;;
  *) "$GODOT" --path "$SRC" "$@" ;;
esac
