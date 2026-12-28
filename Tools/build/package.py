#!/usr/bin/env python3
"""Exports and packages the game. Used by the release workflow and by package_local.ps1. Standard library only.

  package.py version [--tag v1.2.3]                       print the project version, fail if the tag differs
  package.py title                                       print the release title used by GitHub and update.json
  package.py export --godot G --platform windows --out D  export to D (the game folder, or D/<name>.app)
  package.py zip-windows --game D --out F.zip             portable package
  package.py smoke --exe E                                start a build with --smoke-test and check the result
  package.py manifest --dir D                             write update.json and SHA256SUMS.txt for the files in D
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SOURCE = REPO / "Source"
NAME = "SahDoMuSoolFighters"
TITLE = "Sah Do Mu Sool: FIGHTERS"
MAX_PACKAGE_BYTES = 2147483648  # The existing clients' update manifest limit.
ASSETS = {"windows": f"{NAME}-Windows.zip", "macos": f"{NAME}-macOS.zip"}
PUBLISHED = [f"{NAME}-Setup.exe", f"{NAME}-Windows.zip", f"{NAME}-macOS.dmg", f"{NAME}-macOS.zip"]
README = """Sah Do Mu Sool: FIGHTERS

Double-click SahDoMuSoolFighters.exe to play. Keep all files in this folder together.
If Windows shows "Windows protected your PC", choose More info, then Run anyway.
The game updates itself when a new version is released.

Licences of the game, Godot Engine, the WebRTC libraries and the fonts are in the Licenses folder.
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
    print(version)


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
    if any(out.iterdir()):
        sys.exit(f"{out} is not empty")
    target = out / (f"{NAME}.zip" if mac else f"{NAME}.exe")
    command = [args.godot, "--headless", "--path", str(SOURCE), "--export-release", "macOS" if mac else "Windows", str(target)]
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
        for needed in (f"{NAME}.pck", "libwebrtc_native.windows.template_release.x86_64.dll"):
            if not (out / needed).exists():
                sys.exit(f"the export has no {needed}")
        shutil.copytree(SOURCE / "Licenses", out / "Licenses")
        for text in (SOURCE / "Assets" / "Fonts").glob("OFL-*.txt"):
            shutil.copy(text, out / "Licenses")
        (out / "README.txt").write_text(README, encoding="utf-8", newline="\r\n")
    print("exported", args.platform, "to", out)


def unpack_mac(archive: Path, out: Path) -> None:
    """Godot names the bundle after the project. Published bundles always have the same name."""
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


def cmd_zip_windows(args) -> None:
    game, out = Path(args.game), Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for f in sorted(game.rglob("*")):
            if f.is_file():
                z.write(f, f"{NAME}/{f.relative_to(game).as_posix()}")
    print(out, out.stat().st_size, "bytes")


def cmd_smoke(args) -> None:
    exe = str(Path(args.exe).resolve())
    folder = tempfile.mkdtemp(prefix="sdms-smoke-")
    try:
        log = Path(folder) / "smoke.log"
        command = [exe] + ([] if args.window else ["--headless"]) + ["--log-file", str(log), "--", "--smoke-test"]
        try:
            code = subprocess.run(command, timeout=300, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        except subprocess.TimeoutExpired:
            code = "time limit"
        text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else "(no log)"
    finally:
        shutil.rmtree(folder, ignore_errors=True)
    print(text)
    if code != 0 or "SMOKE PASS" not in text or "SCRIPT ERROR" in text:
        fail(f"smoke test failed, exit code {code}", text)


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
    folder, version = Path(args.dir), project_version()
    missing = [n for n in PUBLISHED if not (folder / n).is_file()]
    if missing:
        sys.exit("missing files: " + ", ".join(missing))
    empty = [n for n in PUBLISHED if (folder / n).stat().st_size == 0]
    if empty:
        sys.exit("empty files: " + ", ".join(empty))
    if any((folder / name).stat().st_size > MAX_PACKAGE_BYTES for name in ASSETS.values()):
        sys.exit("an update package exceeds the existing clients' 2 GiB limit")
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
    digests = {name: sha256(folder / name) for name in PUBLISHED}
    files = {key: {"name": name, "size": (folder / name).stat().st_size, "sha256": digests[name]} for key, name in ASSETS.items()}
    manifest = {"schema": 1, "version": version, "minimum_version": minimum, "title": title, "notes": notes, "files": files}
    (folder / "update.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
    digests["update.json"] = sha256(folder / "update.json")
    (folder / "SHA256SUMS.txt").write_text(
        "".join(f"{digest}  {name}\n" for name, digest in digests.items()), encoding="utf-8", newline="\n")
    print((folder / "update.json").read_text(encoding="utf-8"))


def main() -> None:
    sys.stdout.reconfigure(errors="replace")  # Windows consoles cannot show every character
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("version")
    p.add_argument("--tag", default="")
    p.set_defaults(run=cmd_version)
    p = sub.add_parser("title")
    p.set_defaults(run=cmd_title)
    p = sub.add_parser("export")
    p.add_argument("--godot", required=True)
    p.add_argument("--platform", choices=["windows", "macos"], required=True)
    p.add_argument("--out", required=True)
    p.add_argument("--allow-errors", action="store_true", help="for trying out an unfinished project")
    p.set_defaults(run=cmd_export)
    p = sub.add_parser("zip-windows")
    p.add_argument("--game", required=True)
    p.add_argument("--out", required=True)
    p.set_defaults(run=cmd_zip_windows)
    p = sub.add_parser("smoke")
    p.add_argument("--exe", required=True)
    p.add_argument("--window", action="store_true")
    p.set_defaults(run=cmd_smoke)
    p = sub.add_parser("manifest")
    p.add_argument("--dir", required=True)
    p.set_defaults(run=cmd_manifest)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
