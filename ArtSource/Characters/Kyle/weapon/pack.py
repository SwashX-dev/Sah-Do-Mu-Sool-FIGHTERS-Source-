"""Pack Kyle's painted staff cels. Run with Python 3.10+, Pillow, numpy, opencv-python."""
import json
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
OUT = ROOT / 'Source/Characters/Kyle/sprites'
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'Tools/art'))
import find_patches

BASE = json.loads((OUT / 'sprites.json').read_text(encoding='utf8'))
PPU = BASE['px_per_unit']
STAFF = 238 * PPU
GUTTER = 10  # The renderer samples 8 atlas pixels beyond the frame.


# Coordinates measured in the three original PNGs. Each entry records the crop,
# resize factor, floor pivot, belt buckle and tilt, then the two cap endpoints.
# The last two values give the lengths of unobstructed bamboo at the ends.
# At 2.2 px/unit, high idle is 321 px from the crown to the sole.
CELS = {
    'draw': [
        ((0, 0, 1199, 580), .400, (504, 541), (542, 337, 12), (24, 531), (1176, 531), (300, 350)),
        ((0, 580, 1199, 1312), .420, (502, 1293), (513, 939, 9), (26, 1149), (1178, 702), (290, 310)),
    ],
    'armed': [
        ((0, 0, 543, 724), .523, (260, 704), (282, 341, 2), (316, 707), (396, 8), (0, 198)),
        ((543, 0, 1086, 724), .523, (801, 704), (817, 339, 1), (805, 707), (951, 8), (0, 198)),
        ((1086, 0, 1629, 724), .523, (1344, 704), (1357, 347, 2), (1322, 707), (1532, 20), (0, 195)),
        ((1629, 0, 2172, 724), .523, (1886, 704), (1902, 347, 2), (1880, 707), (2047, 13), (0, 200)),
    ],
    'armed_run': [
        ((0, 0, 591, 445), .750, (219, 429), (238, 193, 17), (19, 239), (573, 151), (110, 141)),
        ((591, 0, 1182, 445), .750, (810, 428), (826, 194, 19), (611, 239), (1164, 158), (110, 141)),
        ((1182, 0, 1774, 445), .763, (1401, 429), (1420, 186, 14), (1202, 227), (1755, 137), (110, 141)),
        ((0, 445, 591, 887), .750, (219, 870), (238, 634, 16), (19, 680), (573, 593), (110, 141)),
        ((591, 445, 1182, 887), .750, (810, 871), (825, 635, 17), (611, 679), (1164, 593), (110, 141)),
        ((1182, 445, 1774, 887), .763, (1401, 875), (1420, 631, 14), (1202, 671), (1755, 585), (110, 141)),
    ],
}


def cel(sheet, box, scale, pivot, belt, butt, tip, margins):
    """Resize a painted cel, giving its free ends separate longitudinal scales.

    Only sample the original artwork. The grip and entire body stay at body
    scale. The guard's grounded ferrule stays planted. The run and pickup
    distribute the length adjustment evenly around the centre wrap.
    """
    rgba = np.asarray(sheet.crop(box)).copy()
    alpha = rgba[:, :, 3]
    # Discard isolated translucent flecks while retaining the antialiased edge.
    _, labels, stats, _ = cv2.connectedComponentsWithStats((alpha > 75).astype('uint8'))
    main = (labels == 1 + stats[1:, 4].argmax()).astype('uint8')
    alpha *= cv2.dilate(main, np.ones((5, 5), np.uint8))
    x, y, w, h = cv2.boundingRect(main)
    lo = np.array(box[:2]) + (x, y)
    hi = lo + (w, h)
    span = np.subtract(tip, butt)
    length = np.linalg.norm(span)
    direction = span / length
    extra = (STAFF / scale - length) / np.count_nonzero(margins)
    for point, sign, free in zip([butt, tip], [-1, 1], margins):
        if free:
            end = point + sign * direction * extra
            lo = np.minimum(lo, end - 18)
            hi = np.maximum(hi, end + 18)

    origin = np.floor(lo * scale) - 4
    width, height = (np.ceil(hi * scale) + 4 - origin).astype(int)
    # Two samples along each axis for clean outlines at game scale.
    v, u = np.indices((2 * height, 2 * width), dtype='float32')
    u = ((u + .5) * .5 + origin[0]) / scale - .5
    v = ((v + .5) * .5 + origin[1]) / scale - .5
    for point, sign, free in zip([butt, tip], [-1, 1], margins):
        if not free:
            continue
        dx, dy = sign * direction
        along = (u - point[0]) * dx + (v - point[1]) * dy
        across = (v - point[1]) * dx - (u - point[0]) * dy
        cap = 28 if free > 160 else 22
        shift = extra * np.clip((along + free) / (free + extra - cap), 0, 1)
        shift[np.abs(across) > 26] = 0
        u -= shift * dx
        v -= shift * dy

    # Premultiplied colour keeps the outline clean over both light and dark stages.
    pm = np.asarray(Image.fromarray(rgba).convert('RGBa'))
    pixels = cv2.remap(pm, (u - box[0]).astype('float32'), (v - box[1]).astype('float32'),
                       cv2.INTER_CUBIC, borderMode=cv2.BORDER_CONSTANT)
    pixels = cv2.resize(pixels, (width, height), interpolation=cv2.INTER_AREA)
    pixels[pixels[:, :, 3] == 0] = 0
    image = Image.fromarray(pixels, 'RGBa').convert('RGBA')
    l, t, r, b = image.getbbox()
    image = image.crop((l - 2, t - 2, r + 2, b + 2))
    origin += (l - 2, t - 2)

    def local(p):
        return [round(float(c), 1) for c in np.multiply(p[:2], scale) - origin]

    return image, local(pivot), [*local(belt), belt[2]]


def pack(clips):
    atlas = Image.new('RGBA', (2048, 2048))
    anims = {}
    x = y = GUTTER
    row = right = 0
    for name, cels in clips.items():
        anims[name] = []
        for image, pivot, belt in cels:
            w, h = image.size
            if x + w + GUTTER > atlas.width:
                x, y, row = GUTTER, y + row + GUTTER * 2, 0
            assert y + h + GUTTER <= atlas.height
            atlas.paste(image, (x, y))
            frame = dict(atlas=0, rect=[x, y, w, h], pivot=pivot, belt=belt, back=False)
            # Only the shin has lettering. Exclude the red and gold staff fittings.
            marks = [p for p in find_patches.find(np.asarray(image)) if p[1] > belt[1]
                     and np.hypot(*p[2:4]) < 30 and np.hypot(*p[4:]) < 75]
            if marks:
                frame['patches'] = [[round(float(t + d), 1) for t, d in
                                    zip(p, (x, y, 0, 0, 0, 0))] for p in marks]
            anims[name].append(frame)
            right = max(right, x + w + GUTTER)
            row = max(row, h)
            x += w + 2 * GUTTER
    atlas = atlas.crop((0, 0, right, y + row + GUTTER))
    atlas.save(OUT / 'weapon.webp', lossless=True, exact=True, method=4)
    manifest = dict(schema=1, px_per_unit=PPU, anims=anims)
    (OUT / 'weapon.json').write_text(json.dumps(manifest, separators=(',', ':')) + '\n', encoding='utf8')
    print(atlas.size, {k: len(v) for k, v in anims.items()})


if __name__ == '__main__':
    clips = {}
    for name, poses in CELS.items():
        with Image.open(HERE / f'{name}.png') as source:
            clips[name] = [cel(source, *pose) for pose in poses]
    pack(clips)
