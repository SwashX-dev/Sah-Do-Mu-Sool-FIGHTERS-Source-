"""Pack Jonathan's painted dual-stick clips into his dedicated weapon atlas.

Run python -B ArtSource/Characters/Jonathan/batons/pack.py from repo.
Requires the existing Tools/art dependencies. Run before the outfit and
signature mask bakers. The legacy single-staff builder is not used.
"""
from pathlib import Path
import json
import sys

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
DEST = ROOT / "Source/Characters/Jonathan/sprites"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools/art"))
from find_patches import find

PPU = 2.2
HEIGHT = 195
# equipped_weapon.gd, _baton(): butt, palm centre and tip on the local X axis.
BUTT, TIP = 15 * PPU, 43 * PPU
CLIPS = {"draw": 2, "armed": 4, "armed_run": 6}


# Full-sheet measurements in source pixels. Each pose records its uniform
# sampling scale, floor pivot, belt knot and tilt, then the lead and rear
# batons. Each baton lists the butt, centre of the fist and far cap.
# Guard heels stay planted across the breathing loop. The run has the same
# contact, passing and drive phases as Jonathan's unarmed six-frame cycle.
POSES = [
    (.840, (242, 460), (252, 296, 12),
     ((333, 412), (365, 421), (467, 448)), ((156, 403), (182, 417), (265, 460))),
    (.847, (751, 453), (753, 207, 7),
     ((841, 258), (864, 230), (934, 144)), ((654, 238), (631, 258), (564, 330))),
    (.852, (1268, 454), (1258, 183, 0),
     ((1329, 167), (1351, 135), (1409, 49)), ((1171, 233), (1149, 255), (1081, 331))),
    (.844, (275, 972), (267, 691, 0),
     ((337, 669), (358, 636), (407, 554)), ((177, 750), (154, 771), (83, 847))),
    (.847, (758, 972), (753, 705, 3),
     ((830, 693), (854, 659), (911, 581)), ((659, 750), (635, 770.5), (561, 844))),
    (.848, (1268, 972), (1259, 701, 0),
     ((1329, 686), (1352, 652), (1406, 569)), ((1169, 751), (1146, 774), (1078, 849))),
    (.750, (265, 485), (290, 208, 18),
     ((397, 170), (416, 135), (476, 36)), ((191, 198), (160, 220), (44, 313))),
    (.776, (765, 481), (788, 204, 16),
     ((863, 180), (882, 142), (938, 42)), ((685, 193), (654, 215), (544, 300))),
    (.771, (1268, 487), (1294, 193, 14),
     ((1373, 162), (1392, 125), (1449, 26)), ((1187, 188), (1156, 210), (1046, 300))),
    (.755, (281, 988), (306, 715, 17),
     ((378, 696), (399, 657), (458, 553)), ((191, 702), (160, 724), (49, 817))),
    (.774, (769, 1001), (792, 706, 15),
     ((859, 693), (880, 655), (940, 551)), ((690, 699), (659, 721), (547, 808))),
    (.759, (1280, 1001), (1305, 695, 13),
     ((1382, 677), (1400, 640), (1454, 541)), ((1199, 697), (1168, 718), (1057, 807))),
]


def figures(filename):
    """Use connected silhouettes so hair and props can extend past cell edges."""
    with Image.open(HERE / filename) as image:
        assert image.mode == "RGBA"
        rgba = np.array(image)
    _, labels, stats, centers = cv2.connectedComponentsWithStats(
        (rgba[..., 3] > 96).astype(np.uint8))
    ids = [k for k in range(1, len(stats)) if stats[k, 4] > 15000]
    assert len(ids) == 6, (filename, stats[ids])
    for k in sorted(ids, key=lambda j: (centers[j, 1] > len(rgba) / 2, centers[j, 0])):
        x, y, w, h, _ = stats[k].tolist()
        assert x > 0 and y > 0 and x + w < rgba.shape[1] and y + h < rgba.shape[0]
        x0, y0 = max(0, x - 5), max(0, y - 5)
        box = np.s_[y0:y+h+5, x0:x+w+5]
        frame = rgba[box].copy()
        connected = cv2.dilate((labels[box] == k).astype(np.uint8), np.ones((7, 7), np.uint8))
        frame[..., 3] *= connected
        frame[frame[..., 3] <= 6] = 0
        yield frame, np.array([x0, y0])


