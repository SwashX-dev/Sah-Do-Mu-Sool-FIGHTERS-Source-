#!/usr/bin/env bash
# Runs the simulation tests in parallel, then the timing test alone.
# Usage: run_all.sh [-v] [--no-perf]
cd "$(dirname "$0")/../../.." || exit 1
D="$(mktemp -d)"; pids=()
job() { local n="$1" s="$2"; shift 2; Tools/gd.sh test "res://Tests/sim/$s.gd" "$@" >"$D/$n.txt" 2>&1 & pids+=($!); }
job determinism01 test_determinism 0 1; job determinism23 test_determinism 2 3; job determinism456 test_determinism 4 5 6
job stats test_stats; job moves test_moves; job match_a test_match flow bots_a; job match_b test_match bots_b
job smoke test_smoke; job expansion test_expansion; job unarmed test_unarmed; job weapons test_weapon_moves
bad=0; for p in "${pids[@]}"; do wait "$p" || bad=1; done
case "$*" in *--no-perf*) ;; *) job perf test_perf; wait "${pids[-1]}" || bad=1 ;; esac
# A script error can return from one test method without changing Godot's exit status.
if grep -qE 'SCRIPT ERROR:|^ERROR:' "$D"/*.txt; then bad=1; fi
for f in "$D"/*.txt; do echo "== $(basename "$f" .txt)"; if [[ "$*" == *-v* ]]; then grep -v '^$\|^Godot' "$f"; else grep -E 'FAIL|ERROR|WARNING|at:|passed,|average|length seconds' "$f"; fi; done
rm -r "$D"; exit $bad
