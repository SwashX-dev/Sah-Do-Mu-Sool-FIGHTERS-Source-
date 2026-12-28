"""Makes the painted sheets agree with each other: one correct name patch on every sheet and a black belt on all of them.

Usage: python ArtSource/Characters/Nolan/retouch.py [Nolan|Owen] [sheet ...]     (from the repository folder, needs Malgun Gothic Bold)
Input  <Name>/generated/<sheet>-original.png   as painted, never changed
Output <Name>/<sheet>.png                      read by Tools/art/build_sprites.py
"""
import glob, json, os, shutil, sys
from concurrent.futures import ThreadPoolExecutor
import cv2, numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

NAME = sys.argv[1] if len(sys.argv) > 1 else 'Nolan'
HERE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), NAME)
sys.path.insert(0, os.path.join(HERE, '..', '..', '..', 'Tools', 'art'))
import find_patches

TEXT = '사도무술'
BROWN_BELTS = {'sheet_04': 1.52, 'sheet_08': 1.95}  # how much redder than green the belt of that sheet may be, skin is left alone
# Which way the top of the lettering points when the patch lies flat. All others read from the upper end down.
TOP = {'Nolan': {'djump/1': 'left', 'air_n/1': 'left', 'air_f/1': 'left', 'air_b/1': 'right', 'air_b/2': 'right', 'down/0': 'left'},
       'Owen': {'down/0': 'right', 'djump/1': 'right', 'djump/2': 'left', 'roll/2': 'left', 'roll/3': 'left'}}[NAME]
UPSIDE_DOWN = ('djump/2', 'roll/2', 'roll/3') if NAME == 'Owen' else ()