def calibrate(x, y, stick, scale):
    """Sample the painted wood to length about the fixed hand, like Kaden's
    sword calibration. Preserve the end caps, grip, contour and shaft width.
    """
    butt, grip, tip = np.asarray(stick, float)
    direction = (tip - grip) / np.linalg.norm(tip - grip)
    side = np.array([-direction[1], direction[0]])
    dx, dy = x - grip[0], y - grip[1]
    distance = dx * direction[0] + dy * direction[1]
    across = dx * side[0] + dy * side[1]
    # Use each end's own measured centre as the strip can be a few pixels
    # off-axis at the back of a fist. The palm itself stays untouched.
    for sign, end, length in [(-1, butt, BUTT), (1, tip, TIP)]:
        target = length / scale
        source = sign * ((end - grip) @ direction)
        change = source - target
        d = distance * sign
        axis_offset = ((end - grip) @ side) * np.clip(d / target, 0, 1)
        weight = np.clip((10 - np.abs(across - axis_offset)) / 3, 0, 1)
        weight *= np.clip((d - 18) / (target - 24), 0, 1)
        weight *= np.clip((max(source, target) + 10 - d) / 7, 0, 1)
        x += direction[0] * sign * change * weight
        y += direction[1] * sign * change * weight
    return grip, direction, side


def frame(src, origin, pose):
    scale, floor, knot, lead, rear = pose
    # Inverse sample from the premultiplied source. The extra border lets
    # calibrated tips extend into the empty area outside the input crop.
    pad = 36
    h, w = [round(n * scale) + 2 * pad for n in src.shape[:2]]
    y, x = np.indices((2 * h, 2 * w), np.float32)
    x = (x * .5 + .25 - pad) / scale + origin[0] - .5
    y = (y * .5 + .25 - pad) / scale + origin[1] - .5
    weapons = [calibrate(x, y, stick, scale) for stick in (lead, rear)]
    pixels = src.astype(np.float32)
    pixels[..., :3] *= pixels[..., 3:] / 255
    image = cv2.remap(pixels, (x - origin[0]).astype(np.float32),
                      (y - origin[1]).astype(np.float32), cv2.INTER_CUBIC)
    image = cv2.resize(image, (w, h), interpolation=cv2.INTER_AREA)
    image[..., :3] *= 255 / np.maximum(1, image[..., 3:])
    image = np.clip(image + .5, 0, 255).astype(np.uint8)
    image[image[..., 3] <= 6] = 0
    x0, y0, width, height = cv2.boundingRect(image[..., 3])
    assert min(x0, y0, w - x0 - width, h - y0 - height) >= 4
    image = image[y0-4:y0+height+4, x0-4:x0+width+4]
    offset = np.array([pad + 4 - x0, pad + 4 - y0]) - (origin - .5) * scale

    def local(point):
        return np.array(point) * scale + offset

    grips, lines, regions = [], [], []
    for grip, direction, side in weapons:
        g = local(grip)
        a, b = g - direction * BUTT, g + direction * TIP
        # Include both caps and the wrapped grip. The skin baker protects
        # the closed fingers inside the material corridor.
        edge = side * 6.2
        grips.append(g.round(1).tolist())
        lines.append(np.round([a, b], 1).tolist())
        regions.append(np.round([a - edge, b - edge, b + edge, a + edge], 1).tolist())
    return image, dict(atlas=0, pivot=local(floor).round(1).tolist(),
                       belt=local(knot[:2]).round(1).tolist() + [knot[2]], back=False,
                       baked_weapon=True, weapon_style="batons", weapon_grips=grips,
                       weapon_lines=lines, weapon_regions=regions)


