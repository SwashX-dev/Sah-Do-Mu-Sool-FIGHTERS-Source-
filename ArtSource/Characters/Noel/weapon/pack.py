"""Pack Noel's two transparent 3x2 sheets. Run with Python, Pillow, NumPy and OpenCV.

Marks are absolute source pixels: left cap, right cap, belt knot, floor pivot,
belt angle in degrees. The run has two airborne splits, on frames 0 and 3.
"""
import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[3] / "Source/Characters/Noel/sprites"
PPU = json.loads((OUT / "sprites.json").read_text())["px_per_unit"]
# 336 px from crown to ground in high idle. The wisp sits above that.
SCALE = 336 / (1003 - 534)
MARKS = {
    "guard": [
        ((66, 468), (460, 468), (254, 338), (255, 478), 0),
        ((560, 371), (982, 291), (744, 244), (742, 477), 5),
        ((1127, 318), (1456, 80), (1279, 226), (1260, 478), 5),
        ((115, 830), (445, 597), (270, 738), (256, 1003), 5),
        ((629, 825), (952, 576), (782, 726), (766, 1003), 5),
        ((1127, 835), (1457, 602), (1278, 746), (1264, 1003), 5),
    ],
    "run": [
        ((136, 285), (521, 143), (310, 229), (276, 459), 18),
        ((637, 291), (996, 156), (800, 241), (769, 473), 18),
        ((1129, 271), (1511, 126), (1307, 212), (1264, 473), 18),
        ((111, 783), (496, 648), (288, 735), (252, 976), 18),
        ((629, 784), (1006, 655), (795, 740), (760, 989), 18),
        ((1116, 772), (1510, 632), (1294, 722), (1256, 990), 18),
    ],
}


def calibrate_tips(rgba, tips):
    """Resample only the exposed wood near each end to match the 151 cm prop.

    Use the original painted end caps at their original size. The entire body,
    both fists and the wrap between them stay untouched in every drawing.
    """
    length = np.linalg.norm(tips[1] - tips[0])
    extra = (151 * PPU / SCALE - length) / 2
    y, x = np.indices(rgba.shape[:2], dtype=np.float32)
    sx, sy = x.copy(), y.copy()
    for a, b in (tips, tips[::-1]):
        dx, dy = (b - a) / length
        along = (x - a[0]) * dx + (y - a[1]) * dy
        across = (y - a[1]) * dx - (x - a[0]) * dy
        # The interval 16..25 is bare shaft, clear of fingers and the silhouette.
        strip = (abs(across) < 12) & (along > -extra - 4) & (along < 25)
        shift = extra * np.clip((25 - along[strip]) / (9 + extra), 0, 1)
        sx[strip] += dx * shift
        sy[strip] += dy * shift
    return cv2.remap(rgba, sx, sy, cv2.INTER_CUBIC, borderMode=cv2.BORDER_CONSTANT)


def unpack(name):
    raw = np.asarray(Image.open(HERE / (name + ".png")).convert("RGBA"))
    n, labels, bounds, centers = cv2.connectedComponentsWithStats(
        (raw[..., 3] > 80).astype(np.uint8))
    # Outstretched feet can cross nominal cell boundaries.
    ids = [i for i in range(1, n) if bounds[i, 4] > 10000]
    ids.sort(key=lambda i: (centers[i, 1] > raw.shape[0] / 2, centers[i, 0]))
    assert len(ids) == len(MARKS[name]) == 6
    for i, (left, right, knot, floor, angle) in zip(ids, MARKS[name]):
        x, y, w, h, _ = bounds[i]
        box = np.s_[y-2:y+h+2, x-2:x+w+2]
        rgba = raw[box].copy()
        mask = cv2.dilate((labels[box] == i).astype(np.uint8), np.ones((5, 5), np.uint8))
        rgba[..., 3] *= mask
        pad = 48
        rgba = np.pad(rgba, ((pad, pad), (pad, pad), (0, 0)))
        origin = np.array([x-2-pad, y-2-pad])
        tips = np.array([left, right]) - origin
        rgba = calibrate_tips(rgba, tips)
        rgba[rgba[..., 3] < 8] = 0
        image = Image.fromarray(rgba)
        x0, y0, x1, y1 = image.getbbox()
        image = image.crop((x0-3, y0-3, x1+3, y1+3))
        origin += [x0-3, y0-3]
        size = tuple(round(v * SCALE) for v in image.size)
        ratio = np.array(size) / image.size

        def local(point):
            return np.round((np.array(point) - origin) * ratio, 1).tolist()

        yield image.resize(size, Image.Resampling.LANCZOS), {
            "atlas": 0,
            "pivot": local(floor),
            "belt": local(knot) + [angle],
            # In the low running carry, the staff passes in front of the knot.
            "back": name == "run",
        }


def pack():
    guard = list(unpack("guard"))
    clips = {"draw": guard[:2], "armed": guard[2:], "armed_run": list(unpack("run"))}
    meta = {"schema": 1, "px_per_unit": PPU, "anims": {}}
    frames = [(key, im, f) for key, clip in clips.items() for im, f in clip]
    rows = [frames[i:i+3] for i in range(0, len(frames), 3)]
    width = max(sum(im.width + 8 for _, im, _ in row) for row in rows)
    height = sum(max(im.height for _, im, _ in row) + 8 for row in rows)
    atlas = Image.new("RGBA", (width, height))
    y = 4
    for row in rows:
        x = 4
        for key, image, frame in row:
            atlas.paste(image, (x, y))
            frame["rect"] = [x, y, *image.size]
            meta["anims"].setdefault(key, []).append(frame)
            x += image.width + 8
        y += max(im.height for _, im, _ in row) + 8
    # Lanczos can leave an almost invisible halo a few pixels beyond a
    # foot or staff cap. Keep source and GPU coverage bounds in sync.
    atlas.putalpha(atlas.getchannel("A").point(lambda a: 0 if a < 12 else a))
    atlas.save(OUT / "weapon.webp", lossless=True, method=4)
    (OUT / "weapon.json").write_text(json.dumps(meta, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    pack()
