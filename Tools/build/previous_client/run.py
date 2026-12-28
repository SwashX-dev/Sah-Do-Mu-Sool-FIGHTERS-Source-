#!/usr/bin/env python3
"""Exercise the published portable client on a fresh GitHub-hosted runner.

    python3 Tools/build/previous_client/run.py --previous 1.1.1 --expected 1.1.2

Use windows-2025 or macos-15-intel after publication. No editor, token, local
install path or alternate release feed is needed. Only the OLD zip is fetched
here. The old client's boot screen, updater and installer do the rest.
"""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import zipfile


REPO = "SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-"
GAME = "SahDoMuSoolFighters"
MAC = sys.platform == "darwin"
SYSTEM = "macOS" if MAC else "Windows"
ARCHIVE = f"{GAME}-{SYSTEM}.zip"
# Pin the original binaries independently of the new release and its manifest.
PREVIOUS = {
    "1.0.0": {
        "Windows": "5ae9b569259f749a933df89b1ef05028fd1d2b3278c4c40ffa130163eca5fe6a",
        "macOS": "35603a68f2043cb3203e97f68779d71e79a161c3e5b8040d0ac208394801e29c",
    },
    "1.1.0": {
        "Windows": "038fe9ac4d1d50bf34082f15b3d34f6f2b7e06a9532ed84b58a957388a6baff0",
        "macOS": "06abe26dd351e9a31b99c9c5c37123e395067b56d93d1e512975a96080ca758c",
    },
    "1.1.1": {
        "Windows": "0f54763afae0f3337a768e728e7a6a20e2319e5b3a8a4fdf954fdaf4deeb9028",
        "macOS": "94ca3d7d88060715c55faba2ab855484f10aeb18489c77f478ead3649993c72a",
    },
}
UPGRADES = {
    "1.1.0": ("1.0.0",),
    "1.1.1": ("1.1.0", "1.0.0"),
    "1.1.2": ("1.1.1", "1.1.0", "1.0.0"),
}


def runner_temp() -> Path:
    env = os.environ
    supported = ((MAC and platform.mac_ver()[0].startswith("15.")) or
                 (sys.platform == "win32" and sys.getwindowsversion().build == 26100))
    if not (supported and env.get("GITHUB_ACTIONS") == "true"
            and env.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and env.get("RUNNER_ARCH") == "X64" and env.get("RUNNER_OS") == SYSTEM
            and env.get("GITHUB_REPOSITORY", "").lower() == REPO.lower()
            and env.get("RUNNER_TEMP") and Path(env["RUNNER_TEMP"]).is_absolute()):
        sys.exit("Only available in this repository's GitHub-hosted windows-2025 or macos-15-intel jobs.")
    return Path(env["RUNNER_TEMP"]).resolve(strict=True)


def verify_mac(install: Path) -> None:
    if MAC:
        subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", install / f"{GAME}.app"],
                       check=True, timeout=60)


def fetch_previous(work: Path, version: str) -> Path:
    url = f"https://github.com/{REPO}/releases/download/v{version}/{ARCHIVE}"
    print("Downloading", url, flush=True)
    archive = work / ARCHIVE
    digest = hashlib.sha256()
    with urllib.request.urlopen(url, timeout=90) as response, archive.open("xb") as output:
        for block in iter(lambda: response.read(1024 * 1024), b""):
            digest.update(block)
            output.write(block)
    if digest.hexdigest() != PREVIOUS[version][SYSTEM]:
        sys.exit(f"Refusing to run {ARCHIVE} with unexpected SHA-256 {digest.hexdigest()}")
    print("Verified v" + version, digest.hexdigest(), flush=True)
    if MAC:
        install = work / "Applications"
        subprocess.run(["/usr/bin/ditto", "-x", "-k", archive, install], check=True, timeout=90)
        verify_mac(install)
        exe, = (install / f"{GAME}.app/Contents/MacOS").iterdir()
        return exe
    with zipfile.ZipFile(archive) as package:
        package.extractall(work)
    return work / GAME / f"{GAME}.exe"


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""


def observer(exe: Path, profile: str, child_log: Path) -> None:
    driver = Path(__file__).resolve().with_name("driver.gd")
    exe.with_name("override.cfg").write_text(
        f'[application]\nconfig/custom_user_dir_name="{profile}"\n'
        f'[autoload]\nPreviousClientProbe="{driver.as_posix()}"\n'
        f'[debug]\nfile_logging/enable_file_logging=true\nfile_logging/log_path="{child_log.as_posix()}"\n', encoding="utf-8")


