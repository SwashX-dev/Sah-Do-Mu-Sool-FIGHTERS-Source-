"""Build Anne Marie. Run python -B ArtSource/Characters/AnneMarie/pack.py from repo.
Dependencies match Tools/art/build_sprites.py. Only original PNGs, the measurements
and the project catalog are inputs. Nothing in the source game is drawn by code.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile

import cv2
from PIL import Image

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
NAME = HERE.name
DEST = ROOT / "Source" / "Characters" / NAME
ART = DEST / "sprites"
sys.path.insert(0, str(ROOT / "Tools" / "art"))
import build_sprites as builder
import find_patches

CM = 165
PPU = builder.PPU
PORTRAITS = {"icon": (256, 256), "bust": (512, 512), "select": (1086, 1448)}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, data, pretty=False):
    fmt = {"indent": 2} if pretty else {"separators": (",", ":")}
    path.write_text(json.dumps(data, **fmt) + "\n", encoding="utf-8")


def catalog():
    data = read(ROOT / "Source/Animations/catalog.json")
    return {a: d["frames"] for a, d in data.items() if a != "_doc"}


def measurements(path):
    sheets = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("@"):
            sheet = line[1:]
            sheets[sheet] = []
        else:
            key, *values = line.split()
            sheets[sheet].append((key, list(map(int, values))))
    return sheets


def cells(path, count):
    assert count % 4 == 0
    with Image.open(path) as sheet:
        rgba = builder.key(sheet, "green")
    return builder.split(rgba, 4, count // 4)


def calibrate():
    """Convert the measured sheet pixels to native cell overrides for the common builder."""
    overrides, hands = {}, {}
    sheets = measurements(HERE / "poses.txt")
    for sheet, marks in sheets.items():
        poses = cells(HERE / (sheet + ".png"), len(marks))
        names = [key.lstrip("!") for key, _ in marks]
        first = poses[0][1]
        assert first is not None, (sheet, "empty size reference")
        nominal = CM * builder.STANCE * PPU / float(first[3] - first[1])
        for i, (key, values) in enumerate(marks):
            if key in ("calib", "-"):
                continue
            name = key.lstrip("!")
            assert name not in overrides, name
            _, bounds, (ox, oy), _ = poses[i]
            assert bounds is not None, (name, sheet, "empty silhouette")
            left, top, right, bottom = map(int, bounds)
            height, bx, by, angle, hx, hy, rx, ry, *origin = values
            scale = height / (bottom - top)
            px = origin[0] if origin else bx
            py = bottom - 2
            if builder.is_air(name):
                py = max(bottom, by + CM * .47 * PPU / scale)
            if len(origin) > 1:
                py += origin[1] / scale
            overrides[name] = dict(sheet=sheet, scale=round(scale / nominal, 8),
                                   belt=[bx - ox, by - oy, angle], back=key.startswith("!"),
                                   pivot=[px - ox, round(py - oy, 3)])
            # Two pixels of transparent inset are added by build_sprites.
            def point(x, y):
                assert left <= x < right and top <= y < bottom, (sheet, name, x, y, bounds)
                return [round((x - max(0, left - 2)) * scale, 1),
                        round((y - max(0, top - 2)) * scale, 1)]
            hands[name] = [point(hx, hy), point(rx, ry)]
        write(HERE / (sheet + ".json"), dict(cols=4, rows=len(marks) // 4, cells=names))
        del poses
    wanted = {f"{a}/{i}" for a, length in catalog().items() for i in range(length)}
    assert set(overrides) == wanted, sorted(set(overrides) ^ wanted)
    write(HERE / "overrides.json", overrides, True)
    write(HERE / "art.json", dict(chroma="green", mono=False, lettering=True))
    return sheets, hands


def base():
    sheets, hands = calibrate()
    # Scope the builder's temporary previews, cache and atlas replacement to
    # this fighter. Never replace a valid atlas with an unfinished pack.
    with tempfile.TemporaryDirectory(dir=HERE, prefix=".packing-") as folder:
        raw = Path(folder) / "ArtSource/Characters" / NAME
        out = Path(folder) / "Source/Characters" / NAME
        raw.mkdir(parents=True)
        out.mkdir(parents=True)
        (out.parents[1] / "Animations").mkdir()
        shutil.copyfile(ROOT / "Source/Animations/catalog.json", out.parents[1] / "Animations/catalog.json")
        shutil.copyfile(DEST / "character.json", out / "character.json")
        for name in ["art.json", "overrides.json", *(s + ext for s in sheets for ext in (".json", ".png"))]:
            try:
                os.link(HERE / name, raw / name)
            except OSError:
                shutil.copyfile(HERE / name, raw / name)
        previous = builder.ROOT, find_patches.ROOT, sys.argv
        try:
            builder.ROOT = find_patches.ROOT = folder
            sys.argv = ["build_sprites.py", NAME]
            builder.main()
        finally:
            builder.ROOT, find_patches.ROOT, sys.argv = previous
        data = read(out / "sprites/sprites.json")
        assert {k: len(v) for k, v in data["anims"].items()} == catalog()
        for anim, frames in data["anims"].items():
            for i, frame in enumerate(frames):
                frame["weapon_grips"] = hands[f"{anim}/{i}"]
        pages = list((out / "sprites").glob("atlas_*.webp"))
        for page in pages:
            os.replace(page, ART / page.name)
        for old in ART.glob("atlas_*.webp"):
            if old.name not in {page.name for page in pages} and old.stem[6:].isdigit():
                old.unlink()
                old.with_suffix(".webp.import").unlink(missing_ok=True)
        write(ART / "sprites.json", data)


def portraits():
    (DEST / "portraits").mkdir(exist_ok=True)
    for name, size in PORTRAITS.items():
        with Image.open(HERE / "portraits" / (name + ".png")) as src:
            assert "A" in src.getbands()
            img = src.convert("RGBa")
            if name == "select":
                # Keep the tips of both silver fans inside the selection panel.
                img.thumbnail((size[0] - 30, size[1] - 40), Image.Resampling.LANCZOS)
                canvas = Image.new("RGBa", size)
                canvas.paste(img, ((size[0] - img.width) // 2, (size[1] - img.height) // 2))
                img = canvas
            else:
                img = img.resize(size, Image.Resampling.LANCZOS)
            # Preserve the empty RGB channels outside the cutout in viewers
            # that show the raw colour planes when previewing a WebP.
            img.convert("RGBA").save(DEST / "portraits" / (name + ".webp"),
                                     lossless=True, exact=True, method=4)
    print("Portraits:", ", ".join(PORTRAITS))


def imports():
    # Match project-wide Godot lossless texture and mipmap options. Existing
    # importer UIDs, including those assigned by an open editor, are retained.
    for path in sorted(DEST.glob("*/*.webp")):
        sidecar = path.with_suffix(".webp.import")
        if sidecar.exists():
            continue
        resource = f"res://Characters/{NAME}/" + path.relative_to(DEST).as_posix()
        digest = hashlib.md5(resource.encode("utf-8")).hexdigest()
        uid = "".join(chr(97 + int(c, 16)) for c in digest[:12])
        cache = f"res://.godot/imported/{path.name}-{digest}.ctex"
        sidecar.write_text(f"""[remap]

importer="texture"
type="CompressedTexture2D"
uid="uid://{uid}"
path="{cache}"
metadata={{
"vram_texture": false
}}

[deps]

source_file="{resource}"
dest_files=["{cache}"]

[params]

compress/mode=0
compress/high_quality=false
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=0
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=1
""", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", choices=("base", "portraits", "weapon", "check"))
    args = parser.parse_args()
    cv2.setNumThreads(1)
    assert PPU == 2.2 and read(DEST / "character.json")["height_cm"] == CM
    ART.mkdir(parents=True, exist_ok=True)
    if args.only in (None, "portraits"):
        portraits()
    if args.only in (None, "base"):
        base()
    if args.only in (None, "weapon"):
        from weapon.pack import pack
        pack()
    if args.only != "check":
        imports()
    if args.only in (None, "check"):
        from verify import verify
        verify()


if __name__ == "__main__":
    main()
