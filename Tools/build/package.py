#!/usr/bin/env python3
"""Exports and packages the game. Used by the release workflow and by package_local.ps1. Standard library only.

  package.py version [--tag v1.2.3]                       print the project version, fail if the tag differs or the notes are a draft
  package.py title                                       print the release title used by GitHub and update.json
  package.py import --godot G                             import all assets and check that none is missing
  package.py export --godot G --platform windows --out D  export to D (the game folder, or D/<name>.app)
  package.py zip-windows --game D --out F.zip             portable Windows package
  package.py zip-linux --game D --out F.zip               portable Linux x86_64 package with Unix permissions
  package.py check-size F.zip F.dmg                       stop at 2 GiB, the limit of GitHub and of the updater
  package.py check-macos --app A.app                      identity, version, microphone text and rights of a signed app
  package.py smoke --exe E [--arch arm64]                 start a build with --smoke-test and check the result
  package.py manifest --dir D [--only windows]            write update.json and SHA256SUMS.txt for the files in D
  package.py verify-upload --dir D --assets A.json        compare what GitHub received with SHA256SUMS.txt
"""
import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SOURCE = REPO / "Source"
NAME = "SahDoMuSoolFighters"
TITLE = "Sah Do Mu Sool: FIGHTERS"
BUNDLE_ID = "com.swashx.sahdomusoolfighters"  # Must never change, macOS ties the player's permissions to it.
MICROPHONE = "com.apple.security.device.audio-input"
# GitHub takes only files under 2 GiB, and no published game accepts a larger package. The Windows games also unpack
# each file in one piece, which Godot refuses from 2 GiB on. So this limits every download and every file inside the zip.
MAX_PACKAGE_BYTES = 2147483648
WARN_BYTES = 2000000000
PRESETS = {"windows": "Windows", "macos": "macOS", "linux": "Linux"}
ASSETS = {key: f"{NAME}-{platform}.zip" for key, platform in PRESETS.items()}
PUBLISHED = [f"{NAME}-Setup.exe", ASSETS["windows"], f"{NAME}-macOS.dmg", ASSETS["macos"], ASSETS["linux"]]
ANDROID_APK = NAME + "-Android.apk"
ANDROID_FEED = "android.json"
# Build numbers already on players' phones. Android refuses to install a lower one, and the game ignores an equal one.
ANDROID_PUBLISHED = {"2.2.0": 2020001}
LINUX_EXE = f"{NAME}.x86_64"
LINUX_RTC = "libwebrtc_native.linux.template_release.x86_64.so"
README = """Sah Do Mu Sool: FIGHTERS

Double-click SahDoMuSoolFighters.exe to play. Keep all files in this folder together.
If Windows shows "Windows protected your PC", choose More info, then Run anyway.
The game updates itself when a new version is released.

Licences of the game, Godot Engine, the WebRTC libraries and the fonts are in the Licenses folder.
https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-
"""
LINUX_README = """Sah Do Mu Sool: FIGHTERS for Linux x86_64

Extract the entire ZIP to a folder you own and can write to. From that folder run
./SahDoMuSoolFighters.x86_64

If your archive manager dropped the executable permission, run
chmod +x SahDoMuSoolFighters.x86_64

Keep the data file and WebRTC library beside the game. The game checks for updates on launch.
Licences for the game, Godot, WebRTC and the fonts are in the Licenses folder.
https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-
"""


def fail(message: str, detail: str = "") -> None:
    if os.environ.get("GITHUB_ACTIONS"):  # shows the reason on the run's summary page
        print("::error::" + f"{message}\n{detail[-1500:]}".replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)
    sys.exit(message)


def project_version() -> str:
    m = re.search(r'^config/version="([^"]+)"', (SOURCE / "project.godot").read_text(encoding="utf-8"), re.M)
    if not m or not re.fullmatch(r"\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?", m[1]):
        sys.exit("project.godot has no valid config/version")
    return m[1]


def cmd_version(args) -> None:
    version = project_version()
    if args.tag and args.tag != "v" + version:
        sys.exit(f"The tag is {args.tag} but project.godot says {version}. Change one of them.")
    if f"## {version}" not in (REPO / "CHANGELOG.md").read_text(encoding="utf-8"):
        sys.exit(f"CHANGELOG.md has no section for {version}")
    if args.tag:
        problem = draft_notes(version)
        if problem:
            sys.exit(problem)
    print(version)


