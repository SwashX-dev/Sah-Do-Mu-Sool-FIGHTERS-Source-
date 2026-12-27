"""Rebuild Isaiah's painted staff animations with the normal art tool dependencies.

    python ArtSource/Characters/Isaiah/weapon/pack.py

Only writes Isaiah's weapon.webp and weapon.json. Source measurements are in
full sheet pixels. Only whole drawings are placed in the atlas.
"""
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OUT = ROOT / "Source" / "Characters" / "Isaiah" / "sprites"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools" / "art"))
from find_patches import find

PPU = json.loads((OUT / "sprites.json").read_text(encoding="utf-8"))["px_per_unit"]

# (clip, crop edges, floor pivot, belt anchor and angle, packed size)
# The two distinct source grids have different aspect ratios. At 2.2 px per
# unit the staff should measure 407 px from cap to cap. Four guard cels share
# the same foot positions. The two flight phases of the run clear the floor.
SHEETS = [
    ("guard.png", [
        ("draw",  (141, 38, 659, 329),   (392, 323),  (397, 198, 0),  (413, 284)),
        ("draw",  (875, 2, 1395, 329),   (1121, 323), (1132, 183, 0), (413, 314)),
        ("armed", (133, 348, 685, 674),  (341, 668),  (329, 528, 0),  (412, 323)),
        ("armed", (874, 341, 1428, 674), (1084.2, 668), (1071, 518, 0), (412, 330)),
        ("armed", (136, 675, 684, 1019), (341.3, 1013), (330, 857, 0),  (409, 339)),
        ("armed", (871, 685, 1427, 1019), (1084.2, 1013), (1070, 864, 0), (413, 330)),
    ]),
    ("run.png", [
        ("armed_run", (83, 19, 603, 403),    (288, 411),  (303, 186, 16),  (418, 316)),
        ("armed_run", (685, 19, 1198, 406),  (881, 400),  (898, 186, 16),  (413, 318)),
        ("armed_run", (89, 431, 599, 831),   (284, 825),  (301, 591, 14),  (412, 328)),
        ("armed_run", (665, 433, 1206, 790), (887, 830),  (904, 596, 14),  (434, 293)),
    ]),
    # The fifth cel has its own drawing to keep the shin marking on the lifted leg.
    ("passing.png", [
        ("armed_run", (191, 2, 1403, 1020), (672, 1007), (714, 415, 16), (414, 317)),
    ]),
    ("run.png", [
        ("armed_run", (692, 847, 1207, 1247), (881, 1241), (899, 1004, 14), (413, 328)),
    ]),
]

def build():
    clips = {"draw": [], "armed": [], "armed_run": []}
    frames = []
    for name, poses in SHEETS:
        sheet = Image.open(HERE / name).convert("RGBA")
        for clip, box, root, belt, size in poses:
            x, y, right, bottom = box
            w, h = size
            tile = sheet.crop(box)
            # Discard near-transparent noise and keep antialiasing on the contour.
            tile.putalpha(tile.getchannel("A").point(lambda a: 0 if a < 15 else a))
            tile = tile.resize(size, Image.Resampling.LANCZOS)
            sx, sy = w / (right - x), h / (bottom - y)

            def local(point):
                return [round((point[0] - x) * sx, 1), round((point[1] - y) * sy, 1)]

            frames.append((clip, tile, local(root), [*local(belt), belt[2]]))

    # Four-pixel transparent gutters around every frame, including the sheet edge.
    cols = 4
    stride = max(t.width for _, t, _, _ in frames) + 8
    rows = [frames[i:i + cols] for i in range(0, len(frames), cols)]
    heights = [max(t.height for _, t, _, _ in row) + 8 for row in rows]
    atlas = Image.new("RGBA", (cols * stride, sum(heights)))
    y = 4
    for row, height in zip(rows, heights):
        for i, (clip, tile, pivot, belt) in enumerate(row):
            x = 4 + i * stride
            atlas.paste(tile, (x, y))
            frame = dict(atlas=0, rect=[x, y, *tile.size], pivot=pivot, belt=belt, back=False)
            # He faces forward or to the right throughout. The gold staff
            # can fool the back-print detector, keep only name patch sizes.
            patches = [p for p in find(np.asarray(tile))
                       if np.linalg.norm(p[2:4]) < 27 and np.linalg.norm(p[4:]) < 70]
            if patches:
                frame["patches"] = [[round(v + off, 1) for v, off in zip(p, (x, y, 0, 0, 0, 0))]
                                    for p in patches]
            clips[clip].append(frame)
        y += height

    # Lanczos can leave an almost invisible halo a few pixels beyond a
    # foot or staff cap. Keep source and GPU coverage bounds in sync.
    atlas.putalpha(atlas.getchannel("A").point(lambda a: 0 if a < 12 else a))
    atlas.save(OUT / "weapon.webp", quality=95, method=4)
    data = dict(schema=1, px_per_unit=PPU, anims=clips)
    (OUT / "weapon.json").write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")


if __name__ == "__main__":
    build()
