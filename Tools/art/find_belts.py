"""Finds the painted belt knot in every pose, so the swaying belt tails start exactly at the knot.

Usage: python Tools/art/find_belts.py <CharacterFolder>
Needs: art.json "knot": [x, y], the knot in the neutral stance as a share of that figure's width and height
Output ArtSource/Characters/<Name>/overrides_belt.json   read by build_sprites.py; hand-made overrides_*.json that sort later win
       build/art_preview/<Name>/_belts.jpg                every pose with the chosen point, for a look by eye
"fixed" in overrides_belt.json ({"_fixed": {"roll/2": [x, y, degrees]}}) is kept between runs and always wins.
A fourth value of 1 means the knot is out of sight (knees up, back turned), so the tails are drawn behind the body.
"""
import sys, json, glob, os
import numpy as np, cv2
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_sprites as B

H = 400  # every figure is compared at this neutral height


def flat(rgba, q):
    """Local contrast of the cloth, so the match follows seams and not shading."""
    g = cv2.cvtColor(rgba[..., :3], cv2.COLOR_RGB2GRAY).astype(np.float32)
    a = rgba[..., 3].astype(np.float32) / 255
    g = cv2.resize(g * a + 100 * (1 - a), None, fx=q, fy=q, interpolation=cv2.INTER_AREA if q < 1 else cv2.INTER_CUBIC)
    m, s = cv2.GaussianBlur(g, (0, 0), 9), None
    s = np.sqrt(np.maximum(cv2.GaussianBlur((g - m) ** 2, (0, 0), 9), 9))
    return (g - m) / s


def main():
    name = sys.argv[1]; raw = f'{B.ROOT}/ArtSource/Characters/{name}'
    art = json.load(open(raw + '/art.json', encoding='utf8')); kx, ky = art['knot']
    dest = raw + '/overrides_belt.json'
    fixed = json.load(open(dest, encoding='utf8')).get('_fixed', {}) if os.path.exists(dest) else {}
    out, tiles = {}, []
    for js in sorted(glob.glob(raw + '/*.json')):
        d = json.load(open(js, encoding='utf8'))
        if not isinstance(d, dict) or 'cells' not in d or not os.path.exists(js[:-5] + '.png'):
            continue
        cells = B.split(B.keyed((js[:-5] + '.png', 'green')), d['cols'], d['rows'])
        f, b, _, _ = cells[0]; q = H / (b[3] - b[1]); fig = flat(f[b[1]:b[3], b[0]:b[2]], q)
        cx, cy = kx * fig.shape[1], ky * H; r = 34
        big = cv2.copyMakeBorder(fig, 60, 60, 60, 60, cv2.BORDER_CONSTANT, value=0)
        turned = []
        for deg in range(-90, 91, 6):
            M = cv2.getRotationMatrix2D((cx + 60, cy + 60), -deg, 1)
            t = cv2.warpAffine(big, M, big.shape[::-1])
            half = cv2.warpAffine(np.zeros_like(big), M, big.shape[::-1])
            cv2.ellipse(half, ((cx + 60, cy + 60), (2 * r, 24), deg), 1, -1)
            x, y = int(cx + 60 - r), int(cy + 60 - r)
            turned.append((deg, t[y:y + 2 * r, x:x + 2 * r], half[y:y + 2 * r, x:x + 2 * r].astype(np.float32)))
        for k, nm in enumerate(d['cells']):
            f, b, (ox, oy), _ = cells[k]
            if nm in ('', '-') or b is None:
                continue
            g = B.belt_guess(f, b, 'green'); fig = cv2.copyMakeBorder(flat(f[b[1]:b[3], b[0]:b[2]], q), r, r, r, r, cv2.BORDER_CONSTANT, value=0)
            gx, gy = (g[0] - b[0]) * q, (g[1] - b[1]) * q
            best = (-9, 0, 0, 0)
            for deg, t, m in ([] if nm in fixed else turned):  # a fixed point needs no search
                s = cv2.matchTemplate(fig, t, cv2.TM_CCORR_NORMED, mask=m); s = np.nan_to_num(s, nan=0, posinf=0, neginf=0)
                yy, xx = np.mgrid[:s.shape[0], :s.shape[1]]
                s = s - .16 * (np.hypot(xx - gx, yy - gy) / 100) ** 2 - .0016 * abs(deg)
                i = np.unravel_index(s.argmax(), s.shape)
                if s[i] > best[0]: best = (float(s[i]), i[1], i[0], deg)
            px, py, deg = best[1] / q + b[0] - ox, best[2] / q + b[1] - oy, best[3]
            hidden = nm in fixed and len(fixed[nm]) > 3 and bool(fixed[nm][3])
            if nm in fixed: px, py, deg = fixed[nm][:3]
            key = nm if nm != 'calib' else 'calib/0'
            if key == 'calib/0' and key in out: continue
            out[key] = {'belt': [round(px, 1), round(py, 1), deg]}
            if hidden: out[key]['back'] = True
            im = Image.new('RGB', (300, 330), (120, 128, 140)); c = Image.fromarray(np.dstack([np.clip(f[b[1]:b[3], b[0]:b[2], :3].astype(float) * 1.7, 0, 255), f[b[1]:b[3], b[0]:b[2], 3]]).astype(np.uint8))
            z = min(300 / c.width, 312 / c.height); c = c.resize((round(c.width * z), round(c.height * z))); im.paste(c, (0, 16), c)
            dr = ImageDraw.Draw(im); X, Y = (px + ox - b[0]) * z, (py + oy - b[1]) * z + 16; co, si = np.cos(np.deg2rad(deg)) * 26, np.sin(np.deg2rad(deg)) * 26
            dr.line([X - co, Y - si, X + co, Y + si], fill=(0, 255, 255), width=2); dr.ellipse([X - 5, Y - 5, X + 5, Y + 5], outline=(255, 0, 160), width=2)
            dr.text((3, 2), f'{nm}  {best[0]:.2f}{"  fixed" if nm in fixed else ""}', fill=(255, 255, 0)); tiles.append(im)
    json.dump({'_fixed': fixed, **out}, open(dest, 'w', encoding='utf8'), separators=(',', ':'))
    cols = 12; sheet = Image.new('RGB', (cols * 300, -(-len(tiles) // cols) * 330))
    for i, t in enumerate(tiles): sheet.paste(t, (i % cols * 300, i // cols * 330))
    sheet.save(f'{B.ROOT}/build/art_preview/{name}/_belts.jpg', quality=85); print(name, len(out), 'poses', sheet.size)


if __name__ == '__main__': main()
