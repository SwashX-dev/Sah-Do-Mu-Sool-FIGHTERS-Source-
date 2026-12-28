"""Extract the complete twin-fan paintings. Run through ../pack.py --only weapon."""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image

from pack import ART, CM, PPU, cells, find_patches, measurements, write

HERE = Path(__file__).resolve().parent
# Attack order is preparation, contact, follow-through, recovery,
# secondary contact, between strokes, end of windup (same as the roster).
CLIPS = {
    "draw": "d0 d1 d2 d3 d4 d5",
    "armed": "g0 g1",
    "armed_run": "r0 r1 r2 r3 r4 r5",
    "armed_jump": "m0 m1 m2 m3",
    "armed_djump": "a0 m1 m2 m3",
    "armed_fall": "m4 m5",
    "armed_land": "m6 m7",
    "armed_crouch": "m0",
    "armed_block": "b0 b1",
    "armed_spotdodge": "m8 m9",
    "armed_airdodge": "m10 m11",
    "weapon_light1": "p0 p1 p2 g0 p6 p3 p0",
    "weapon_light2": "p3 p2 p7 g0 p1 p0 p3",
    "weapon_light3": "b0 p6 p7 g0 p1 p3 b1",
    "weapon_light_side": "g1 p1 p6 g0 p2 p0 p3",
    "weapon_light_up": "p4 p11 p5 g0 p5 p8 p8",
    "weapon_light_down": "p8 p9 p10 g0 p10 p4 p8",
    "weapon_heavy_side": "p0 p6 p7 g0 p1 b0 p3",
    "weapon_heavy_up": "p4 p5 p11 g0 p11 p8 p4",
    "weapon_heavy_down": "p4 p9 p10 g0 p10 p8 p8",
    "weapon_air_n": "a0 a1 a2 a3 a7 a3 a4",
    "weapon_air_f": "a4 a5 a7 a3 a5 a0 a4",
    "weapon_air_b": "a0 a6 a2 a3 a2 a0 a1",
    "weapon_air_u": "a3 a8 a9 m4 a9 a4 a4",
    "weapon_air_d": "a0 a10 a11 m4 a11 a7 a7",
    "fan_open": "d1 d2 d3 d4 d5",
    "fan_close": "d5 d4 d3 d2 d1",
    "twin_tempest": "d1 d2 d3 d4 d5 p7 p2 p1 p9 p10 p11 p5 b0 b1 p6 p7 g0",
}


def extract(sheet, marks):
    figures = cells(HERE / (sheet + ".png"), len(marks))
    for i, (label, row) in enumerate(marks):
        src, box, _, _ = figures[i]
        assert box is not None, (sheet, label)
        key = label.lstrip("!")
        h, bx, by, angle, origin, lift, *fans = row
        left, top, right, bottom = map(int, box)
        assert left >= 3 and top >= 3 and right + 3 <= src.shape[1] and bottom + 3 <= src.shape[0]
        scale = h / (bottom - top)
        left, top, right, bottom = left - 3, top - 3, right + 3, bottom + 3
        img = Image.fromarray(src[top:bottom, left:right]).convert("RGBa")
        size = round(img.width * scale), round(img.height * scale)
        sx, sy = size[0] / img.width, size[1] / img.height
        img = img.resize(size, Image.Resampling.LANCZOS).convert("RGBA")

        def local(x, y):
            return [round((x - left) * sx, 1), round((y - top) * sy, 1)]

        def clipped(x, y):
            u, v = local(x, y)
            return [max(0, min(u, img.width - 1)), max(0, min(v, img.height - 1))]

        pivot = local(origin, bottom - 5)
        pivot[1] = round(pivot[1] + lift, 1)
        if key.startswith("a") or key in ("m1", "m2", "m3", "m4", "m5", "m10", "m11"):
            pivot[1] = round(max(pivot[1], local(bx, by)[1] + CM * .47 * PPU), 1)
        grips, lines, regions, openings = [], [], [], []
        for gx, gy, tx, ty, spread in (fans[:5], fans[5:]):
            grips.append(local(gx, gy))
            lines.append([local(gx, gy), local(tx, ty)])
            openings.append(spread)
            # Polygons follow each silk arc separately, including the narrow
            # folded states. Skin exclusion is handled by the outfit baker.
            theta = math.atan2(ty - gy, tx - gx)
            radius = math.hypot(tx - gx, ty - gy) + 5
            if spread:
                half = math.radians(spread / 2 + 3)
                arc = np.linspace(theta - half, theta + half, 19)
                polygon = [local(gx, gy)] + [clipped(gx + radius * math.cos(t), gy + radius * math.sin(t)) for t in arc]
            else:
                u, v = 8 * math.sin(theta), -8 * math.cos(theta)
                polygon = [clipped(gx + u, gy + v), clipped(tx + u, ty + v),
                           clipped(tx - u, ty - v), clipped(gx - u, gy - v)]
            regions.append(polygon)
        frame = dict(atlas=0, pivot=pivot, belt=local(bx, by) + [angle], back=label.startswith("!"),
                     weapon_grips=grips, weapon_lines=lines, weapon_regions=regions,
                     fan_open_degrees=openings, weapon_style="fans", baked_weapon=True,
                     source_pose=key, source_sheet=sheet + ".png")
        yield key, img, frame


def pack():
    rows = measurements(HERE / "poses.txt")
    images = {}
    for sheet, marks in rows.items():
        for key, image, frame in extract(sheet, marks):
            assert key not in images, key
            images[key] = image, frame
    assert set(images) == {k for seq in CLIPS.values() for k in seq.split()}
    atlas = Image.new("RGBA", (4096, 4096))
    x = y = 4
    height = 0
    for image, frame in sorted(images.values(), key=lambda pair: -pair[0].height):
        if x + image.width + 4 > atlas.width:
            x, y, height = 4, y + height + 8, 0
        assert y + image.height + 4 <= atlas.height
        atlas.paste(image, (x, y))
        frame["rect"] = [x, y, image.width, image.height]
        frame["patches"] = [
            [round(float(q) + offset, 1) for q, offset in zip(p, (x, y, 0, 0, 0, 0))]
            for p in find_patches.find(np.asarray(image))
        ]
        x += image.width + 8
        height = max(height, image.height)
    atlas = atlas.crop((0, 0, atlas.width, y + height + 4))
    atlas.save(ART / "weapon.webp", lossless=True, method=4, exact=True)
    data = dict(schema=1, px_per_unit=PPU, authored_cm=CM, art_revision="twin-tempest",
                unique_frames=len(images), anims={name: [images[k][1] for k in seq.split()]
                                                for name, seq in CLIPS.items()})
    write(ART / "weapon.json", data)
    print(f"Fans: {len(images)} paintings, {len(CLIPS)} clips, {atlas.width} x {atlas.height}")
