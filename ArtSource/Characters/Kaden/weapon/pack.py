"""Rebuild Kaden's independent weapon atlas. Run python -B pack.py with
the same Pillow, NumPy and OpenCV dependencies as Tools/art/build_sprites.py.
"""
import json
from pathlib import Path
import sys

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
DEST = ROOT / "Source/Characters/Kaden/sprites"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools/art"))
from find_patches import find

PPU = 2.2
BLADE_CM, TOTAL_CM = 49, 72

# Sheet coordinates: floor pivot, simulated belt attachment, then each
# sword's pommel end, blade-side edge of guard, and point. Use the same
# planted heel for both breathing frames. Run 0 and 3 are airborne.
POSES = [
    ("draw", (313, 583), (321, 365, 0),
     ((277,333), (276,427), (276,587)), ((384,333), (387,427), (387,587))),
    ("draw", (926, 583), (924, 301, 4),
     ((855,277), (805,350), (735,450)), ((1031,277), (1077,352), (1147,451))),
    ("armed", (300, 1236), (307, 910, 0),
     ((200,931), (130,990), (44.5,1072.5)), ((437,862), (488,786), (566.5,687.8))),
    ("armed", (926, 1236), (936, 901, 0),
     ((827,930), (756,989), (670,1073)), ((1064,861), (1115,786), (1193,687.4))),
    ("armed_run", (277,465), (306,247,16),
     ((206,224), (143,251), (59,307)), ((375,201), (432,158), (510,105))),
    ("armed_run", (779,459), (801,254,15),
     ((714,210), (651,238), (567,291)), ((889,214), (949,176), (1033,124))),
    ("armed_run", (1247,473), (1283,218,10),
     ((1206,207), (1144,243), (1065,302.5)), ((1370,189), (1430,147), (1507,95))),
    ("armed_run", (299,975), (328,758,19),
     ((231,717), (169,745), (80,800)), ((410,711), (468,667), (552,613))),
    ("armed_run", (784,971), (806,759,15),
     ((725,726), (661,753), (574,808)), ((888,715), (948,677), (1033,623))),
    ("armed_run", (1245,984), (1281,730,10),
     ((1206,711), (1144,742), (1059,799)), ((1369,700), (1429,658), (1511,604))),
]


def figures(path, cols):
    """Isolate complete silhouettes even when a tip crosses a cell boundary."""
    rgba = np.asarray(Image.open(HERE / path).convert("RGBA"))
    _, labels, stats, centers = cv2.connectedComponentsWithStats(
        (rgba[:, :, 3] > 64).astype(np.uint8))
    ids = [i for i in range(1, len(stats)) if stats[i, 4] > 30000]
    assert len(ids) == cols * 2
    for i in sorted(ids, key=lambda k: (centers[k,1] > len(rgba)/2, centers[k,0])):
        x, y, w, h, _ = stats[i].tolist()
        box = np.s_[y-4:y+h+4, x-4:x+w+4]
        crop = rgba[box].astype(np.float32)
        mask = cv2.dilate((labels[box] == i).astype(np.uint8), np.ones((5,5), np.uint8))
        alpha = np.clip((crop[:, :, 3] - 8) / 238, 0, 1) * mask
        crop[:, :, :3] *= alpha[:, :, None]
        crop[:, :, 3] = 255 * alpha
        yield crop, (x-4, y-4)


def calibrate(x, y, sword, scale):
    """Map output texels to the painted sword along its own axis. Calibrate
    hilt and blade separately about the closed fist, retaining painted widths.
    """
    pommel, guard, tip = np.asarray(sword, np.float32)
    blade = np.linalg.norm(tip - guard)
    dx, dy = (tip - guard) / blade
    hilt = float((guard - pommel) @ np.array([dx, dy]))
    s = (x - guard[0])*dx + (y - guard[1])*dy
    lateral = (x - guard[0])*dy - (y - guard[1])*dx
    distance = np.abs(lateral)
    new_hilt = (TOTAL_CM - BLADE_CM)*PPU/scale
    new_blade = BLADE_CM*PPU/scale
    shift = (new_hilt - hilt)/2
    # Anchor the hand. Outside the weapon feather back into unchanged art.
    delta = np.interp(s, [-hilt-24, shift-new_hilt, shift, shift+new_blade,
                          shift+new_blade+12],
                      [0, shift, -shift, blade-new_blade-shift, 0])
    width = np.interp(s, [-hilt, -hilt/2, -12, 5, 25, new_blade],
                      [19, 27, 33, 32, 21, 14]) * (.661/scale)
    weight = np.clip((width+5-distance)/5, 0, 1)
    if sword == POSES[1][3]:
        # The trailing blade just grazes the near shin. Follow the taper
        # of its painted outline to leave the trouser seam in place.
        edge = np.interp(s, [0, 22, 110, 118, 145, 160], [34, 12, 12, 11, 5, 2])
        weight[lateral > edge] = 0
    delta *= weight
    x += dx * delta
    y += dy * delta