def exercise(exe: Path, install: Path, work: Path, previous: str, expected: str) -> bool:
    # The 1.0.0 installer passes only the handshake to the new process. Give
    # both processes the same empty home instead of passing --profile to one.
    home = work / "home"
    home.mkdir()
    # Godot may use OS profile APIs rather than APPDATA or HOME. Give both
    # processes a fresh application directory as well, including each retry.
    profile = f"{install.parent.name}-{work.name}"
    child_log = work / "relaunch.log"
    observer(exe, profile, child_log)
    events = work / "events.txt"
    env = dict(os.environ, HOME=str(home), USERPROFILE=str(home), APPDATA=str(home),
               LOCALAPPDATA=str(home), TEMP=str(home), TMP=str(home), TMPDIR=str(home),
               SDMS_PROFILE=profile, SDMS_EVENTS=events.as_posix(),
               SDMS_INSTALL=install.as_posix(), SDMS_PREVIOUS=previous, SDMS_EXPECTED=expected,
               SDMS_SNAPSHOT=(work / "seed.json").as_posix())
    env.pop("SDMS_UPDATE_BASE", None)
    env.pop("SDMS_RECHECK", None)
    log = work / "previous.log"
    try:
        with (work / "console.log").open("wb") as console:
            result = subprocess.run([exe, "--headless", "--audio-driver", "Dummy", "--log-file", log], cwd=work,
                                    env=env, timeout=480, stdout=console, stderr=subprocess.STDOUT)
            if result.returncode == 2 and "RETRY " in read(events) and "SCRIPT ERROR" not in read(log):
                return False
            if result.returncode:
                sys.exit(f"Previous client exited with code {result.returncode}")
            # The updater itself starts a second, independent process.
            until = time.monotonic() + 80
            while time.monotonic() < until:
                trace = read(events)
                if "FAIL " in trace or "RELAUNCH PASS" in trace:
                    break
                time.sleep(0.25)
        trace = read(events)
        if ("FAIL " in trace or "RELAUNCH PASS" not in trace or "INSTALLING" not in trace
                or "SCRIPT ERROR" in read(log) + read(child_log) + read(work / "console.log")
                or (install / ".sdms-update").exists() or exe.with_name("override.cfg").exists()):
            sys.exit("The previous client did not complete a clean upgrade and profile reload")
    finally:
        print(read(events), flush=True)
        print(read(log)[-2500:], read(child_log)[-2500:], read(work / "console.log")[-2500:], flush=True)

    # Restart once more, using the exact migrated profile, to prove persistence
    # after the handshake process exits. The observer removes itself again.
    observer(exe, profile, child_log)
    restart = work / "restart.log"
    result = subprocess.run([exe, "--headless", "--audio-driver", "Dummy", "--log-file", restart],
                            env=dict(env, SDMS_RECHECK="1"), cwd=work, timeout=120,
                            stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
    print(read(events), read(restart), flush=True)
    if (result.returncode or "RESTART PASS" not in read(events) or "FAIL " in read(events)
            or "SCRIPT ERROR" in read(restart) or exe.with_name("override.cfg").exists()):
        sys.exit("The upgraded profile failed the second launch and repeated-load check")
    verify_mac(install)
    smoke = work / "smoke.log"
    code = subprocess.run([exe, "--headless", "--audio-driver", "Dummy", "--log-file", smoke, "--", "--smoke-test"],
                          env=env, cwd=work, timeout=300, stdout=subprocess.DEVNULL,
                          stderr=subprocess.STDOUT).returncode
    output = read(smoke)
    print(output, flush=True)
    if (code or f"SMOKE start: version {expected}, {SYSTEM} " not in output
            or "SMOKE PASS" not in output or "SCRIPT ERROR" in output):
        sys.exit(f"The upgraded game failed the v{expected} smoke check, exit code {code}")
    print(f"PASS {SYSTEM} portable v{previous} -> v{expected}, live update, relaunch, restart, profile and smoke")
    return True


def verify(work: Path, previous: str, expected: str) -> None:
    exe = fetch_previous(work, previous)
    install = exe.parents[3] if MAC else exe.parent
    # Release templates disable -s. Load an observer alongside the packaged
    # autoloads without replacing the main scene, updater, executable or PCK.
    if exe.with_name("override.cfg").exists():
        sys.exit("Unexpected configuration override in release archive")
    # GitHub's latest redirect may still be catching up. Only retry an initial
    # feed check, never a failed download, installation or profile assertion.
    for attempt, delay in enumerate((0, 10, 20, 40)):
        time.sleep(delay)
        trial = work / f"trial-{attempt}"
        trial.mkdir()
        if exercise(exe, install, trial, previous, expected):
            return
    sys.exit(f"The previous client could not discover v{expected} after four launches")


def main() -> None:
    sys.stdout.reconfigure(errors="replace")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--previous", required=True, choices=PREVIOUS)
    parser.add_argument("--expected", required=True, choices=UPGRADES)
    parser.add_argument("--logs", type=Path, help="copy disposable test logs here before cleanup")
    args = parser.parse_args()
    if args.previous not in UPGRADES[args.expected]:
        parser.error("the previous version must be older than the expected release")
    with tempfile.TemporaryDirectory(dir=runner_temp(), prefix="sdms-previous-") as folder:
        work = Path(folder)
        try:
            verify(work, args.previous, args.expected)
        finally:
            if args.logs:
                for path in work.rglob("*"):
                    if path.is_file() and (path.suffix == ".log" or path.name == "events.txt"):
                        target = args.logs / path.relative_to(work)
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(path, target)


if __name__ == "__main__":
    main()
