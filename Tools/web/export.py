"""Stage a single-threaded Apple mobile web build without modifying native imports."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def prepare(work):
    source = ROOT / "Source"
    project = work / "Source"
    if project.resolve().is_relative_to(ROOT) or project.is_symlink():
        raise ValueError("Use a separate staging directory outside the checkout")
    marker = work / ".web-stage"
    if project.exists() and not marker.exists():
        raise ValueError("Choose a new staging directory")
    marker.touch()
    ignored = {".godot", "Tests", "addons", ".git", "Tools", "tools"}
    keep = set()
    for path in source.rglob("*"):
        rel = path.relative_to(source)
        if rel.parts[0] in ignored or not path.is_file():
            continue
        target = project / rel
        keep.add(target)
        target.parent.mkdir(parents=True, exist_ok=True)
        if rel == Path("project.godot"):
            # Use the engine mixer for music, UI and effects. The Web sample
            # backend bypasses bus effects and cannot play all layered tracks.
            text = path.read_text(encoding="utf8")
            if text.count("[audio]") != 1:
                raise ValueError("Expected one audio section in project.godot")
            text = text.replace("[audio]", "[audio]\n\ngeneral/default_playback_type.web=0")
            target.write_text(text, encoding="utf8", newline="\n")
        elif rel == Path("Scripts/meta/founders.gd"):
            # GitHub's cross-origin API neither accepts the cache-control
            # request header nor exposes Date. Read a fresh response from
            # Pages, which mirrors only the original release metadata.
            text = path.read_text(encoding="utf8")
            endpoint = 'const API := "https://swashx-dev.github.io/Sah-Do-Mu-Sool-FIGHTERS-Source-/founders.json"'
            text, changed = re.subn(r"(?m)^const API := .*", endpoint, text)
            if changed != 1 or 'const TAG := "v2.1.0"' not in text:
                raise ValueError("Review the Pages Founders release mirror")
            target.write_text(text, encoding="utf8", newline="\n")
        elif rel == Path("UI/Screens/story.gd"):
            # The touch dialogue already includes Mission List and Skip.
            # Keep the chapter browser shortcuts and hardware key bindings.
            text = path.read_text(encoding="utf8")
            if text.count("\tfooter(keys)") != 1:
                raise ValueError("Review web Story dialogue actions")
            text = text.replace("\tfooter(keys)", "\tfooter([] if T.mobile else keys)")
            target.write_text(text, encoding="utf8", newline="\n")
        elif path.suffix == ".import":
            text = path.read_text(encoding="utf8")
            image = path.with_suffix("")
            # These full-screen layers scale to the viewport. Cap them at
            # the normal mobile render size before Safari uploads them.
            # Keep atlas sizes and every character's pixel coordinates.
            if rel.parent == Path("Assets/UI") and image.stem in {
                "menu_bg", "menu_fg", "title_bg", "brush_wipe"
            }:
                text = text.replace("process/size_limit=0", "process/size_limit=1280")
            if 'importer="texture"' in text and image.stat().st_size > 32000:
                # Keep source pixel coordinates for sprite atlases and hit alignment.
                # A full lossless mip chain would exceed the Pages site size limit.
                text = re.sub(r"(?m)^compress/mode=\d+$", "compress/mode=1", text)
                text = re.sub(r"(?m)^compress/lossy_quality=.*$", "compress/lossy_quality=0.85", text)
                text = text.replace("mipmaps/generate=true", "mipmaps/generate=false")
            if not target.exists() or target.read_text(encoding="utf8") != text:
                target.write_text(text, encoding="utf8", newline="\n")
        elif not target.exists() or (target.stat().st_size, target.stat().st_mtime_ns) != (path.stat().st_size, path.stat().st_mtime_ns):
            shutil.copy2(path, target)
    if any(p for p in project.rglob("*") if p.is_file() and p not in keep
           and p.relative_to(project).parts[0] != ".godot" and p.suffix not in {".uid", ".import"}):
        raise ValueError("Staging directory contains obsolete sources. Choose a fresh directory.")
    return project


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("--godot", required=True, type=Path)
    cli.add_argument("--work", type=Path, required=True)
    args = cli.parse_args()
    work = args.work.resolve()
    work.mkdir(exist_ok=True, parents=True)
    target = work / "raw"
    target.mkdir(exist_ok=True)
    project = prepare(work)
    cmd = [str(args.godot.resolve()), "--headless", "--path", str(project)]
    for options in [["--import"], ["--export-release", "Web", str(target / "game.html")]]:
        subprocess.run(cmd + options, check=True, timeout=1800,
                       creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
    payload = sum(f.stat().st_size for f in target.glob("game.*"))
    print("Web export bytes", payload)
    if payload >= 980_000_000 or not (target / "game.pck").is_file():
        raise SystemExit("Incomplete export or insufficient GitHub Pages headroom")


if __name__ == "__main__":
    main()
