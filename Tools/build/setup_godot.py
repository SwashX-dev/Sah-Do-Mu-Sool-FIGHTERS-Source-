#!/usr/bin/env python3
"""Downloads the pinned Godot editor and the export templates this project needs, checks their SHA-512, installs them.

    python Tools/build/setup_godot.py --dir <folder> [--templates]

Prints the path of the editor binary on the last line. Works on Windows, macOS and Linux x86_64.
"""
import argparse
import hashlib
from http.client import IncompleteRead
import os
import stat
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

VERSION = "4.7.2"
BASE = f"https://github.com/godotengine/godot/releases/download/{VERSION}-stable/"
# From SHA512-SUMS.txt of the official release. Change these together with VERSION.
SHA512 = {
    f"Godot_v{VERSION}-stable_linux.x86_64.zip": "9aa00f7a605200940bce3027a567b782f49bd8e940dd06ae9e987bd65aee1b1467edd56ed84fcdcbdd44354bf613bdbb4e5d2913e925850368e150c59ed54c65",
    f"Godot_v{VERSION}-stable_win64.exe.zip": "83decd58fdf67b9d657958a1ae6bf1929c20785315a81effe245874cdc57acb709bf868e00778a96984338c1b29dafdb453c6847747694621c6ecf5da2259993",
    f"Godot_v{VERSION}-stable_macos.universal.zip": "38aa16e5bba2083941fc5b3e54be0089bd4cc35e32415f5b9fd9a8a6a7b9818255d44532ea8ef94b5aef56c4b407c2d634fa4f657e4ebe681ebbf59b7bac69ca",
    f"Godot_v{VERSION}-stable_export_templates.tpz": "ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079",
}
TEMPLATES = ["version.txt", "windows_release_x86_64.exe", "windows_release_x86_64_console.exe", "macos.zip",
             "linux_release.x86_64", "android_release.apk", "android_debug.apk"]


def fetch(name: str, folder: Path) -> Path:
    target = folder / name
    if not target.exists():
        print("downloading", name, flush=True)
        partial = target.with_suffix(target.suffix + ".part")
        for attempt in range(4):
            try:
                # A stalled release-asset socket used to tie up a hosted Mac
                # for its entire job. Bound idle time and retry from byte zero.
                with urllib.request.urlopen(BASE + name, timeout=90) as response, partial.open("wb") as output:
                    expected = response.headers.get("Content-Length")
                    started = time.monotonic()
                    while block := response.read(1024 * 1024):
                        output.write(block)
                        if os.environ.get("GITHUB_ACTIONS") == "true" and time.monotonic() - started > 420:
                            raise TimeoutError("Hosted Godot download exceeded seven minutes")
                    if expected is not None and output.tell() != int(expected):
                        raise ConnectionError("Incomplete Godot download")
                partial.replace(target)
                break
            except (urllib.error.URLError, TimeoutError, ConnectionError, IncompleteRead) as exc:
                partial.unlink(missing_ok=True)
                if attempt == 3 or (isinstance(exc, urllib.error.HTTPError)
                                    and exc.code < 500 and exc.code not in (408, 429)):
                    raise
                print("Temporary download failure, retrying", name, flush=True)
                time.sleep(2 ** (attempt + 1))
    digest = hashlib.sha512()
    with open(target, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            digest.update(block)
    actual = digest.hexdigest()
    if actual != SHA512[name]:
        target.unlink()
        sys.exit(f"SHA-512 of {name} does not match. Got {actual}")
    print("verified", name, flush=True)
    return target


def template_folder() -> Path:
    if sys.platform == "win32":
        base = Path(os.environ["APPDATA"]) / "Godot"
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support" / "Godot"
    elif sys.platform == "linux":
        base = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "godot"
    else:
        sys.exit("Only Windows, macOS and Linux are supported.")
    return base / "export_templates" / f"{VERSION}.stable"


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dir", required=True)
    parser.add_argument("--templates", action="store_true")
    args = parser.parse_args()
    folder = Path(args.dir).resolve()
    folder.mkdir(parents=True, exist_ok=True)
    if sys.platform == "darwin":
        archive = fetch(f"Godot_v{VERSION}-stable_macos.universal.zip", folder)
        subprocess.run(["ditto", "-x", "-k", str(archive), str(folder)], check=True)
        godot = folder / "Godot.app" / "Contents" / "MacOS" / "Godot"
        godot.chmod(godot.stat().st_mode | stat.S_IXUSR)
    elif sys.platform == "linux":
        binary = f"Godot_v{VERSION}-stable_linux.x86_64"
        archive = fetch(binary + ".zip", folder)
        with zipfile.ZipFile(archive) as z:
            godot = Path(z.extract(binary, folder))
        godot.chmod(0o755)
    elif sys.platform == "win32":
        archive = fetch(f"Godot_v{VERSION}-stable_win64.exe.zip", folder)
        with zipfile.ZipFile(archive) as z:
            z.extractall(folder)
        godot = folder / f"Godot_v{VERSION}-stable_win64_console.exe"
    else:
        sys.exit("Only Windows, macOS and Linux are supported.")
    archive.unlink()
    if args.templates:
        archive = fetch(f"Godot_v{VERSION}-stable_export_templates.tpz", folder)
        target = template_folder()
        target.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archive) as z:
            for name in TEMPLATES:
                (target / name).write_bytes(z.read("templates/" + name))
        if sys.platform == "linux":
            (target / "linux_release.x86_64").chmod(0o755)
        archive.unlink()
        print("templates installed in", target)
    print(godot.as_posix())


if __name__ == "__main__":
    main()
