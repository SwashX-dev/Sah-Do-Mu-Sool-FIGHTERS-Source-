"""Repack Logan's painted weapon animations. Run with the dependencies in Tools/art."""
import json
import math
from pathlib import Path
import sys

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OUT = ROOT / "Source/Characters/Logan/sprites"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools/art"))
from find_patches import find

PPU = json.loads((OUT / "sprites.json").read_text())["px_per_unit"]
CELL = 512
# Measured in the original sheets. Each row gives the floor pivot, belt knot
# and tilt, both staff tips, and the free bamboo at each end (clear of Logan).
# Put simulated tails behind the painting when the grip crosses his belt.
DRAW_GUARD = [
    ((246, 469), (242, 356, 16), (39, 458), (472, 458), (70, 83)),
    ((750, 471), (743, 285, 13), (554, 258), (974, 417), (76, 85)),
    ((1253, 471), (1253, 228, 2), (1113, 46), (1468, 351), (71, 95)),
    ((244, 1002), (244, 732, 1), (100, 530), (456, 854), (82, 88)),
    ((748, 1002), (752, 717, 0), (604, 515), (955, 832), (84, 88)),
    ((1253, 1002), (1253, 756, 3), (1096, 573), (1481, 867), (75, 95)),
]
RUN = [
    ((267, 476), (299, 211, 24), (27, 117), (497, 304), (160, 120)),
    ((768, 468), (800, 219, 25), (536, 130), (998, 316), (160, 120)),
    ((1269, 468), (1302, 220, 23), (1040, 138), (1516, 317), (160, 120)),
    ((266, 987), (298, 723, 24), (31, 633), (497, 818), (160, 120)),
    ((767, 980), (799, 731, 25), (536, 643), (998, 827), (160, 120)),
    ((1270, 981), (1303, 732, 23), (1034, 645), (1514, 828), (160, 120)),
]
# Visible lettering in packed pixels relative to the belt. The guard pole
# occludes the lower edge of the chest strip and must never be mirrored
# inside it. Running lapels are too narrow for automatic patch detection.
LAPELS = [
    (20.5, -56, 10, 1.6, -4, 29),
    (21.2, -57.5, 11.2, 2.2, -5.5, 22),
    (19.5, -56.5, 10.2, 1.7, -4, 24),
    (21.2, -57, 10.5, 1.6, -4, 28),
    (31.2, -32.8, 7, 5, -17, 24),
    (29.8, -34, 7, 5, -19, 26),
    (28.8, -37.5, 7, 5, -17, 23),
    (28.8, -30.5, 7, 5, -18, 24),
    (29.5, -34, 7, 5, -18, 25),
    (30.5, -37, 7, 5, -17, 24),
]


def calibrate_tips(pixels, start, end, free, scale):
    """Resample only the exposed shaft along its axis to match 185 world units.

    The two ferrules travel intact. Both grips, wrap, and body stay at 1:1.
    All samples come from this cel's own premultiplied painting.
    """
    axis = end - start
    length = math.hypot(*axis)
    extra = (185 * PPU / scale - length) / 2
    unit = axis / length
    yy, xx = np.indices(pixels.shape[:2], dtype=np.float32)
    u, v = xx.copy(), yy.copy()
    for tip, (dx, dy), span in zip((start, end), (unit, -unit), free):
        along = (xx - tip[0]) * dx + (yy - tip[1]) * dy
        across = (yy - tip[1]) * dx - (xx - tip[0]) * dy
        step = extra * np.clip((span - along) / (span - 20 + extra), 0, 1)
        step[(abs(across) > 13) | (along < -extra - 5)] = 0
        u += step * dx
        v += step * dy
    return cv2.remap(pixels, u, v, cv2.INTER_LINEAR)


def frames(sheet, measurements, scale):
    source = np.asarray(Image.open(HERE / sheet))
    assert source.shape == (1024, 1536, 4)
    for i, (pivot, belt, start, end, free) in enumerate(measurements):
        x, y = (i % 3) * CELL, (i // 3) * CELL
        cell = source[y:y + CELL, x:x + CELL].copy()
        # Suppress faint alpha noise away from the ink, preserving antialiasing.
        alpha = cell[..., 3]
        alpha[alpha < 12] = 0
        alpha[alpha >= 250] = 255
        pm = cv2.copyMakeBorder(cell, 80, 80, 80, 80, cv2.BORDER_CONSTANT).astype(np.float32)
        pm[..., :3] *= pm[..., 3:] / 255
        off = np.array([x - 80, y - 80])
        pm = calibrate_tips(pm, start - off, end - off, free, scale)
        left, top, w, h = cv2.boundingRect((pm[..., 3] > 45).astype(np.uint8))
        left -= 4
        top -= 4
        w += 8
        h += 8
        cut = pm[top:top + h, left:left + w]
        size = (round(w * scale), round(h * scale))
        out = cv2.resize(cut, size, interpolation=cv2.INTER_AREA)
        out[..., :3] *= 255 / np.maximum(out[..., 3:], 1)
        image = Image.fromarray(np.clip(out, 0, 255).round().astype(np.uint8))
        origin = off + (left, top)
        ratio = np.array(size) / (w, h)

        def local(point):
            return ((point - origin) * ratio).round(1).tolist()

        yield image, dict(atlas=0, pivot=local(pivot), belt=local(belt[:2]) + [belt[2]],
                          back=measurements is RUN or i < 2)


def main():
    # Standing keys average 465 source pixels from hair to floor. In the
    # running set use the same head scale as the existing six-step stride.
    guard = list(frames("draw_guard.png", DRAW_GUARD, 155 * PPU / 465))
    run = list(frames("armed_run.png", RUN, 142 * PPU / 432))
    clips = {"draw": guard[:2], "armed": guard[2:], "armed_run": run}
    entries = [pair for clip in clips.values() for pair in clip]
    x = y = 4
    width = row_h = 0
    for image, info in sorted(entries, key=lambda pair: -pair[0].height):
        if x + image.width + 4 > 1736:
            x, y, row_h = 4, y + row_h + 8, 0
        info["rect"] = [x, y, *image.size]
        x += image.width + 8
        width = max(width, x - 4)
        row_h = max(row_h, image.height)
    atlas = Image.new("RGBA", (width, y + row_h + 4))
    for i, (image, info) in enumerate(entries):
        x, y = info["rect"][:2]
        atlas.paste(image, (x, y))
        # The gold bamboo is not a back print. Keep only compact name strips.
        strips = [p for p in find(np.asarray(image)) if math.hypot(*p[2:4]) < 25]
        if i >= 2:
            bx, by, _ = info["belt"]
            dx, dy, *axes = LAPELS[i - 2]
            strips = [p for p in strips if p[1] > by]
            strips.append([round(bx) + dx, round(by) + dy, *axes])
        marks = [[round(float(k + d), 1) for k, d in zip(p, (x, y, 0, 0, 0, 0))]
                 for p in strips]
        if marks:
            info["patches"] = marks
    atlas.save(OUT / "weapon.webp", quality=95, method=5)
    anims = {name: [f for _, f in clip] for name, clip in clips.items()}
    data = {"schema": 1, "px_per_unit": PPU, "anims": anims}
    (OUT / "weapon.json").write_text(json.dumps(data, separators=(",", ":")) + "\n")
    print(atlas.size, {name: len(c) for name, c in clips.items()})


if __name__ == "__main__":
    main()
