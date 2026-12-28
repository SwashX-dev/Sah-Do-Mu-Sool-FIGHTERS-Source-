"""Pack the spear passes, using the whole painted silhouette as a unit.

Measurements are in full-sheet pixels. The two grip points refer to the
front and rear fist, including the curled fingers around the shaft.
"""
from __future__ import annotations

import json
from pathlib import Path
import sys
from unittest.mock import patch

import cv2
import numpy as np
from PIL import Image

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT / "Tools/art"))
import build_sprites as builder
import find_patches

SPEAR_CM = 214
# clip, feet, knot+degrees, lead fist, support fist, butt, ferrule, tip
SHEETS = {
    "draw_guard": (2, [
        ("draw", (285,510), (289,370,0), (360,479), (211,479), (43,479), (544,477), (611,472)),
        ("draw", (889,510), (894,323,0), (1028,343), (802,357), (672,370), (1154,328), (1222,318)),
        ("armed", (278,1157), (280,903,1), (399,859), (198,924), (81,968), (537,806), (596,780)),
        ("armed", (883,1157), (884,913,1), (1003,875), (800,932), (676,971), (1152,829), (1216,807)),
    ]),
    "armed_run": (3, [
        ("armed_run", (229,456), (257,234,12), (342,193), (191,233), (22,279), (458,157), (512,138)),
        ("armed_run", (718,428), (745,240,14), (834,193), (677,234), (530,271), (950,159), (1006,138)),
        ("armed_run", (1220,446), (1250,212,10), (1345,173), (1183,212), (1036,247), (1469,143), (1525,128)),
        ("armed_run", (229,968), (257,745,12), (342,705), (192,745), (22,791), (458,669), (512,650)),
        ("armed_run", (718,941), (745,751,14), (833,705), (677,747), (530,784), (950,671), (1006,650)),
        ("armed_run", (1220,958), (1250,725,10), (1345,685), (1183,723), (1036,759), (1469,655), (1525,640)),
    ]),
}


def poses():
    for sheet, (cols, entries) in SHEETS.items():
        with Image.open(HERE / (sheet + ".png")) as im:
            rgba = builder.key(im, "green")
        cells = builder.split(rgba, cols, 2)
        for i, (cell, entry) in enumerate(zip(cells, entries, strict=True)):
            figure, bounds, _, _ = cell
            clip, floor, knot, lead, support, butt, ferrule, point = entry
            assert bounds is not None, (sheet, i)
            x, y, right, bottom = map(int, bounds)
            assert min(x, y, figure.shape[1]-right, figure.shape[0]-bottom) >= 4
            x -= 4
            y -= 4
            cut = Image.fromarray(figure[y:bottom+4, x:right+4])
            # A single scale per drawing keeps the grip, fingers, feet and
            # weapon intact while calibrating the spear to the gameplay kit.
            scale = builder.PPU * SPEAR_CM / np.linalg.norm(np.subtract(point, butt))
            size = tuple(round(v * scale) for v in cut.size)
            img = cut.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")

            def local(p):
                return np.round((np.asarray(p[:2]) - (x, y)) * np.divide(size, cut.size), 1)

            a, b, tip = map(local, (butt, ferrule, point))
            direction = (tip-a) / np.linalg.norm(tip-a)
            n = np.array([-direction[1], direction[0]])
            region = [a-n*7, b-n*8, b+direction*20-n*11, tip-n*2,
                      tip+n*2, b+direction*20+n*11, b+n*8, a+n*7]
            # Keep ornamental metal and weapon wood out of garment detection.
            patches = np.array(img)
            cv2.fillPoly(patches, [np.rint(region).astype(np.int32)], (0, 0, 0, 0))
            meta = dict(atlas=0, pivot=local(floor).tolist(), belt=local(knot).tolist()+[knot[2]],
                        back=clip == "armed_run" and i >= 3,
                        source_pose=f"{sheet}/{i}", source_sheet=sheet+".png",
                        weapon_grips=[local(lead).tolist(), local(support).tolist()],
                        weapon_lines=[[a.tolist(), tip.tolist()]],
                        weapon_regions=[np.round(region, 1).tolist()],
                        baked_weapon=True, weapon_style="spear")
            with patch.object(find_patches, "back_print", return_value=None):
                lettering = find_patches.find(patches)
            yield clip, img, meta, lettering


def build_weapon(dest, cm):
    dest.mkdir(parents=True, exist_ok=True)
    atlas = Image.new("RGBA", (2048, 2048))
    clips = {}
    x = y = 4
    row = right = 0
    for clip, image, f, lettering in poses():
        if x + image.width + 4 > atlas.width:
            x, y, row = 4, y + row + 8, 0
        assert y + image.height + 4 <= atlas.height
        atlas.paste(image, (x, y))
        f["rect"] = [x, y, *image.size]
        # Lettering lives in atlas pixels. All other sockets are rect-local.
        f["patches"] = [[round(float(v)+d, 1) for v, d in zip(p, (x,y,0,0,0,0))]
                        for p in lettering]
        clips.setdefault(clip, []).append(f)
        right = max(right, x+image.width+4)
        row = max(row, image.height)
        x += image.width+8
    atlas.crop((0, 0, right, y+row+4)).save(dest / "weapon.webp", lossless=True, method=4)
    info = dict(schema=1, px_per_unit=builder.PPU, authored_cm=cm, weapon_cm=SPEAR_CM,
                unique_frames=sum(map(len, clips.values())), anims=clips)
    (dest / "weapon.json").write_text(json.dumps(info, separators=(",", ":"))+"\n", encoding="utf-8")


if __name__ == "__main__":
    base = ROOT / "Source/Characters/Natalie"
    build_weapon(base / "sprites", json.loads((base / "character.json").read_text(encoding="utf-8"))["height_cm"])