def draft_notes(version: str) -> str:
    """The game shows its bundled patch notes after an update only when they are marked as published."""
    file = SOURCE / "Data" / "patch_notes.json"
    releases = json.loads(file.read_text(encoding="utf-8")).get("releases", []) if file.exists() else []
    entry = next((r for r in releases if r.get("version") == version), None)
    if entry is None:
        return f"patch_notes.json has no entry for {version}"
    if entry.get("published") is not True or not re.fullmatch(r"\d{4}-\d\d-\d\d", str(entry.get("release_date"))):
        return f"patch_notes.json still marks {version} as a draft. Set published and release_date."
    return ""


def check_size(label: str, size: int) -> None:
    """Stops before anything is uploaded that GitHub or an installed game would refuse."""
    if size >= MAX_PACKAGE_BYTES:
        fail(f"{label} has {size} bytes. GitHub, the updater and the Windows unpacker need less than 2 GiB "
             f"({MAX_PACKAGE_BYTES} bytes). See Tools/build/textures.py.")
    if size >= WARN_BYTES:
        print(f"::warning::{label} has {size} bytes, close to the 2 GiB limit", flush=True)


def import_targets() -> dict:
    """Every .import file of the project and the files that Godot must have made from it."""
    found = {}
    for folder, folders, files in os.walk(SOURCE):
        if ".gdignore" in files:
            folders.clear()
            continue
        folders[:] = [f for f in folders if not f.startswith(".")]
        for name in files:
            if name.endswith(".import"):
                path = Path(folder) / name
                listed = re.search(r"^dest_files=\[(.*?)\]", path.read_text(encoding="utf-8"), re.M | re.S)
                found[path] = [SOURCE / t for t in re.findall(r'"res://([^"]+)"', listed[1])] if listed else []
    return found


def missing_imports() -> list:
    return [path.relative_to(SOURCE).as_posix() for path, made in import_targets().items() if not all(m.exists() for m in made)]