def validate(image, info):
    """Check both sockets, their painted centre lines and the belt attachment."""
    alpha = image[..., 3]
    assert not alpha[[0, -1], :].any() and not alpha[:, [0, -1]].any()
    assert len(info["weapon_grips"]) == len(info["weapon_lines"]) == len(info["weapon_regions"]) == 2
    for grip, (a, b) in zip(info["weapon_grips"], info["weapon_lines"], strict=True):
        assert abs(np.linalg.norm(np.subtract(grip, a)) - BUTT) < .2
        assert abs(np.linalg.norm(np.subtract(grip, b)) - TIP) < .2
        assert abs(np.linalg.norm(np.subtract(a, b)) - (BUTT + TIP)) < .2
        samples = np.linspace(a, b, 128).astype(int)
        assert alpha[samples[:, 1], samples[:, 0]].min() > 120, (info["source_pose"], a, b)
    for p in [*info["weapon_grips"], info["belt"][:2]]:
        assert alpha[int(p[1]), int(p[0])] > 220, (info["source_pose"], p)


def main():
    assert json.loads((DEST / "sprites.json").read_text())["px_per_unit"] == PPU
    character = json.loads((DEST.parent / "character.json").read_text(encoding="utf-8"))
    assert character["authored_cm"] == HEIGHT
    atlas = Image.new("RGBA", (2048, 2048))
    data = dict(schema=1, px_per_unit=PPU, authored_cm=HEIGHT, baton_cm=58,
                art_revision="200-dual-short-staffs", unique_frames=sum(CLIPS.values()), anims={})
    run = list(figures("armed_run.png"))
    # The near leg folds behind in the first pass and extends behind in
    # the final drive. Use those two complete repainted poses to keep the
    # shin patch on that leg. The second passing frame was already correct.
    corrected = list(figures("shin_corrections.png"))
    run[1], run[5] = corrected[1], corrected[5]
    sources = [*figures("draw_guard.png"), *run]
    assert len(sources) == len(POSES) == data["unique_frames"]
    x = y = 4
    i = row = 0
    for clip, count in CLIPS.items():
        frames = data["anims"][clip] = []
        for j in range(count):
            image, info = frame(*sources[i], POSES[i])
            info["source_pose"] = f"{clip}{j}"
            validate(image, info)
            h, w = image.shape[:2]
            if x + w + 4 > atlas.width:
                x, y, row = 4, y + row + 8, 0
            assert y + h + 4 <= atlas.height
            atlas.paste(Image.fromarray(image), (x, y))
            info["rect"] = [x, y, w, h]
            cloth = image.copy()
            for region in info["weapon_regions"]:
                cv2.fillPoly(cloth, [np.rint(region).astype(np.int32)], (0, 0, 0, 0))
            patches = find(cloth)
            if clip == "armed_run" and len(patches) == 1:
                # In profile the narrow lapel is below find()'s area
                # threshold. Measure only the chest at double resolution.
                chest = cloth[:int(info["belt"][1])]
                enlarged = cv2.resize(chest, None, fx=2, fy=2, interpolation=cv2.INTER_NEAREST)
                patches.extend(np.asarray(p) / 2 for p in find(enlarged))
            info["patches"] = [[round(float(v) + o, 1) for v, o in
                                zip(p, (x, y, 0, 0, 0, 0))] for p in patches]
            assert len(info["patches"]) == 2, (clip, j, info["patches"])
            frames.append(info)
            x += w + 8
            row = max(row, h)
            i += 1
    atlas = atlas.crop((0, 0, atlas.width, y + row + 4))
    atlas.save(DEST / "weapon.webp", lossless=True, exact=True, method=4)
    (DEST / "weapon.json").write_text(json.dumps(data, separators=(",", ":")) + "\n",
                                       encoding="utf-8", newline="\n")
    print(atlas.size, {k: len(v) for k, v in data["anims"].items()})


if __name__ == "__main__":
    main()
