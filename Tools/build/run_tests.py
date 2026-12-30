#!/usr/bin/env python3
"""Runs every Source/Tests/**/test_*.gd headless and fails if one fails, prints a script error or hangs.

    python Tools/build/run_tests.py --godot <editor binary> [--jobs 3] [--filter text] [--part 1/3] [--import]

Tools/build/tests.json lists the tests that are not run here, with the reason, and the ones that need arguments or several
runs in a row. --all includes public networking tests and opens windows for the rendering tests.
--part 1/3 runs the first of three groups of about the same length, for build machines that work side by side.

The tests never see a player's profile: they get an empty home folder and, through a temporary Source/override.cfg,
their own user folder name. Some tests refuse to run without that name.
"""
import argparse
import concurrent.futures as futures
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import package

PLAN = json.loads(Path(__file__).with_name("tests.json").read_text(encoding="utf-8"))
SOURCE = Path(__file__).resolve().parents[2] / "Source"
ERRORS = ("SCRIPT ERROR", "Parse Error", "Failed to load script")
OVERRIDE = SOURCE / "override.cfg"
USER_FOLDER = '[application]\nconfig/custom_user_dir_name="SDMS_QA_111_tests"\n'


def run(godot: str, test: Path, limit: int) -> tuple:
    name = test.relative_to(SOURCE).as_posix()
    began = time.time()
    home = tempfile.mkdtemp(prefix="sdms-test-")
    try:
        env = dict(os.environ, APPDATA=home, LOCALAPPDATA=home, USERPROFILE=home, HOME=home,
                   XDG_DATA_HOME=home, XDG_CONFIG_HOME=home, XDG_CACHE_HOME=home)
        output, ok, reason = "", True, ""
        try:
            for extra in PLAN["runs"].get(name, [[]]):
                display = ["--windowed"] if name in PLAN["windowed"] else ["--headless"]
                p = subprocess.run([godot, *display, "--path", str(SOURCE), "-s", "res://" + name, "--"] + extra, env=env,
                                   timeout=limit, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                   encoding="utf-8", errors="replace")
                output += p.stdout
                if p.returncode != 0:
                    ok, reason = False, f"exit code {p.returncode}"
                    break
        except subprocess.TimeoutExpired as e:
            output += e.stdout.decode("utf-8", "replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
            ok, reason = False, "time limit"
    finally:
        shutil.rmtree(home, ignore_errors=True)
    if ok and any(e in output for e in ERRORS):
        ok, reason = False, "script error in the log"
    if ok and any(line.startswith("FAIL") for line in output.splitlines()):
        ok, reason = False, "a check failed"
    return name, ok, reason, output, time.time() - began


def time_limit(test: Path, least: int) -> int:
    """Build machines are slower than the one that measured the times in tests.json."""
    return max(least, 4 * PLAN["seconds"].get(test.relative_to(SOURCE).as_posix(), 0))


def part_of(tests: list, part: str) -> list:
    """The longest tests first, each into the group with the least work so far. The same split on every machine."""
    number, count = (int(x) for x in part.split("/"))
    if not 1 <= number <= count:
        sys.exit("--part needs a value such as 1/3")
    seconds = PLAN["seconds"]
    groups = [[0, []] for _ in range(count)]
    for test in sorted(tests, key=lambda t: (-seconds.get(t.relative_to(SOURCE).as_posix(), 10), t.as_posix())):
        group = min(groups, key=lambda g: g[0])
        group[0] += seconds.get(test.relative_to(SOURCE).as_posix(), 10)
        group[1].append(test)
    return groups[number - 1][1]


def main() -> None:
    sys.stdout.reconfigure(errors="replace")  # Windows consoles cannot show every character
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--filter", default="")
    parser.add_argument("--part", default="", help="for example 2/3")
    parser.add_argument("--timeout", type=int, default=300)
    parser.add_argument("--all", action="store_true")
    parser.add_argument("--import", dest="do_import", action="store_true")
    args = parser.parse_args()
    if args.do_import:
        package.import_project(args.godot, strict=False)
    tests = [t for t in sorted((SOURCE / "Tests").rglob("test_*.gd")) if args.filter in t.as_posix()]
    skipped = [] if args.all else [t for t in tests if t.relative_to(SOURCE).as_posix() in PLAN["skip"]]
    tests = [t for t in tests if t not in skipped]
    if args.part:
        tests = part_of(tests, args.part)
    if not tests:
        sys.exit("no tests found")
    if OVERRIDE.exists():
        sys.exit(f"{OVERRIDE} exists. Remove it first, the tests need their own settings.")
    OVERRIDE.write_text(USER_FOLDER, encoding="utf-8")
    try:
        failed = run_all(args, tests)
    finally:
        OVERRIDE.unlink()
    for t in skipped:
        name = t.relative_to(SOURCE).as_posix()
        print(f"SKIP {name}: {PLAN['skip'][name]}")
    print(f"{len(tests) - failed} of {len(tests)} test files passed, {len(skipped)} skipped")
    sys.exit(1 if failed else 0)


def run_all(args, tests: list) -> int:
    # The collection test measures individual frames and streams six fighter
    # banks. Do not run another Godot process on this runner during that test.
    timing = [t for t in tests if t.relative_to(SOURCE).as_posix() == "Tests/perf/test_load210.gd"]
    regular = [t for t in tests if t not in timing]
    return sum(run_batch(args, batch) for batch in (timing, regular) if batch)


def run_batch(args, tests: list) -> int:
    failed = 0
    with futures.ThreadPoolExecutor(args.jobs) as pool:
        for job in futures.as_completed([pool.submit(run, args.godot, t, time_limit(t, args.timeout)) for t in tests]):
            name, ok, reason, output, seconds = job.result()
            print(f"{'PASS' if ok else 'FAIL'} {name} ({seconds:.1f} s){'' if ok else ' - ' + reason}", flush=True)
            if not ok:
                failed += 1
                print("    " + "\n    ".join(output.splitlines()[-60:]), flush=True)
                if os.environ.get("GITHUB_ACTIONS"):  # shows the reason on the run's summary page
                    lines = [x for x in output.splitlines() if x.startswith("FAIL") or any(e in x for e in ERRORS)]
                    text = "\n".join([reason] + lines[:12] + (output.splitlines()[-6:] if not lines else []))
                    print(f"::error title={name}::" + text.replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)
    return failed


if __name__ == "__main__":
    main()
