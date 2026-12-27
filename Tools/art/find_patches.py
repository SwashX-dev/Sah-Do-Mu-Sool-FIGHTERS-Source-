"""Finds the lettering on a fighter's clothes in the packed frames, red name patches (vertical Hangul on red cloth) and the
back print (white letters around a gold crown), and writes the corners to sprites.json. When a fighter faces left the whole picture is mirrored, so the game mirrors the inside of these patches
back and the lettering stays readable.

Usage: python Tools/art/find_patches.py <CharacterFolder> [--preview]     build_sprites.py runs it when art.json has "lettering": true
Adds   "patches": [[cx, cy, ax, ay, bx, by], ...] to a frame, in atlas pixels: centre, reading width, reading height
"""
import sys, json, os
import numpy as np, cv2
from PIL import Image
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
LIMIT = 3  # per frame, the size of the array in fighter.gdshader


def corners(mask):
    """Four corners of the patch: the outline simplified to a quad, or the tightest rectangle when that fails."""
    pts = max(cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)[0], key=cv2.contourArea)
    hull = cv2.convexHull(pts)
    area, length = cv2.contourArea(hull), cv2.arcLength(hull, True)
    for k in np.linspace(.02, .14, 13):
        q = cv2.approxPolyDP(hull, k * length, True)
        if len(q) == 4 and cv2.contourArea(q) > area * .86:
            return q[:, 0].astype(float), cv2.contourArea(pts) / max(area, 1)
        if len(q) < 4:
            break
    return cv2.boxPoints(cv2.minAreaRect(hull)).astype(float), cv2.contourArea(pts) / max(area, 1)


def find(rgba):
    a = rgba.astype(int); r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    red = ((r > 95) & (r - g > 62) & (r - b > 52) & (g < 95) & (al > 200)).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(cv2.morphologyEx(red, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8)), connectivity=8)
    out = []
    for i in range(1, n):
        if st[i, 4] < 260:
            continue
        m = (lab == i).astype(np.uint8)
        inside = m > 0
        light = (np.minimum(np.minimum(r, g), b) > 135) & inside
        if light.sum() < st[i, 4] * .05 or red[inside].mean() < .4:
            continue  # red without lettering
        q, solid = corners(m)
        e = [(q[1] - q[0] + q[2] - q[3]) / 2, (q[3] - q[0] + q[2] - q[1]) / 2]
        short, long_ = sorted(e, key=np.linalg.norm)
        if np.linalg.norm(long_) < np.linalg.norm(short) * 1.35 or solid < .72:
            continue
        out.append((st[i, 4], [*q.mean(0), *short, *long_]))
    back = back_print(r, g, b, al)
    if back:
        out.append((1 << 20, back))
    return [p for _, p in sorted(out, key=lambda t: -t[0])[:LIMIT]]


def back_print(r, g, b, al):
    """The box around the gold crown and the white letters near it. None when the back is not visible."""
    gold = ((r > 175) & (g > 130) & (b < 80) & (al > 200)).astype(np.uint8)
    n, _, st, cen = cv2.connectedComponentsWithStats(cv2.dilate(gold, np.ones((5, 5), np.uint8)), connectivity=8)
    if n < 2:
        return None
    i = 1 + int(st[1:, 4].argmax()); x, y, w, h, area = st[i]
    if area < 420:
        return None  # a small chest emblem
    yy, xx = np.mgrid[:r.shape[0], :r.shape[1]]
    near = np.hypot((xx - cen[i][0]) / max(w, h), (yy - cen[i][1]) / max(w, h)) < 1.7
    white = (np.minimum(np.minimum(r, g), b) > 150) & (al > 200) & near
    if white.sum() < 120:
        return None
    ys, xs = np.where(white | ((gold > 0) & near))
    c, (w, h), angle = cv2.minAreaRect(np.stack([xs, ys], 1).astype(np.float32))
    while angle > 45:
        angle -= 90; w, h = h, w
    while angle < -45:
        angle += 90; w, h = h, w
    k = np.deg2rad(angle); w += 5; h += 5
    return [c[0], c[1], np.cos(k) * w, np.sin(k) * w, -np.sin(k) * h, np.cos(k) * h]


def run(name, preview=False):
    folder = f'{ROOT}/Source/Characters/{name}/sprites'
    data = json.load(open(folder + '/sprites.json'))
    atlas = []
    while os.path.exists(f'{folder}/atlas_{len(atlas)}.webp'):
        atlas.append(np.asarray(Image.open(f'{folder}/atlas_{len(atlas)}.webp').convert('RGBA')))
    show = [Image.fromarray(x) for x in atlas] if preview else []
    count = frames = 0
    for anim in data['anims'].values():
        for f in anim:
            x, y, w, h = f['rect']; frames += 1
            f.pop('patches', None)
            got = find(atlas[f['atlas']][y:y + h, x:x + w])
            if got:
                f['patches'] = [[round(v + o, 1) for v, o in zip(p, (x, y, 0, 0, 0, 0))] for p in got]; count += len(got)
    json.dump(data, open(folder + '/sprites.json', 'w'), separators=(',', ':'))
    print(f'{name}: {count} patches in {frames} frames')
    if preview:  # every frame mirrored: left as drawn before, right with the patches turned back
        cells = []
        for a, anim in data['anims'].items():
            for i, f in enumerate(anim):
                x, y, w, h = f['rect']; src = atlas[f['atlas']]; fixed = src[y:y + h, x:x + w].copy()
                yy, xx = np.mgrid[y:y + h, x:x + w].astype(np.float32) + .5
                for cx, cy, ax, ay, bx, by in f.get('patches', []):
                    det = ax * by - ay * bx; dx, dy = xx - cx, yy - cy
                    s, t = (dx * by - dy * bx) / det, (ax * dy - ay * dx) / det
                    m = (abs(s) < .5) & (abs(t) < .5)
                    warped = cv2.remap(src, (xx - 2 * s * ax - .5).astype(np.float32), (yy - 2 * s * ay - .5).astype(np.float32), cv2.INTER_LINEAR)
                    fixed[m] = warped[m]
                pair = Image.new('RGBA', (w * 2 + 6, h), (120, 130, 140, 255))
                for k, im in enumerate((src[y:y + h, x:x + w], fixed)):
                    im = Image.fromarray(im[:, ::-1]); pair.alpha_composite(im, (k * (w + 6), 0))
                cells.append(pair)
        out = f'{ROOT}/build/art_preview/{name}'; os.makedirs(out, exist_ok=True)
        W = 3000; x = y = row = 0; sheet = Image.new('RGBA', (W, 24000), (90, 100, 110, 255))
        for c in cells:
            if x + c.width > W: x = 0; y += row + 8; row = 0
            sheet.alpha_composite(c, (x, y)); x += c.width + 14; row = max(row, c.height)
        sheet.crop((0, 0, W, y + row)).convert('RGB').save(out + '/_patches.png'); print(out + '/_patches.png')


if __name__ == '__main__':
    if len(sys.argv) < 2: sys.exit(__doc__)
    run(sys.argv[1], '--preview' in sys.argv)