def cloth(red):
    """The patch at 8 times its size, in the red this patch was painted in."""
    w, h, k = 18 * 8, 46 * 8, 8
    im = Image.new('RGB', (w, h), tuple(int(v * .55) for v in red)); d = ImageDraw.Draw(im)
    d.rectangle([k, k, w - k - 1, h - k - 1], fill=tuple(int(v) for v in red))
    font = ImageFont.truetype('malgunbd.ttf', 88)
    for i, c in enumerate(TEXT):
        x0, y0, x1, y1 = d.textbbox((0, 0), c, font=font)
        g = Image.new('L', (x1 - x0 + 4, y1 - y0 + 4)); ImageDraw.Draw(g).text((2 - x0, 2 - y0), c, font=font, fill=255, stroke_width=1)
        g = g.resize((98, 72), Image.LANCZOS)
        im.paste((250, 236, 228), (w // 2 - 49, 22 + i * 83), g)
    return np.asarray(im.filter(ImageFilter.GaussianBlur(1.5))).astype(np.float32)


def patches(a, name):
    out = a.astype(np.float32); r, g, b = (a[..., i].astype(int) for i in range(3))
    red = ((r > 95) & (r - g > 85) & (r - b > 75) & (g < 70)).astype(np.uint8)
    closed = cv2.morphologyEx(red, cv2.MORPH_CLOSE, np.ones((7, 7), np.uint8))
    n, lab, st, _ = cv2.connectedComponentsWithStats(closed, connectivity=8); done = []
    d = json.load(open(f'{HERE}/{name}.json')); cw, ch = a.shape[1] / d['cols'], a.shape[0] / d['rows']
    for i in range(1, n):
        x, y, w, h, area = st[i]
        if area < 260:
            continue
        X, Y = max(0, x + w // 2 - 48), max(0, y + h // 2 - 48); t = np.s_[Y:Y + 96, X:X + 96]; A = a[t]  # all work stays in this window
        m = (lab[t] == i).astype(np.uint8); own = (m > 0) & (red[t] > 0)
        if np.median(r[t][own]) < 140 or np.median(g[t][own]) > 50:
            continue
        cv2.drawContours(m, cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)[0], -1, 1, -1)  # letters leave holes
        q, solid = find_patches.corners(m); e = [(q[1] - q[0] + q[2] - q[3]) / 2, (q[3] - q[0] + q[2] - q[1]) / 2]
        side, down = sorted(e, key=np.linalg.norm); lo, sh = np.linalg.norm(down), np.linalg.norm(side)
        cell = d['cells'][int((x + w / 2) // cw) + int((y + h / 2) // ch) * d['cols']]
        if lo < 28 or not 1.95 < lo / sh < 5 or solid < .84:
            done.append(f'{cell} kept {sh:.0f}x{lo:.0f}'); continue
        flat = cell in TOP and (abs(down[0]) > abs(down[1]) or cell in UPSIDE_DOWN)
        if (flat and (down[0] < 0) != (TOP[cell] == 'right')) or (not flat and down[1] < 0):
            down = -down
        if side[0] * down[1] - side[1] * down[0] < 0:
            side = -side
        k = np.sqrt(cv2.contourArea(cv2.convexHull(np.argwhere(m)[:, ::-1].astype(np.int32))) / max(1, abs(side[0] * down[1] - side[1] * down[0])))
        side, down = side * (max(1, k) + 1.4 / sh), down * (max(1, k) + 1.4 / lo); c = np.array([x - X + (w - 1) / 2, y - Y + (h - 1) / 2])
        # the old patch disappears under the cloth colour, then the new one goes on top
        grown = cv2.dilate(m, np.ones((3, 3), np.uint8)) > 0; ring = (cv2.dilate(m, np.ones((9, 9), np.uint8)) > 0) & ~(cv2.dilate(m, np.ones((5, 5), np.uint8)) > 0) & (A.max(-1) < 90); O = out[t]
        if ring.any():
            O[grown & (((r - g)[t] > 30) | (m > 0))] = np.median(A[ring], 0)
        z = 6; art = cloth(np.median(A[own], 0)); H, W = art.shape[:2]
        M = np.float32([[side[0] / W, down[0] / H, 0], [side[1] / W, down[1] / H, 0]]); S = 96
        M[:, 2] = c - (side + down) / 2 + .5; M = M * z
        big = cv2.warpAffine(art, M, (S * z, S * z), flags=cv2.INTER_AREA); al = cv2.warpAffine(np.ones((H, W), np.float32), M, (S * z, S * z))
        big = cv2.resize(big * al[..., None], (S, S), interpolation=cv2.INTER_AREA); al = cv2.resize(al, (S, S), interpolation=cv2.INTER_AREA)[..., None]
        # stay off anything that crosses the patch: skin, green, the white emblem
        free = ((cv2.dilate(m, np.ones((5, 5), np.uint8)) > 0) & ((m > 0) | (A.max(-1) < 110)))[..., None]
        v, u = O.shape[:2]; out[t] = np.where(free, big[:v, :u] + O * (1 - al[:v, :u]), O); done.append(cell)
    return np.clip(out, 0, 255).astype(np.uint8), done


def belts(a, name):
    """Brown belt to black: only brown pixels in the strip around the painted belt."""
    d = json.load(open(f'{HERE}/{name}.json')); ov = json.load(open(f'{HERE}/overrides_belt.json')); out = a.astype(np.float32)
    cw, ch = a.shape[1] / d['cols'], a.shape[0] / d['rows']
    for k, cell in enumerate(d['cells']):
        if cell == 'calib' or cell not in ov:
            continue
        x, y, deg = ov[cell]['belt']; x += int(k % d['cols'] * cw); y += int(k // d['cols'] * ch); t = np.deg2rad(deg)
        X, Y = max(0, int(x) - 80), max(0, int(y) - 80); O = out[Y:Y + 160, X:X + 160]; r, g, b = (O[..., i] for i in range(3)); yy, xx = np.mgrid[Y:Y + O.shape[0], X:X + O.shape[1]]
        brown = (r - b > 8) & (r > g) & (g >= b) & (r < g * BROWN_BELTS[name] + 4) & (r < (185 if name == 'sheet_04' else 160))
        u, v = (xx - x) * np.cos(t) + (yy - y) * np.sin(t), -(xx - x) * np.sin(t) + (yy - y) * np.cos(t)
        m = brown & (abs(u) < 72) & (abs(v) < 11 + abs(u) * (.22 if name == 'sheet_04' else .1)); grey = (r * .3 + g * .59 + b * .11) * .72
        O[m] = np.stack([grey * 1.02, grey, grey * .99], -1)[m]
    return np.clip(out, 0, 255).astype(np.uint8)


def spill(a):
    """Dark green left between fingers and under sleeves, away from the open background, where the key cannot see it."""
    q = a.astype(int); n, lab, st, _ = cv2.connectedComponentsWithStats((q[..., 1] - np.maximum(q[..., 0], q[..., 2]) > 14).astype(np.uint8), connectivity=8)
    small = np.isin(lab, [i for i in range(1, n) if 3 < st[i, 4] < 130])  # closed specks, the background itself is one big piece
    a = cv2.inpaint(a, cv2.dilate(small.astype(np.uint8), np.ones((3, 3), np.uint8)), 3, cv2.INPAINT_TELEA)
    q = a.astype(int); most = np.maximum(q[..., 0], q[..., 2]); open_ = (q[..., 1] > 190) & (most < 110)
    away = cv2.distanceTransform((~open_).astype(np.uint8), cv2.DIST_L2, 3) > 3
    m = away & (q[..., 1] - most > 6); a = a.copy(); a[..., 1][m] = most[m]; return a


def sheet(p):
    name = os.path.basename(p)[:-4]; orig = f'{HERE}/generated/{name}-original.png'
    if not os.path.exists(orig):
        os.makedirs(os.path.dirname(orig), exist_ok=True)
        shutil.copyfile(p, orig)
    a = np.asarray(Image.open(orig).convert('RGB')); a, done = patches(a, name)
    if NAME == 'Nolan' and name in BROWN_BELTS:
        a = belts(a, name)
    Image.fromarray(spill(a)).save(p); return name, done


if __name__ == '__main__':
    with ThreadPoolExecutor(4) as ex:
        todo = [p[:-5] + '.png' for p in sorted(glob.glob(HERE + '/*.json')) if os.path.exists(p[:-5] + '.png')]
        for name, done in ex.map(sheet, [p for p in todo if not sys.argv[2:] or os.path.basename(p)[:-4] in sys.argv[2:]]):
            print(name, len(done), '; '.join(x for x in done if 'kept' in x))