def import_project(godot: str, strict: bool = True) -> None:
    """Reuse imported resources but always let Godot refresh the checkout's project state."""
    began = time.time()
    # CI restores only imported assets. The first pass can still be initializing editor state or extensions.
    warm = (SOURCE / ".godot" / "imported").is_dir() and not missing_imports()
    for number in range(2):
        p = subprocess.run([godot, "--headless", "--path", str(SOURCE), "--import"], timeout=1500, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
        print(f"import pass {number + 1}: code {p.returncode}, {time.time() - began:.0f} s", flush=True)
        if warm and p.returncode == 0 and not missing_imports():
            break
    detail = "\n".join([l for l in p.stdout.splitlines() if "ERROR" in l or l.lstrip().startswith("at:")][-20:])
    missing = missing_imports()
    if missing:
        fail(f"{len(missing)} files were not imported: " + ", ".join(missing[:8]), detail)
    if p.returncode != 0:
        if strict:
            fail(f"the import ended with code {p.returncode}", detail)
        print(f"warning: the import ended with code {p.returncode}, but every file is there\n{detail}", flush=True)
    made = {m for files in import_targets().values() for m in files}
    print(f"imported files: {len(made)}, {sum(m.stat().st_size for m in made) / 1e6:.0f} MB", flush=True)


def cmd_import(args) -> None:
    import_project(args.godot, strict=not args.keep_going)


def cmd_check_size(args) -> None:
    for name in args.files:
        check_size(Path(name).name, Path(name).stat().st_size)
        print(name, Path(name).stat().st_size, "bytes")


def release_config() -> dict:
    return json.loads(Path(__file__).with_name("release.json").read_text(encoding="utf-8"))


def release_title(version: str) -> str:
    return release_config().get("titles", {}).get(version, f"{TITLE} v{version}")


def cmd_title(_args) -> None:
    print(release_title(project_version()))


def cmd_export(args) -> None:
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    mac = args.platform == "macos"
    linux = args.platform == "linux"
    if any(out.iterdir()):
        sys.exit(f"{out} is not empty")
    target = out / (f"{NAME}.zip" if mac else LINUX_EXE if linux else f"{NAME}.exe")
    command = [args.godot, "--headless", "--path", str(SOURCE), "--export-release", PRESETS[args.platform], str(target)]
    p = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    lines = [l for l in p.stdout.splitlines() if re.search(r"^(SCRIPT |USER )?(ERROR|WARNING)|^\s+at:", l)]
    print("\n".join(lines[-60:]))
    if p.returncode != 0 or not target.exists():
        if mac and "import_etc2_astc=true" not in (SOURCE / "project.godot").read_text(encoding="utf-8"):
            print("A universal macOS export needs textures/vram_compression/import_etc2_astc=true in project.godot.")
        fail(f"export failed with code {p.returncode}", "\n".join(lines[-12:]))
    if re.search(r"SCRIPT ERROR|Failed to load script|Failed loading resource|Error importing", p.stdout) and not args.allow_errors:
        fail("the project has errors", "\n".join(l for l in lines if "ERROR" in l or "at:" in l)[-1500:])
    if mac:
        unpack_mac(target, out)
    else:
        rtc = LINUX_RTC if linux else "libwebrtc_native.windows.template_release.x86_64.dll"
        for needed in (f"{NAME}.pck", rtc):
            if not (out / needed).is_file() or not (out / needed).stat().st_size:
                sys.exit(f"the export has no {needed}")
        check_size(f"{NAME}.pck", (out / f"{NAME}.pck").stat().st_size)
        shutil.copytree(SOURCE / "Licenses", out / "Licenses")
        for text in (SOURCE / "Assets" / "Fonts").glob("OFL-*.txt"):
            shutil.copy(text, out / "Licenses")
        if linux:
            target.chmod(0o755)
            (out / "README.txt").write_text(LINUX_README, encoding="utf-8", newline="\n")
        else:
            (out / "README.txt").write_text(README, encoding="utf-8", newline="\r\n")
    print("exported", args.platform, "to", out)


def unpack_mac(archive: Path, out: Path) -> None:
    """Godot names the bundle after the project. Published bundles always have the same name."""
    # A compressed ZIP or DMG can fit even when the game data inside it is over the limit.
    with zipfile.ZipFile(archive) as source:
        packs = [entry for entry in source.infolist() if entry.filename.endswith(".pck")]
        if not packs:
            fail("the macOS export has no .pck")
        for entry in packs:
            check_size(entry.filename, entry.file_size)
    if sys.platform == "darwin":
        subprocess.run(["ditto", "-x", "-k", str(archive), str(out)], check=True)
        archive.unlink()
        app = next(out.glob("*.app"))
        app.rename(out / f"{NAME}.app")
        return
    # Windows cannot store executable bits, so the bundle stays inside the zip, with only the folder name changed.
    renamed = archive.with_suffix(".tmp")
    with zipfile.ZipFile(archive) as source, zipfile.ZipFile(renamed, "w", zipfile.ZIP_DEFLATED) as target:
        for info in source.infolist():
            data = source.read(info)
            info.filename = re.sub(r"^[^/]+\.app/", f"{NAME}.app/", info.filename)
            target.writestr(info, data)
    renamed.replace(out / ASSETS["macos"])
    archive.unlink()


def check_linux(game: Path) -> None:
    for name in (LINUX_EXE, LINUX_RTC, f"{NAME}.pck", "README.txt", "Licenses/game.txt", "Licenses/webrtc_webrtc-native.txt"):
        path = game / name
        if not path.is_file() or not path.stat().st_size:
            fail(f"the Linux package has no {name}")
        if name in (LINUX_EXE, LINUX_RTC):
            with path.open("rb") as f:
                header = f.read(20)
            if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\x3e\x00":
                fail(f"{name} is not a 64-bit x86 Linux ELF file")


def cmd_zip(args) -> None:
    game, out = Path(args.game), Path(args.out)
    linux = args.command == "zip-linux"
    if linux:
        check_linux(game)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for f in sorted(game.rglob("*")):
            if f.is_symlink():
                fail(f"unexpected symbolic link in portable package: {f}")
            if f.is_file():
                check_size(f.name, f.stat().st_size)
                # The game data is compressed already. A higher level only costs minutes.
                z.write(f, f"{NAME}/{f.relative_to(game).as_posix()}", compresslevel=1 if f.suffix == ".pck" else 6)
                if linux:
                    # The central directory is written at close. Set Unix mode even for cross-exports from Windows.
                    entry = z.infolist()[-1]
                    entry.create_system = 3
                    entry.external_attr = (stat.S_IFREG | (0o755 if f == game / LINUX_EXE else 0o644)) << 16
    print(out, out.stat().st_size, "bytes")
    check_size(out.name, out.stat().st_size)


def macos_problems(info: dict, rights: dict, version: str) -> list:
    """What would keep a finished app from being the same app for macOS, or from asking for the microphone."""
    problems = []
    for key, expected in (("CFBundleIdentifier", BUNDLE_ID), ("CFBundleShortVersionString", version), ("CFBundleVersion", version)):
        if info.get(key) != expected:
            problems.append(f"{key} is {info.get(key)!r}, expected {expected!r}")
    if not str(info.get("NSMicrophoneUsageDescription", "")).strip():
        problems.append("Info.plist does not say why the game asks for the microphone, macOS would close the game")
    if rights.get(MICROPHONE) is not True:
        problems.append(f"the signature lacks {MICROPHONE}, macOS would silently refuse the microphone")
    if rights.get("com.apple.security.cs.disable-library-validation") is not True:
        problems.append("the signature lacks disable-library-validation, the WebRTC library would not load")
    extra = set(rights) - {MICROPHONE, "com.apple.security.cs.disable-library-validation"}
    if extra:
        problems.append("the signature grants more than the game needs: " + ", ".join(sorted(extra)))
    return problems


def cmd_check_macos(args) -> None:
    app = Path(args.app)
    info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
    signed = subprocess.run(["codesign", "--display", "--entitlements", "-", "--xml", str(app)], stdout=subprocess.PIPE, check=True)
    problems = macos_problems(info, plistlib.loads(signed.stdout) if signed.stdout.strip() else {}, project_version())
    if problems:
        fail("the macOS app is not ready", "\n".join(problems))
    print(f"PASS {app.name}: {info['CFBundleIdentifier']} {info['CFBundleShortVersionString']}, microphone text and rights")


def cmd_smoke(args) -> None:
    exe = str(Path(args.exe).resolve())
    folder = tempfile.mkdtemp(prefix="sdms-smoke-")
    try:
        log = Path(folder) / "smoke.log"
        display = [] if args.window else ["--headless"]
        if args.window and sys.platform == "darwin" and os.environ.get("GITHUB_ACTIONS") == "true":
            # The hosted Intel Mac renders entirely on its CPU. Exercise all
            # screens at a small window size with a deterministic frame clock.
            # This verifies packaged rendering, not real-time performance.
            # Draw once per six physics ticks on the software renderer.
            # Keep all screens, transitions and 200 ticks in each match.
            display = ["--windowed", "--resolution", "384x216", "--fixed-fps", "10", "--disable-vsync"]
        command = [exe, *display, "--log-file", str(log), "--", "--smoke-test"]
        if "--fixed-fps" in display:
            command.append("--software-window")
        env = dict(os.environ, HOME=folder, USERPROFILE=folder, APPDATA=folder, LOCALAPPDATA=folder,
                   XDG_DATA_HOME=folder, XDG_CONFIG_HOME=folder, XDG_CACHE_HOME=folder)
        try:
            # Intel hosted Macs use Apple's software renderer for windowed checks.
            limit = 1800 if args.window and sys.platform == "darwin" else 480
            if "--software-window" in command:
                # Hosted Macs sometimes remain in the software GL driver for
                # minutes. Record the app's main stack before the runner kills it.
                with subprocess.Popen(command, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as app:
                    try:
                        for interval in (300, 600):
                            try:
                                app.wait(timeout=interval)
                                break
                            except subprocess.TimeoutExpired:
                                trace = Path(folder) / "stack.txt"
                                try:
                                    subprocess.run(["sample", str(app.pid), "2", "-file", str(trace)],
                                                   timeout=35, check=False)
                                except (OSError, subprocess.TimeoutExpired):
                                    print("No stack sample available", flush=True)
                                    continue
                                if trace.exists():
                                    print(trace.read_text(errors="replace").partition("Call graph:")[2][:4500], flush=True)
                        code = app.wait(timeout=limit - 900)
                    finally:
                        if app.poll() is None:
                            app.kill()
            else:
                code = subprocess.run(command, env=env, timeout=limit, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        except subprocess.TimeoutExpired:
            code = "time limit"
        text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else "(no log)"
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    print(text)
    if code != 0 or "SMOKE PASS" not in text.splitlines() or "SCRIPT ERROR" in text or "SMOKE FAIL" in text:
        fail(f"smoke test failed, exit code {code}", text)
    if args.arch:
        platform = {"win32": "Windows", "darwin": "macOS", "linux": "Linux"}[sys.platform]
        expected = f"SMOKE start: version {project_version()}, {platform} {args.arch}, release"
        if expected not in text.splitlines():
            fail(f"the game did not report {expected}", text)


def android_version_code(version: str) -> int:
    """2.2.1 is 2020101. A pre-release ends in 00, so the finished version always installs over it."""
    numbers, _, suffix = version.partition("-")
    major, minor, patch = map(int, numbers.split("."))
    if minor > 99 or patch > 99:
        sys.exit(f"{version} does not fit the Android build number")
    code = (major * 10000 + minor * 100 + patch) * 100 + (0 if suffix else 1)
    newest = max(ANDROID_PUBLISHED.values())
    if code <= newest:
        sys.exit(f"Android build {code} would not update the published build {newest}")
    return code


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def changelog_section(version: str) -> str:
    text = (REPO / "CHANGELOG.md").read_text(encoding="utf-8")
    m = re.search(rf"^## {re.escape(version)}\b[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    return m[1].strip() if m else ""


def cmd_manifest(args) -> None:
    """--only describes a single update package, for trying the update out before the other files exist."""
    folder, version = Path(args.dir), project_version()
    assets = {args.only: ASSETS[args.only]} if args.only else ASSETS
    names = list(assets.values()) if args.only else PUBLISHED
    missing = [n for n in names if not (folder / n).is_file()]
    if missing:
        sys.exit("missing files: " + ", ".join(missing))
    empty = [n for n in names if (folder / n).stat().st_size == 0]
    if empty:
        sys.exit("empty files: " + ", ".join(empty))
    for name in names:
        check_size(name, (folder / name).stat().st_size)
    minimum = release_config()["minimum_version"]
    if minimum == "same":
        minimum = version
    if minimum != version:
        sys.exit("the online minimum must match this release's version")
    title, notes = release_title(version), changelog_section(version)
    if not notes:
        sys.exit(f"CHANGELOG.md has no release notes for {version}")
    # Old clients display the first notes line; they ignore extra manifest keys.
    if not title.strip() or len(title) > 64 or title.splitlines() != [title]:
        sys.exit("the update prompt needs a single-line title of at most 64 characters")
    if notes.splitlines()[0].strip() != title:
        notes = title + "\n\n" + notes
    if len(notes) > 4000:
        sys.exit("the update notes exceed the existing clients' 4000-character limit")
    # Hash each large archive once. The workflow independently verifies the
    # resulting checksum file against the assets immediately before publishing.
    digests = {name: sha256(folder / name) for name in names}
    files = {key: {"name": name, "size": (folder / name).stat().st_size, "sha256": digests[name]} for key, name in assets.items()}
    manifest = {"schema": 1, "version": version, "minimum_version": minimum, "title": title, "notes": notes, "files": files}
    (folder / "update.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    if not args.only and (folder / ANDROID_APK).is_file():
        apk = folder / ANDROID_APK
        digests[apk.name] = sha256(apk)
        entry = {"name": apk.name, "size": apk.stat().st_size, "sha256": digests[apk.name],
                 "version_code": android_version_code(version)}
        android = {**manifest, "files": {"android": entry}}
        (folder / ANDROID_FEED).write_text(json.dumps(android, indent=2) + "\n", encoding="utf-8", newline="\n")
        digests[ANDROID_FEED] = sha256(folder / ANDROID_FEED)
    if not args.only:
        digests["update.json"] = sha256(folder / "update.json")
        (folder / "SHA256SUMS.txt").write_text(
            "".join(f"{digest}  {name}\n" for name, digest in digests.items()), encoding="utf-8", newline="\n")
    print((folder / "update.json").read_text(encoding="utf-8"))


def upload_problems(folder: Path, assets: list) -> list:
    """Compares GitHub's list of uploaded files with the local ones, so a draft with a broken upload stays a draft."""
    lines = (folder / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines()
    expected = {n: d for d, n in (line.split("  ") for line in lines)}
    required = {*PUBLISHED, "update.json"}
    if (folder / ANDROID_APK).exists() or (folder / ANDROID_FEED).exists():
        required.update((ANDROID_APK, ANDROID_FEED))
    if len(expected) != len(lines) or set(expected) != required:
        return ["SHA256SUMS.txt must cover every package and update feed exactly once"]
    expected["SHA256SUMS.txt"] = sha256(folder / "SHA256SUMS.txt")
    found = {a["name"]: a for a in assets}
    if len(found) != len(assets):
        return ["duplicate release asset names"]
    problems = [f"{n} was not uploaded" for n in sorted(set(expected) - set(found))]
    problems += [f"{n} does not belong in the release" for n in sorted(set(found) - set(expected))]
    for name in sorted(set(expected) & set(found)):
        size = (folder / name).stat().st_size
        if found[name].get("state") != "uploaded" or found[name].get("size") != size:
            problems.append(f"{name}: GitHub has {found[name].get('size')} bytes ({found[name].get('state')}), expected {size}")
        digest = found[name].get("digest")
        if digest and digest != "sha256:" + expected[name]:
            problems.append(f"{name}: GitHub has {digest}, expected sha256:{expected[name]}")
        elif not digest:
            print(f"GitHub gave no digest for {name}. Checking its bytes in the draft download step.", flush=True)
    return problems


def cmd_verify_upload(args) -> None:
    assets = json.loads(Path(args.assets).read_text(encoding="utf-8"))
    problems = upload_problems(Path(args.dir), assets["assets"])
    if problems:
        fail("the upload is not complete, the release stays a draft", "\n".join(problems))
    print(f"PASS all {len(assets['assets'])} uploaded files match")


def main() -> None:
    sys.stdout.reconfigure(errors="replace")  # Windows consoles cannot show every character
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("version")
    p.add_argument("--tag", default="")
    p.set_defaults(run=cmd_version)
    p = sub.add_parser("title")
    p.set_defaults(run=cmd_title)
    p = sub.add_parser("import")
    p.add_argument("--godot", required=True)
    p.add_argument("--keep-going", action="store_true", help="only warn about an error code when every file was imported")
    p.set_defaults(run=cmd_import)
    p = sub.add_parser("check-size")
    p.add_argument("files", nargs="+")
    p.set_defaults(run=cmd_check_size)
    p = sub.add_parser("check-macos")
    p.add_argument("--app", required=True)
    p.set_defaults(run=cmd_check_macos)
    p = sub.add_parser("verify-upload")
    p.add_argument("--dir", required=True)
    p.add_argument("--assets", required=True)
    p.set_defaults(run=cmd_verify_upload)
    p = sub.add_parser("export")
    p.add_argument("--godot", required=True)
    p.add_argument("--platform", choices=list(PRESETS), required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--allow-errors", action="store_true", help="for trying out an unfinished project")
    p.set_defaults(run=cmd_export)
    for name in ("zip-windows", "zip-linux"):
        p = sub.add_parser(name)
        p.add_argument("--game", required=True)
        p.add_argument("--out", required=True)
        p.set_defaults(run=cmd_zip)
    p = sub.add_parser("smoke")
    p.add_argument("--exe", required=True)
    p.add_argument("--window", action="store_true")
    p.add_argument("--arch", default="", help="the processor the game has to run on, arm64 or x86_64")
    p.set_defaults(run=cmd_smoke)
    p = sub.add_parser("manifest")
    p.add_argument("--dir", required=True)
    p.add_argument("--only", choices=list(ASSETS))
    p.set_defaults(run=cmd_manifest)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
