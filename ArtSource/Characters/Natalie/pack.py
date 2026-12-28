"""Repack Natalie's painted sheets. Run python -B ArtSource/Characters/Natalie/pack.py.

The project builder keys, isolates, scales, and packs the unarmed paintings.
The final pass converts the measured hand sockets to the same local pixels as
the belt, and exports the separate spear atlas and the three UI cutouts.
No GPU, Godot instance, source photo, network access or model is needed.
"""
from __future__ import annotations

import argparse
from contextlib import ExitStack
import hashlib
import json
import os
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

import cv2
import numpy as np
from PIL import Image

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = ROOT / "Source/Characters/Natalie"
sys.path.insert(0, str(ROOT / "Tools/art"))
import build_sprites as builder
import find_patches

PPU = 2.2
PORTRAITS = {"bust": (512, 512), "icon": (256, 256), "select": (1086, 1448)}
CATALOG = ROOT / "Source/Animations/catalog.json"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, obj):
    path.write_text(json.dumps(obj, separators=(",", ":")) + "\n", encoding="utf-8")


def roster_clips():
    return {key: value["frames"] for key, value in read(CATALOG).items() if key != "_doc"}


def link(src, dest):
    # The builder only reads these files. Volumes without hard links work too.
    dest.parent.mkdir(exist_ok=True, parents=True)
    try:
        os.link(src, dest)
    except OSError:
        shutil.copyfile(src, dest)


def build_body(stage, cm):
    """Keep the standard builder's cache and previews inside the staging area."""
    raw = stage / "ArtSource/Characters/Natalie"
    dst = stage / "Source/Characters/Natalie/sprites"
    link(CATALOG, stage / "Source/Animations/catalog.json")
    link(OUT / "character.json", dst.parent / "character.json")
    measurements = read(HERE / "overrides.json")
    link(HERE / "art.json", raw / "art.json")
    link(HERE / "overrides.json", raw / "overrides.json")
    scale = {}
    names = []
    for sheet in sorted({m["sheet"] for m in measurements.values()}):
        info = read(HERE / (sheet + ".json"))
        for ext in [".json", ".png"]:
            link(HERE / (sheet + ext), raw / (sheet + ext))
        scale[sheet] = cm * builder.STANCE * PPU / info["stance_px"]
        names += [n for n in info["cells"] if n not in ["calib", "-"]]
    expected = {f"{a}/{i}" for a, n in roster_clips().items() for i in range(n)}
    assert set(measurements) == set(names) == expected and len(names) == len(expected)
    with ExitStack() as overrides:
        for module in [builder, find_patches]:
            overrides.enter_context(patch.object(module, "ROOT", str(stage)))
        # The jacket has no back lettering. The roster's optional gold-print
        # detector would flip highlights in the blonde ponytail when facing left.
        overrides.enter_context(patch.object(find_patches, "back_print", return_value=None))
        overrides.enter_context(patch.object(sys, "argv", ["build_sprites.py", "Natalie"]))
        builder.main()

    body = read(dst / "sprites.json")
    body["authored_cm"] = cm
    for anim, frames in body["anims"].items():
        for i, frame in enumerate(frames):
            nm = f"{anim}/{i}"
            record = measurements[nm]
            k = scale[record["sheet"]]
            # Same crop, scale and origin as builder.main(). The crop cancels
            # when expressing a source-space point relative to the belt.
            frame["weapon_grips"] = [
                [round(frame["belt"][j] + (p[j] - record["belt"][j]) * k, 1)
                 for j in (0, 1)] for p in record["weapon_grips"]
            ]
            if "occluded_grips" in record:
                frame["occluded_grips"] = record["occluded_grips"]
            if "lettering" in record:
                # In the first tucked flip the fingers cross the shin patch.
                # Only the exposed lettering should be mirrored back.
                cx, cy, *axes = record["lettering"]
                x, y = frame["rect"][:2]
                bx, by = record["belt"][:2]
                frame["patches"] = [[round(x + frame["belt"][0] + (cx - bx) * k, 1),
                                     round(y + frame["belt"][1] + (cy - by) * k, 1),
                                     *[round(q * k, 1) for q in axes]]]
    write(dst / "sprites.json", body)


def build_portraits(folder):
    folder.mkdir(exist_ok=True, parents=True)
    for name, size in PORTRAITS.items():
        with Image.open(HERE / (name + ".png")) as image:
            assert image.mode == "RGBA"
            cutout = image.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")
            cutout.save(folder / (name + ".webp"), lossless=True, method=4)


def first_contacts():
    """Convert painted strike points to world units for the current moveset."""
    moves = read(OUT / "character.json")["moves"]
    contacts = {}
    for name, record in read(HERE / "overrides.json").items():
        if "contact" not in record:
            continue
        clip, index = name.split("/")
        move = moves[clip]
        hit = move["hits"][0]
        active = max((k for k in move["keys"] if k[0] <= hit["from"]), key=lambda k: k[0])
        assert active[1] == int(index), ("first contact frame changed", name)
        spec = read(HERE / (record["sheet"] + ".json"))
        scale = 186 * builder.STANCE / spec["stance_px"]
        u, v = (np.array(record["contact"]) - record["pivot"]) * scale
        x, y, w, h = hit["box"]
        assert x <= u < x+w and y <= v < y+h, ("misses hitbox", name, u, v)
        contacts[name] = np.array([u, v])
    assert len(contacts) == 19
    return contacts


