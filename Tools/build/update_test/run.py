#!/usr/bin/env python3
"""Tests the real updater end to end on this computer (Windows or macOS).

Builds two small games (1.0.0 and 1.0.1) that contain the real Scripts/update files, installs 1.0.0, serves 1.0.1 from a
local web server that can misbehave, and checks which files end up in the game folder.

    python Tools/build/update_test/run.py --godot <editor binary> [--only name,name] [--jobs 4]

The local server address is accepted only by exports with the custom feature `updater_test`. The scenario
`release_ignores_override` proves that an export without it never contacts the test server.
"""
import argparse
import concurrent.futures as futures
import hashlib
import http.server
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
UPDATE_SCRIPTS = REPO / "Source" / "Scripts" / "update"
MAC = sys.platform == "darwin"
NAME = "SahDoMuSoolFighters"
PACKAGE = "Test-macOS.zip" if MAC else "Test-Windows.zip"

PROJECT = """config_version=5
[application]
config/name="Updater test"
config/version="{version}"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.7", "GL Compatibility")
config/use_custom_user_dir=true
config/custom_user_dir_name="SdmsUpdaterTest"
[autoload]
Updater="*res://Scripts/update/updater.gd"
[rendering]
renderer/rendering_method="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
"""
PRESET = """[preset.0]
name="Test"
platform="{platform}"
runnable=true
custom_features="{features}"
export_filter="all_resources"
include_filter=""
exclude_filter=""
export_path=""
script_export_mode=2
[preset.0.options]
binary_format/embed_pck=false
binary_format/architecture="{arch}"
debug/export_console_wrapper=0
application/bundle_identifier="com.swashx.updatertest"
application/modify_resources=false
codesign/codesign=1
codesign/entitlements/disable_library_validation=true
notarization/notarization=0
"""


