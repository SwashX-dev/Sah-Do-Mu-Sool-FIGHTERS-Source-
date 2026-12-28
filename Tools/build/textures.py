#!/usr/bin/env python3
"""Shows and sets how Godot stores the large picture sheets. Optional, it makes the downloads smaller.

    python Tools/build/textures.py                           how many sheets are Lossless or Lossy, and how large they are
    python Tools/build/textures.py --apply                   set all of them to Lossy at quality 0.95
    python Tools/build/textures.py --apply --outfits-only    only the outfits, by far the largest group
    python Tools/build/textures.py --undo                    set them back to Lossless

Import the project again after a change.

The sheets are lossy .webp files already. Stored as Lossless they take three to five times the space, with no more detail.
Only the two compress/ lines of the .import files change. Icons, portraits and the interface are never touched.
"""
import argparse
import re
import sys
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[2] / "Source"
OUTFITS = ("Assets/Outfits/**/*.webp",)
SHEETS = (*OUTFITS, "Characters/*/sprites/*.webp", "Arenas/**/*.webp")
LOSSLESS, LOSSY = "0", "1"
QUALITY = "0.95"
MODE = re.compile(rb"^compress/mode=(\d+)", re.M)
STRENGTH = re.compile(rb"^compress/lossy_quality=([\d.]+)", re.M)


def sheets(source: Path, patterns: tuple = SHEETS) -> list:
    return sorted({p for pattern in patterns for p in source.glob(pattern)})


def set_mode(settings: Path, mode: str) -> bool:
    """Changes one .import file, byte for byte the same apart from the two values. True when it had to change."""
    before = settings.read_bytes()
    if not MODE.search(before) or not STRENGTH.search(before):
        return False  # not a picture that Godot stores with these settings
    after = MODE.sub(b"compress/mode=" + mode.encode(), before)
    if mode == LOSSY:
        after = STRENGTH.sub(b"compress/lossy_quality=" + QUALITY.encode(), after)
    if after == before:
        return False
    settings.write_bytes(after)
    return True


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    choice = parser.add_mutually_exclusive_group()
    choice.add_argument("--apply", action="store_true")
    choice.add_argument("--undo", action="store_true")
    parser.add_argument("--outfits-only", action="store_true", help="leave fighters and arenas alone")
    parser.add_argument("--source", type=Path, default=SOURCE)
    args = parser.parse_args()
    counts, sizes, missing, changed = {LOSSLESS: 0, LOSSY: 0}, {LOSSLESS: 0, LOSSY: 0}, [], 0
    for picture in sheets(args.source, OUTFITS if args.outfits_only else SHEETS):
        settings = picture.with_name(picture.name + ".import")
        if not settings.exists():
            missing.append(picture)
            continue
        if args.apply or args.undo:
            changed += set_mode(settings, LOSSY if args.apply else LOSSLESS)
        text = settings.read_bytes()
        found = MODE.search(text)
        mode = found[1].decode() if found else "?"
        counts[mode] = counts.get(mode, 0) + 1
        for name in re.findall(rb'^path(?:\.\w+)?="res://([^"]+)"', text, re.M):
            stored = args.source / name.decode()
            sizes[mode] = sizes.get(mode, 0) + (stored.stat().st_size if stored.exists() else 0)
    if args.apply or args.undo:
        print(f"changed {changed} .import files, import the project again now")
    for mode, label in ((LOSSLESS, "Lossless"), (LOSSY, "Lossy")):
        print(f"{label}: {counts[mode]} sheets, {sizes[mode] / 1e6:.0f} MB imported")
    if missing:
        print(f"{len(missing)} sheets were never imported and have no settings yet, first: {missing[0]}")
        if args.apply or args.undo:
            sys.exit("import the project once, then run this again")


if __name__ == "__main__":
    main()
