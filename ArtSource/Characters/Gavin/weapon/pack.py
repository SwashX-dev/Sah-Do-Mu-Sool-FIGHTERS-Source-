"""Run python pack.py to repack Gavin's two transparent staff sheets.

Uses the same Pillow, NumPy and OpenCV dependencies as Tools/art/build_sprites.py.
The original sprites and atlas pages are read-only.
"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OUT = ROOT / "Source" / "Characters" / "Gavin" / "sprites"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools" / "art"))
from build_sprites import split
from find_patches import find


# Full sheet coordinates: ground pivot, belt centre + clockwise angle,
# hairline (the staff can reach higher), stance height in world units,
# and outer ends of the painted staff. Run contacts follow Gavin's run/0-5.
SHEETS = {
    "draw_armed.png": [
        ("draw", 0, (238, 484), (239, 365, 6), 184, 108, (36, 476), (487, 474)),
        ("draw", 1, (744, 486), (735, 262, 11), 78, 146, (536, 336), (993, 244)),
        ("armed", 2, (1255, 491), (1260, 234, -1), 31, 160, (1091, 398), (1408, 18)),
        ("armed", 3, (267, 1011), (277, 745, -2), 540, 162.5, (112, 908), (413, 527)),
        ("armed", 4, (765, 1011), (769, 730, -1), 528, 165, (604, 898), (900, 517)),
        ("armed", 5, (1255, 1011), (1255, 760, 4), 558, 162, (1090, 918), (1411, 545)),
    ],
    "armed_run.png": [
        ("armed_run", 0, (228, 467), (263, 236, 12), 48, 156.5, (30, 298), (493, 138)),
        ("armed_run", 1, (742, 478), (779, 241, 13), 53, 151.5, (542, 301), (1000, 144)),
        ("armed_run", 2, (1231, 480), (1266, 231, 13), 44, 156.5, (1052, 290), (1506, 127)),
        ("armed_run", 3, (228, 981), (263, 739, 13), 545, 156.5, (30, 801), (492, 640)),
        ("armed_run", 4, (741, 983), (777, 745, 13), 554, 151.5, (539, 805), (997, 648)),
        ("armed_run", 5, (1230, 991), (1266, 732, 14), 543, 156.5, (1052, 792), (1511, 628)),
    ],
}


# Restrict the lettering shader to the visible chest label. The diagonal
# bamboo hides part of it and must never be reflected with the lettering.
CHEST = {
    "draw_armed.png": [
        (274, 319, 15, 6, -20, 46), (780, 213, 14, 5, -19, 45),
        (1271, 156, 13, 0, -1, 30), (285, 663, 13, 0, 1, 28),
        (778, 645, 14, -1, 2, 25), (1271, 682, 13, 2, -4, 28),
    ],
    "armed_run.png": [
        (305, 176, 13, 7, -25, 42), (814, 183, 13, 7, -26, 41),
        (1307, 173, 13, 7, -24, 40), (306, 677, 13, 7, -23, 42),
        (815, 685, 13, 7, -21, 41), (1307, 671, 13, 7, -23, 43),
    ],
}


def scale_tips(frame, ends, length):
    """Fit the isolated bamboo beyond the hands to 185 cm, keeping the ferrules intact."""
    delta = ends[1] - ends[0]
    painted = np.linalg.norm(delta)
    extra = (length - painted) / 2
    # Sample only the exposed last 60 px of each tip. No change to the
    # figure, grips, or the section passing in front of the gi.
    y, x = np.indices(frame.shape[:2], dtype=np.float32)
    for tip, axis in zip(ends, (-delta / painted, delta / painted)):
        u, v = axis
        dx, dy = x - tip[0], y - tip[1]
        along = dx * u + dy * v
        area = (along > -60) & (along < extra + 6) & (abs(dx * v - dy * u) < 13)
        shift = extra * np.clip((along[area] + 60) / (40 + extra), 0, 1)
        x[area] -= shift * u
        y[area] -= shift * v
    return cv2.remap(frame, x, y, cv2.INTER_CUBIC)


def read_poses(ppu):
    for filename, poses in SHEETS.items():
        rgba = np.asarray(Image.open(HERE / filename).convert("RGBA"))
        cells = split(rgba, 3, 2)
        for anim, index, pivot, belt, crown, height, left, right in poses:
            pixels, bounds, _, _ = cells[index]
            if bounds is None:
                raise ValueError(f"Missing {filename} cell {index}")
            x0, y0, x1, y1 = map(int, bounds)
            scale = ppu * height / (pivot[1] - crown)
            ends = np.array([left, right], dtype=np.float32)
            # Lock the distance between grounded feet throughout the breath.
            xscale = 63.5 * ppu / (183, 187, 177, 183)[index - 2] if anim == "armed" else scale
            delta = ends[1] - ends[0]
            drawn = np.linalg.norm(delta)
            target = drawn * (185 * ppu) / np.linalg.norm(delta * (xscale, scale))
            margin = max(4, int(np.ceil((target - drawn) / 2)) + 5)
            x0, y0 = x0 - margin, y0 - margin
            source = Image.fromarray(pixels).crop((x0, y0, x1 + margin, y1 + margin))
            stretched = scale_tips(np.asarray(source), ends - [x0, y0], target)
            frame = Image.fromarray(stretched)
            l, t, r, b = frame.getbbox()
            frame = frame.crop((l - 2, t - 2, r + 2, b + 2))
            x0, y0 = x0 + l - 2, y0 + t - 2
            w, h = round(frame.width * xscale), round(frame.height * scale)
            sx, sy = w / frame.width, h / frame.height

            def local(point):
                return [round((point[0] - x0) * sx, 1), round((point[1] - y0) * sy, 1)]

            sprite = frame.resize((w, h), Image.Resampling.LANCZOS)
            cx, cy, ax, ay, bx, by = CHEST[filename][index]
            patch = local((cx, cy)) + [ax * sx, ay * sy, bx * sx, by * sy]
            yield anim, sprite, local(pivot), local(belt) + [belt[2]], patch


def pack():
    base = json.loads((OUT / "sprites.json").read_text(encoding="utf-8"))
    ppu = base["px_per_unit"]
    clips = {}
    items = []
    # Keep the source order within each clip, then pack the tallest frames first.
    for anim, image, pivot, belt, patch in read_poses(ppu):
        entry = dict(atlas=0, rect=None, pivot=pivot, belt=belt, back=False)
        clips.setdefault(anim, []).append(entry)
        items.append((image, entry, patch))
    x = y = 2
    right = row = 0
    for image, entry, _ in sorted(items, key=lambda pair: -pair[0].height):
        w, h = image.size
        if x + w + 2 > 1536:
            x, y, row = 2, y + row + 4, 0
        entry["rect"] = [x, y, w, h]
        x += w + 4
        right, row = max(right, x - 2), max(row, h)
    atlas = Image.new("RGBA", (right, y + row + 2))
    for image, entry, chest in items:
        x, y = entry["rect"][:2]
        atlas.paste(image, (x, y))
        # All poses face the viewer in three-quarter profile. Ignore false
        # detections of the gold back print on the honey-coloured bamboo.
        marks = [p for p in find(np.asarray(image))
                 if p[1] > entry["belt"][1] and np.hypot(*p[2:4]) < 30]
        entry["patches"] = [[round(float(v + offset), 1)
                             for v, offset in zip(mark, (x, y, 0, 0, 0, 0))]
                            for mark in [*marks, chest]]
    data = dict(schema=base["schema"], px_per_unit=ppu, anims=clips)
    atlas.save(OUT / "weapon.webp", quality=96, method=4)
    (OUT / "weapon.json").write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
    print(atlas.size, {key: len(clip) for key, clip in clips.items()})


if __name__ == "__main__":
    pack()
