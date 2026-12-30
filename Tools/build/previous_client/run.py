#!/usr/bin/env python3
"""Exercise a published portable client on a fresh GitHub-hosted runner.

After publication, against the real release feed:

    python3 Tools/build/previous_client/run.py --previous 2.2.0 --expected 2.2.1

Before publication, against finished but unpublished files. The folder holds the new zip and its update.json:

    python3 Tools/build/previous_client/run.py --previous 2.2.0 --expected 2.2.1 --candidate dist

Use windows-2025, macos-26-intel or ubuntu-24.04 (2.2.0 is the first Linux client). No editor, token or local install path is needed. Only the OLD zip is fetched
here. The old client's boot screen, updater and installer do the rest. With --candidate the probe points the old
client's own updater at a web server on this machine. Everything after that address is the shipped code.
"""
import argparse
import hashlib
import http.server
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import zipfile


REPO = "SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-"
GAME = "SahDoMuSoolFighters"
MAC = sys.platform == "darwin"
LINUX = sys.platform == "linux"
SYSTEM = "macOS" if MAC else "Linux" if LINUX else "Windows"
RUNNERS = {"Windows": "windows-2025", "macOS": "macos-26-intel", "Linux": "ubuntu-24.04"}
ARCHIVE = f"{GAME}-{SYSTEM}.zip"
# Pin the original binaries independently of the new release and its manifest. A system is listed from its first release on.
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
    "1.1.2": {
        "Windows": "cacee80f830880675502425b4d218a4cb8956edd5dce6036fcd77dc095e4a719",
        "macOS": "e4f4236d17a3dfec3db8112c539e8fc3cab42085f4e7795099b5664c634ef6de",
    },
    "2.0.0": {
        "Windows": "c221b9338935af5299ae0d22c717f040f70ed4b0ee8ee6496a2d421a28dcf980",
        "macOS": "5d61e24c174fe773b9013764db6130633f4acc9e6b869672b1704439f5639e37",
    },
    "2.1.0": {
        "Windows": "cc483ea312d744577073672b7603a12a78de247f68cb475344553def537565cd",
        "macOS": "c603588a9788eeb6092cbe61e73b8773c4a790cb98f18b05abb265b09eacafd6",
    },
    "2.2.0": {
        "Windows": "c0822b560632a6ae6c6e29f72ca72ee76ef93614cb9cf2db52a1ad8db844cbb5",
        "macOS": "366d7479e0e161c68113ed18537f3a689bc51f53c6dc1480a1b083b78cc75009",
        "Linux": "7f5be726741860b7db481082e8a31eeabdb2f02b45ff2cd4be93d1dd73d59e31",
    },
}
UPGRADES = {
    "1.1.0": ("1.0.0",),
    "1.1.1": ("1.1.0", "1.0.0"),
    "1.1.2": ("1.1.1", "1.1.0", "1.0.0"),
    "2.0.0": ("1.1.2", "1.1.1", "1.1.0", "1.0.0"),
    "2.1.0": ("2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"),
    "2.2.0": ("2.1.0", "2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"),
    "2.2.1": ("2.2.0", "2.1.0", "2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"),
}


def plan(version: str) -> dict:
    """The upgrades CI tries for a release, newest previous version first. "rehearsal" runs before anything is published:
    every upgrade on Windows and Linux, and the latest client of each major version on macOS. "live" runs afterwards and
    covers every client published for each system."""
    if not UPGRADES.get(version):
        sys.exit(f"Add {version} and the versions it replaces to UPGRADES in Tools/build/previous_client/run.py")
    older = list(UPGRADES[version])
    mac = {}
    for v in older:
        mac.setdefault(v.split(".")[0], v)

    def jobs(system: str, versions) -> list:
        return [{"os": RUNNERS[system], "previous": v} for v in versions if system in PREVIOUS[v]]

    windows, linux = jobs("Windows", older), jobs("Linux", older)
    return {"previous": older, "rehearsal": windows + jobs("macOS", mac.values()) + linux,
            "live": windows + jobs("macOS", older) + linux}


class Candidate:
    """Serves the unpublished files at the addresses of a GitHub release, with its redirect and resumable downloads."""

    def __init__(self, folder: Path, expected: str):
        self.manifest = (folder / "update.json").read_bytes()
        self.package = folder / ARCHIVE
        entry = json.loads(self.manifest)["files"][SYSTEM.lower()]
        if json.loads(self.manifest)["version"] != expected or entry["name"] != ARCHIVE or entry["size"] != self.package.stat().st_size:
            sys.exit(f"{folder} does not hold the v{expected} package that its update.json describes")
        self.downloads = 0
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_):
                pass

            def do_GET(self):
                outer.answer(self, expected)

        self.http = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.http.daemon_threads = True
        self.base = f"http://127.0.0.1:{self.http.server_port}/{REPO}"
        threading.Thread(target=self.http.serve_forever, daemon=True).start()

    def answer(self, h, expected: str) -> None:
        if h.path == f"/{REPO}/releases/latest/download/update.json":
            h.send_response(200)
            h.send_header("Content-Length", str(len(self.manifest)))
            h.end_headers()
            h.wfile.write(self.manifest)
        elif h.path == f"/{REPO}/releases/download/v{expected}/{ARCHIVE}":
            h.send_response(302)
            h.send_header("Location", "/asset")
            h.send_header("Content-Length", "0")
            h.end_headers()
        elif h.path == "/asset":
            size, wanted = self.package.stat().st_size, h.headers.get("Range", "")
            start = int(wanted[6:].rstrip("-")) if wanted else 0
            self.downloads += 1
            h.send_response(206 if start else 200)
            if start:
                h.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
            h.send_header("Content-Length", str(size - start))
            h.end_headers()
            with self.package.open("rb") as f:
                f.seek(start)
                try:
                    shutil.copyfileobj(f, h.wfile, 1 << 20)
                except OSError:
                    pass  # the game closed the connection and resumes with a new request
        else:
            h.send_error(404)

    def close(self) -> None:
        self.http.shutdown()
        self.http.server_close()