def build(godot: str, work: Path, version: str, features: str) -> Path:
    """Exports one test version and returns the folder that holds the game."""
    label = version + ("" if features else "-release")
    project = work / f"project-{label}"
    (project / "Scripts").mkdir(parents=True)
    shutil.copytree(UPDATE_SCRIPTS, project / "Scripts" / "update", ignore=shutil.ignore_patterns("*.uid", "smoke_test.gd"))
    shutil.copy(Path(__file__).with_name("driver.gd"), project / "driver.gd")
    (project / "main.tscn").write_text(
        '[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://driver.gd" id="1"]\n'
        '[node name="Main" type="Node"]\nscript = ExtResource("1")\n', encoding="utf-8")
    (project / "project.godot").write_text(PROJECT.format(version=version), encoding="utf-8")
    (project / "export_presets.cfg").write_text(PRESET.format(
        platform="macOS" if MAC else "Windows Desktop", arch="universal" if MAC else "x86_64", features=features), encoding="utf-8")
    out = work / f"game-{label}"
    out.mkdir()
    target = out / (f"{NAME}.zip" if MAC else f"{NAME}.exe")
    result = subprocess.run([godot, "--headless", "--path", str(project), "--export-release", "Test", str(target)],
                            capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
    if result.returncode or not target.exists() or "SCRIPT ERROR" in result.stdout + result.stderr:
        sys.exit(f"export of {label} failed:\n{result.stdout}\n{result.stderr}")
    if MAC:
        subprocess.run(["ditto", "-x", "-k", str(target), str(out)], check=True)
        target.unlink()
        app = next(out.glob("*.app"))
        if app.name != f"{NAME}.app":
            app = app.rename(out / f"{NAME}.app")
        if not any((app / "Contents" / "Resources").glob("*.pck")):
            sys.exit(f"no game data in {label}:\n{result.stdout}\n{result.stderr}")
        subprocess.run(["codesign", "--force", "--deep", "-s", "-", str(app)], check=True)
    else:
        (out / "Licenses").mkdir()
        (out / "Licenses" / "version.txt").write_text(version)
    return out


def pack(game: Path, target: Path) -> None:
    if MAC:
        subprocess.run(["ditto", "-c", "-k", "--keepParent", str(game / f"{NAME}.app"), str(target)], check=True)
        return
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as z:
        for f in sorted(game.rglob("*")):
            if f.is_file():
                z.write(f, f"{NAME}/{f.relative_to(game).as_posix()}")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def fingerprint(folder: Path) -> dict:
    """Relative path -> content hash, plus link targets and executable bits on macOS."""
    out = {}
    for f in sorted(folder.rglob("*")):
        rel = f.relative_to(folder).as_posix()
        if rel.startswith(".sdms-update"):
            continue
        if f.is_symlink():
            out[rel] = "link:" + os.readlink(f)
        elif f.is_file():
            out[rel] = sha256(f) + (":x" if MAC and os.access(f, os.X_OK) else "")
    return out


class Server:
    """Behaves like the GitHub release pages, including the redirect, with faults on request."""

    def __init__(self, package: Path, fault: str, version: str, minimum: str):
        self.package, self.fault, self.requests = package, fault, []
        self.served = 0
        size, digest = package.stat().st_size, sha256(package)
        if fault == "wrong_hash":
            digest = "0" * 64
        self.manifest = json.dumps({"schema": 1, "version": version, "minimum_version": minimum, "files": {
            "macos" if MAC else "windows": {"name": PACKAGE, "size": size, "sha256": digest}}}).encode()
        outer = self

        class Handler(http.server.BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_):
                pass

            def do_GET(self):
                outer.handle(self)

        self.http = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.http.daemon_threads = True
        self.base = f"http://127.0.0.1:{self.http.server_port}/repo"
        threading.Thread(target=self.http.serve_forever, daemon=True).start()

    def handle(self, h):
        offset_header = h.headers.get("Range", "")
        self.requests.append((h.path, offset_header))
        if h.path == "/repo/releases/latest/download/update.json":
            return self.redirect(h, "/assets/update.json")
        if h.path == "/assets/update.json":
            h.send_response(200)
            h.send_header("Content-Length", str(len(self.manifest)))
            h.end_headers()
            h.wfile.write(self.manifest)
            return None
        if h.path == f"/repo/releases/download/v1.0.1/{PACKAGE}":
            return self.redirect(h, "http://example.com/evil.zip" if self.fault == "bad_redirect" else "/assets/package")
        if h.path == "/assets/package":
            return self.send_package(h, offset_header)
        h.send_response(404)
        h.send_header("Content-Length", "0")
        h.end_headers()
        return None

    @staticmethod
    def redirect(h, target):
        h.send_response(302)
        h.send_header("Location", target)
        h.send_header("Content-Length", "0")
        h.end_headers()

    def send_package(self, h, offset_header):
        size = self.package.stat().st_size
        start = int(offset_header[6:].rstrip("-")) if offset_header else 0
        self.served += 1
        # "interrupted" cuts the first two transfers after a third of the file, without an error.
        stop = min(size, start + size // 3) if self.fault == "interrupted" and self.served <= 2 else size
        h.send_response(206 if start else 200)
        if start:
            h.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
        h.send_header("Content-Length", str(size - start))
        h.end_headers()
        with open(self.package, "rb") as f:
            f.seek(start)
            position = start
            while position < stop:
                data = bytearray(f.read(min(1 << 20, stop - position)))
                if self.fault == "corrupted" and position <= size // 2 < position + len(data):
                    data[size // 2 - position] ^= 0xFF
                try:
                    h.wfile.write(data)
                except OSError:
                    return
                position += len(data)
        if stop < size:
            h.close_connection = True

    def close(self):
        self.http.shutdown()
        self.http.server_close()


# name: (server fault, version expected afterwards, text expected in the log)
SCENARIOS = {
    "success": ("", "1.0.1", "started after update"),
    "interrupted": ("interrupted", "1.0.1", "started after update"),
    "corrupted": ("corrupted", "1.0.0", "damaged"),
    "wrong_hash": ("wrong_hash", "1.0.0", "damaged"),
    "bad_redirect": ("bad_redirect", "1.0.0", "unexpected place"),
    "offline": ("offline", "1.0.0", "Could not check"),
    "up_to_date": ("up_to_date", "1.0.0", "UP_TO_DATE"),
    "mandatory": ("mandatory", "1.0.1", "mandatory=true"),
    "new_version_broken": ("broken", "1.0.0", "did not start"),
    "file_in_use": ("locked", "1.0.0", "in use"),
    "read_only_folder": ("read_only", "1.0.0", "folder"),
    "release_ignores_override": ("", "1.0.0", "UNREACHED"),
}


def set_read_only(folder: Path, on: bool) -> None:
    if MAC:
        folder.chmod(stat.S_IRUSR | stat.S_IXUSR if on else stat.S_IRWXU)
        return
    # Use the Everyone SID on this disposable directory. CI can run as a local
    # administrator whose account name is ambiguous on a domain-joined host.
    user = "*S-1-1-0"
    if on:
        subprocess.run(["icacls", str(folder), "/deny", f"{user}:(WD,AD)"], check=True, capture_output=True)
    else:
        subprocess.run(["icacls", str(folder), "/remove:d", user], check=True, capture_output=True)


def run_scenario(name: str, work: Path, games: dict, packages: dict) -> list:
    fault, expected, needle = SCENARIOS[name]
    problems = []
    source = games["release"] if name == "release_ignores_override" else games["old"]
    place = work / f"run {name} ü"  # a space and a non-ASCII letter, as in real user folders
    install, home = place / "Game", place / "home"
    shutil.copytree(source, install, symlinks=True)
    home.mkdir(parents=True)
    log = place / "log.txt"
    server = Server(packages["broken" if fault == "broken" else "new"], fault,
                    "1.0.0" if fault == "up_to_date" else "1.0.1", "1.0.1" if fault == "mandatory" else "1.0.0")
    if fault == "offline":
        server.close()
    env = dict(os.environ, SDMS_LOG=str(log), SDMS_UPDATE_BASE=server.base, APPDATA=str(home), HOME=str(home))
    exe = install / (f"{NAME}.app/Contents/MacOS" if MAC else f"{NAME}.exe")
    if MAC:
        exe = next(exe.iterdir())
    before = fingerprint(install)
    lock = None
    if fault == "locked":
        lock = open(install / f"{NAME}.pck", "rb") if not MAC else None
    if fault == "read_only":
        set_read_only(install, True)
    began = time.time()
    diagnostics = b""
    try:
        if fault == "read_only":
            try:
                (install / "probe").mkdir()
            except PermissionError:
                pass
            else:
                (install / "probe").rmdir()
                problems.append("the test account could still write to the read-only folder")
        limit = 12 if name == "release_ignores_override" else 110
        try:
            game = subprocess.run([str(exe), "--headless"], env=env, timeout=limit, capture_output=True)
            diagnostics = game.stdout + game.stderr
            if game.returncode:
                problems.append(f"the game exited with code {game.returncode}")
        except subprocess.TimeoutExpired as exc:
            diagnostics = (exc.stdout or b"") + (exc.stderr or b"")
            if name != "release_ignores_override":
                problems.append("the game did not close")
        text = log.read_text(encoding="utf-8") if log.exists() else ""
        if "started after update" in text:
            end = time.time() + 20
            while "closing" not in text and time.time() < end:
                time.sleep(0.2)
                text = log.read_text(encoding="utf-8")
            time.sleep(1.5)
    finally:
        if lock:
            lock.close()
        if fault == "read_only":
            set_read_only(install, False)
        if fault != "offline":
            server.close()
    after = fingerprint(install)
    if name == "release_ignores_override":
        if "1.0.0 state CHECKING" not in text:
            problems.append("the release build did not run the update check")
        if server.requests:
            problems.append(f"the release build contacted the test server: {server.requests}")
    elif needle not in text:
        problems.append(f"expected '{needle}' in the log")
    if expected == "1.0.0" and after != before:
        problems.append("the installed files changed")
    if expected == "1.0.1":
        if after != fingerprint(games["new"]):
            problems.append("the installed files are not the new version")
        if (install / ".sdms-update").exists():
            problems.append("update leftovers were not removed")
    if fault == "interrupted" and not [r for r in server.requests if r[1]]:
        problems.append("the download was not resumed")
    if problems and diagnostics:
        problems.append(diagnostics[-1200:].decode("utf-8", errors="replace"))
    print(f"{'PASS' if not problems else 'FAIL'} {name} ({time.time() - began:.0f} s)", flush=True)
    for p in problems:
        print("   ", p)
    if problems and os.environ.get("GITHUB_ACTIONS"):  # shows the reason on the run's summary page
        text_ = "\n".join(problems + [f"requests: {server.requests}"] + text.splitlines()[-25:])
        print(f"::error title=updater {name}::" + text_[:3500].replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)
    if problems or os.environ.get("SDMS_VERBOSE"):
        print("    log:\n      " + text.replace("\n", "\n      "))
    shutil.rmtree(place, ignore_errors=True)
    return problems


def main() -> None:
    sys.stdout.reconfigure(errors="replace")  # Windows consoles cannot show every character
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--only", default="")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    names = [n for n in args.only.split(",") if n] or list(SCENARIOS)
    if MAC:  # an open file does not stop a rename on macOS
        names = [n for n in names if n != "file_in_use"]
    godot = str(Path(args.godot).resolve())
    work = Path(tempfile.mkdtemp(prefix="sdms-update-"))
    try:
        # Godot stages a macOS ZIP under the project name in its shared temp
        # directory. Concurrent exports of the same name delete each other's .app.
        with futures.ThreadPoolExecutor(1 if MAC else 3) as pool:
            jobs = {"old": pool.submit(build, godot, work, "1.0.0", "updater_test"),
                    "new": pool.submit(build, godot, work, "1.0.1", "updater_test"),
                    "release": pool.submit(build, godot, work, "1.0.0", "")}
            games = {k: j.result() for k, j in jobs.items()}
        packages = {"new": work / "new.zip", "broken": work / "broken.zip"}
        broken = work / "game-broken"
        shutil.copytree(games["new"], broken, symlinks=True)
        pck = next(broken.rglob("*.pck"))
        pck.write_bytes(b"not a game")
        if MAC:
            subprocess.run(["codesign", "--force", "--deep", "-s", "-", str(broken / f"{NAME}.app")], check=True)
        with futures.ThreadPoolExecutor(2) as pool:
            list(pool.map(lambda k: pack(games["new"] if k == "new" else broken, packages[k]), packages))
        with futures.ThreadPoolExecutor(args.jobs) as pool:
            results = list(pool.map(lambda n: run_scenario(n, work, games, packages), names))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    failed = sum(1 for r in results if r)
    print(f"{len(results) - failed} of {len(results)} updater scenarios passed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