def frame(src, origin, pose, shin=None):
    name, floor, knot, rear, lead = pose
    scale = .85 if name == "armed_run" else .661
    # Oversample once in premultiplied alpha, including transparent margin
    # for the calibrated sword tips extending beyond the original canvas.
    h, w = src.shape[:2]
    y, x = np.indices((round(h*scale+100)*2, round(w*scale+100)*2), np.float32)
    x = (x*.5 + .25 - 50)/scale + origin[0] - .5
    y = (y*.5 + .25 - 50)/scale + origin[1] - .5
    for sword in (rear, lead):
        calibrate(x, y, sword, scale)
    img = cv2.remap(src, x-origin[0], y-origin[1], cv2.INTER_CUBIC)
    if shin is not None:
        # The final passing pose has a blank raised shin. Pack the matching
        # painted name patch from the other passing pose onto this cuff.
        donor, (ox, oy) = shin
        corners = np.float32([[1227,360],[1245,367],[1221,426],[1199,420]])
        target = np.float32([[1345,749],[1364,759],[1330,819],[1311,809]])
        uv = cv2.getPerspectiveTransform(target, corners - np.float32([ox, oy]))
        quad = np.rint(((target - np.float32(origin) + .5)*scale + 50)*2 - .5).astype(np.int32)
        mask = cv2.fillConvexPoly(np.zeros(img.shape[:2], np.uint8), quad, 1)
        hit = cv2.dilate(mask, np.ones((9,9), np.uint8)) > 0
        points = np.stack([x[hit], y[hit]], -1).reshape(-1, 1, 2)
        samples = cv2.perspectiveTransform(points, uv)
        img[hit] = cv2.remap(donor, samples, None, cv2.INTER_CUBIC)[:, 0]
    img = cv2.resize(img, None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA)
    img[:, :, :3] *= 255 / np.maximum(1, img[:, :, 3:])
    img = np.clip(img+.5, 0, 255).astype(np.uint8)
    x0, y0, w, h = cv2.boundingRect((img[:, :, 3] > 12).astype(np.uint8))
    assert x0 > 2 and y0 > 2 and x0+w+2 < img.shape[1] and y0+h+2 < img.shape[0]
    img = img[y0-2:y0+h+2, x0-2:x0+w+2]
    offset = np.array([52-x0, 52-y0]) - np.array(origin)*scale
    pivot = (np.array(floor)*scale + offset).round(1).tolist()
    belt = (np.array(knot[:2])*scale + offset).round(1).tolist() + [knot[2]]
    return img, dict(atlas=0, pivot=pivot, belt=belt, back=False)


def main():
    assert json.loads((DEST / "sprites.json").read_text())["px_per_unit"] == PPU
    sources = [*figures("draw_guard.png", 2), *figures("armed_run.png", 3)]
    data = dict(schema=1, px_per_unit=PPU, anims={})
    atlas = Image.new("RGBA", (1536, 1536))
    x = y = 2
    row_h = 0
    for i, ((src, origin), pose) in enumerate(zip(sources, POSES, strict=True)):
        img, info = frame(src, origin, pose, shin=sources[6] if i == 9 else None)
        h, w = img.shape[:2]
        if i in (4, 7):
            x, y, row_h = 2, y+row_h+4, 0
        assert x+w+2 <= atlas.width and y+h+2 <= atlas.height
        atlas.paste(Image.fromarray(img), (x, y))
        info["rect"] = [x, y, w, h]
        patches = find(img)
        if patches:
            info["patches"] = [[round(float(v)+o, 1) for v, o in
                                zip(patch, (x,y,0,0,0,0))] for patch in patches]
        data["anims"].setdefault(pose[0], []).append(info)
        x += w+4
        row_h = max(row_h, h)
    atlas = atlas.crop((0, 0, max(f["rect"][0]+f["rect"][2] for frames in
                        data["anims"].values() for f in frames)+2, y+row_h+2))
    atlas.save(DEST / "weapon.webp", lossless=True, exact=True, method=4)
    (DEST / "weapon.json").write_text(json.dumps(data, separators=(",", ":")) + "\n")
    print(atlas.size, {k:len(v) for k,v in data["anims"].items()})


if __name__ == "__main__":
    main()