def ubuntu_2404() -> bool:
    if not LINUX:
        return False
    release = platform.freedesktop_os_release()
    return (release.get("ID"), release.get("VERSION_ID")) == ("ubuntu", "24.04")


def runner_temp() -> Path:
    env = os.environ
    supported = ((MAC and platform.mac_ver()[0].startswith("26.")) or ubuntu_2404() or
                 (sys.platform == "win32" and sys.getwindowsversion().build == 26100))
    if not (supported and env.get("GITHUB_ACTIONS") == "true"
            and env.get("RUNNER_ENVIRONMENT") == "github-hosted"
            and env.get("RUNNER_ARCH") == "X64" and env.get("RUNNER_OS") == SYSTEM
            and env.get("GITHUB_REPOSITORY", "").lower() == REPO.lower()
            and env.get("RUNNER_TEMP") and Path(env["RUNNER_TEMP"]).is_absolute()):
        sys.exit("Only available in this repository's GitHub-hosted windows-2025, macos-26-intel or ubuntu-24.04 jobs.")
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
    exe = work / GAME / f"{GAME}{'.x86_64' if LINUX else '.exe'}"
    with zipfile.ZipFile(archive) as package:
        package.extractall(work)
        if LINUX:  # Python drops Unix modes. Give the game exactly what an unzip tool would, not more.
            exe.chmod(package.getinfo(exe.relative_to(work).as_posix()).external_attr >> 16 & 0o777)
    return exe


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""


def observer(exe: Path, profile: str, child_log: Path) -> None:
    driver = Path(__file__).resolve().with_name("driver.gd")
    exe.with_name("override.cfg").write_text(
        f'[application]\nconfig/custom_user_dir_name="{profile}"\n'
        f'[autoload]\nPreviousClientProbe="{driver.as_posix()}"\n'
        f'[debug]\nfile_logging/enable_file_logging=true\nfile_logging/log_path="{child_log.as_posix()}"\n', encoding="utf-8")


def exercise(exe: Path, install: Path, work: Path, previous: str, expected: str, feed: str = "") -> bool:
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
               XDG_DATA_HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_CACHE_HOME=str(home),
               SDMS_PROFILE=profile, SDMS_EVENTS=events.as_posix(),
               SDMS_INSTALL=install.as_posix(), SDMS_PREVIOUS=previous, SDMS_EXPECTED=expected,
               SDMS_SNAPSHOT=(work / "seed.json").as_posix())
    env.pop("SDMS_UPDATE_BASE", None)
    env.pop("SDMS_RECHECK", None)
    env.pop("SDMS_CANDIDATE", None)
    if feed:
        env["SDMS_CANDIDATE"] = feed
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
    console = work / "restart-console.log"
    with console.open("wb") as output:
        result = subprocess.run([exe, "--headless", "--audio-driver", "Dummy", "--log-file", restart],
                                env=dict(env, SDMS_RECHECK="1"), cwd=work, timeout=120,
                                stdout=output, stderr=subprocess.STDOUT)
    print("Second launch exit code", result.returncode, "observer left", exe.with_name("override.cfg").exists())
    print(read(events), read(restart), read(console)[-2500:], flush=True)
    if (result.returncode or "RESTART PASS" not in read(events) or "FAIL " in read(events)
            or "SCRIPT ERROR" in read(restart) + read(console) or exe.with_name("override.cfg").exists()):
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
    print(f"PASS {SYSTEM} portable v{previous} -> v{expected}, {'unpublished candidate' if feed else 'live update'}, "
          "relaunch, restart, profile and smoke")
    return True


def verify(work: Path, previous: str, expected: str, candidate: Path = None) -> None:
    exe = fetch_previous(work, previous)
    install = exe.parents[3] if MAC else exe.parent
    # Release templates disable -s. Load an observer alongside the packaged
    # autoloads without replacing the main scene, updater, executable or PCK.
    if exe.with_name("override.cfg").exists():
        sys.exit("Unexpected configuration override in release archive")
    if candidate:
        server = Candidate(candidate, expected)
        try:
            trial = work / "trial-0"
            trial.mkdir()
            if not exercise(exe, install, trial, previous, expected, server.base):
                sys.exit(f"v{previous} did not discover the v{expected} candidate")
            if not server.downloads:
                sys.exit("the candidate package was never downloaded, so this proves nothing")
        finally:
            server.close()
        return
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
    parser.add_argument("--candidate", type=Path, help="folder with the unpublished zip and its update.json")
    parser.add_argument("--logs", type=Path, help="copy disposable test logs here before cleanup")
    args = parser.parse_args()
    if args.previous not in UPGRADES[args.expected]:
        parser.error("the previous version must be older than the expected release")
    if SYSTEM not in PREVIOUS[args.previous]:
        parser.error(f"v{args.previous} was not published for {SYSTEM}")
    with tempfile.TemporaryDirectory(dir=runner_temp(), prefix="sdms-previous-") as folder:
        work = Path(folder)
        try:
            verify(work, args.previous, args.expected, args.candidate.resolve() if args.candidate else None)
        finally:
            if args.logs:
                for path in work.rglob("*"):
                    if path.is_file() and (path.suffix == ".log" or path.name == "events.txt"):
                        target = args.logs / path.relative_to(work)
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(path, target)


if __name__ == "__main__":
    main()