def inspect_frames(folder, filename, required, contacts=None):
    data = read(folder / (filename + ".json"))
    assert data["px_per_unit"] == PPU
    assert {k: len(fs) for k, fs in data["anims"].items()} == required
    textures, unique, paintings = {}, set(), set()
    for clip, frames in data["anims"].items():
        for index, f in enumerate(frames):
            nm = f"{clip}/{index}"
            texture = "weapon" if filename == "weapon" else "atlas_" + str(f["atlas"])
            if texture not in textures:
                with Image.open(folder / (texture + ".webp")) as im:
                    assert im.mode == "RGBA"
                    textures[texture] = np.array(im)
            sheet = textures[texture]
            x, y, w, h = f["rect"]
            bounds = (texture, x, y, w, h)
            assert bounds not in unique, ("repeated frame", nm)
            unique.add(bounds)
            assert x >= 2 and y >= 2 and x+w+2 <= sheet.shape[1] and y+h+2 <= sheet.shape[0], nm
            rgba = sheet[y:y+h, x:x+w]
            alpha = rgba[:, :, 3]
            assert np.count_nonzero(alpha > 128) > 5000, ("empty frame", nm)
            signature = hashlib.sha256(rgba.tobytes()).digest()
            assert signature not in paintings, ("duplicate painting", nm)
            paintings.add(signature)
            red, green, blue = rgba[:, :, :3].astype(np.int16).transpose(2, 0, 1)
            key = (green > 160) & (green-red > 65) & (green-blue > 65)
            assert not np.any(key & (alpha > 120)), ("chroma residue", nm)
            if contacts and nm in contacts:
                px, py = np.rint(f["pivot"] + contacts[nm] * PPU).astype(int)
                assert 0 <= px < w and 0 <= py < h and alpha[py, px] > 180, ("contact off art", nm)
            assert len(f["weapon_grips"]) == 2 and len(f["belt"]) == 3 and len(f["pivot"]) == 2
            for key, pt in enumerate([f["belt"], *f["weapon_grips"]]):
                px, py = map(round, pt[:2])
                assert 0 <= px < w and 0 <= py < h and alpha[py, px] > 90, (nm, key, pt)
            if filename == "weapon":
                assert f["baked_weapon"] and f["weapon_style"] == "spear"
                assert len(f["weapon_regions"]) == len(f["weapon_lines"]) == 1
                a, b = np.array(f["weapon_lines"][0])
                dx, dy = b-a
                distance = np.linalg.norm(b-a)
                assert abs(distance / PPU - data["weapon_cm"]) < 0.5, (nm, "spear length", distance / PPU)
                for g in f["weapon_grips"]:
                    error = abs(dx * (g[1]-a[1]) - dy * (g[0]-a[0])) / distance
                    assert error < 9, (nm, "off shaft", error)
    label = "atlas" if len(textures) == 1 else "atlases"
    print(filename, len(required), "clips,", len(unique), "unique frames,", len(textures), label)


def verify(base, check_moves=False):
    contacts = first_contacts() if check_moves else None
    inspect_frames(base / "sprites", "sprites", roster_clips(), contacts)
    if contacts:
        print(len(contacts), "painted contact points inside their first active hitboxes.")
    inspect_frames(base / "sprites", "weapon", {"draw": 2, "armed": 2, "armed_run": 6})
    for key, size in PORTRAITS.items():
        with Image.open(base / "portraits" / (key + ".webp")) as im:
            assert im.size == size and im.mode == "RGBA"
            assert im.getchannel("A").getextrema() == (0, 255)
    print("Three transparent portraits. Every belt and grip is inside its own silhouette.")


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--check", action="store_true", help="Verify shipped files without rebuilding")
    if args.parse_args().check:
        verify(OUT, check_moves=True)
        return
    from weapon.pack import build_weapon

    cv2.setNumThreads(1)
    cm = read(OUT / "character.json")["height_cm"]
    assert cm == 186 and builder.PPU == PPU
    with TemporaryDirectory(dir=HERE, prefix=".stage-") as temp:
        stage = Path(temp)
        base = stage / "Source/Characters/Natalie"
        build_body(stage, cm)
        build_weapon(base / "sprites", cm)
        build_portraits(base / "portraits")
        verify(base)
        # Install only verified art. Preserve Godot imports and character data.
        for subdir in ("sprites", "portraits"):
            dest = OUT / subdir
            dest.mkdir(parents=True, exist_ok=True)
            for src in sorted((base / subdir).iterdir()):
                if src.suffix in {".webp", ".json"}:
                    os.replace(src, dest / src.name)
        clips = read(OUT / "sprites/sprites.json")["anims"]
        last = max(f["atlas"] for seq in clips.values() for f in seq)
        for old in (OUT / "sprites").glob("atlas_*.webp"):
            if old.stem[6:].isdigit() and int(old.stem[6:]) > last:
                old.unlink()


if __name__ == "__main__":
    main()
