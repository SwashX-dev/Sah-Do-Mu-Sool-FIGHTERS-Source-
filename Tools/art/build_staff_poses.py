"""Staff clips (pick up, guard, run) for fighters whose own staff sheets are not painted yet.

Usage: python Tools/art/build_staff_poses.py <CharacterFolder> [...]     run after build_sprites.py, before bake_outfits.py
Needs: ArtSource/Characters/<Name>/staff.json   where the fists are, in pixels of the packed frame
         {"run": [[[rear x,y],[lead x,y]], ... six frames],         the staff goes through both fists
          "guard": {"top": "run/1", "legs": ["idle/0", ...]},        the running arms, set upright on the standing legs;
                                                                     "slope": true trims a jacket that flares out behind the belt
          "lift": {"top": "run/1", "legs": "land/0"},
          "pick": {"pose": "roll/0", "hands": [[x,y], ...]}}         staff lying on the ground under the hand
Output Source/Characters/<Name>/sprites/{weapon.webp,weapon.json}, the same three clips a painted weapon sheet gives.
A fighter with ArtSource/Characters/<Name>/weapon/pack.py has painted clips and is refused.
The staff itself is cut from Isaiah's painted pick-up frame.
"""
import json, os, sys
import numpy as np, cv2
from PIL import Image
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_sprites import ROOT, PPU, turned
from find_patches import find


def load(name, sheet='sprites'):
    folder = f'{ROOT}/Source/Characters/{name}/sprites'
    data = json.load(open(f'{folder}/{sheet}.json', encoding='utf8')); pages = {}
    def get(key):
        a, i = key.split('/'); f = data['anims'][a][int(i)]; p = f.get('atlas', 0)
        if p not in pages: pages[p] = np.array(Image.open(f'{folder}/' + ('weapon.webp' if sheet == 'weapon' else f'atlas_{p}.webp')).convert('RGBA'))
        x, y, w, h = f['rect']
        return dict(img=pages[p][y:y + h, x:x + w].copy(), pivot=list(f['pivot']), belt=list(f['belt']), back=f.get('back', False))
    return get


def staff_art():
    """The painted bamboo staff, lying flat, with the two hands painted out by neighbouring bamboo."""
    f = load('Isaiah', 'weapon')('draw/0'); h = f['img'].shape[0]
    s = f['img'][h - 43:h - 26, 1:412].copy()
    for a, b, src in ((149, 188, 266), (226, 265, 309)):   # hand from, to, clean bamboo from
        s[:, a:b] = s[:, src:src + b - a]
    edge = s[..., 3].copy(); body = np.zeros_like(edge); body[2:15] = edge[2:15]; s[..., 3] = body
    keep = f['img'][h - 43:h - 26, 1:412, 3]
    feet = (s[:2, :, 3] > 0)
    s[:2][feet] = 0
    # Above and below the bamboo only its own outline may remain, not the feet behind it.
    rows = s[:, 40:60].mean(1)
    for x in range(12, s.shape[1] - 12):
        for y in (0, 1, 2, 13, 14, 15, 16): s[y, x] = rows[y]
    return s


def skin(img):
    r, g, b, a = [img[..., k].astype(int) for k in range(4)]
    return (a > 100) & (r > 95) & (r > g * 1.12) & (g > b * 1.04) & (r - b > 30) & ~((r - g > 90) & (g < 80))


def fist(img, at, radius):
    """The painted hand around a grip point, with its ink outline."""
    yy, xx = np.mgrid[:img.shape[0], :img.shape[1]]; near = np.hypot(xx - at[0], yy - at[1]) < radius
    m = (skin(img) & near).astype(np.uint8); n, lab, st, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    if n < 2: return np.zeros(img.shape[:2], np.float32)
    keep = np.isin(lab, [i for i in range(1, n) if st[i, 4] > 30])
    m = cv2.morphologyEx(keep.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((5, 5), np.uint8))
    return cv2.GaussianBlur(cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))).astype(np.float32), (0, 0), .6)


def over(low, high, amount=None):
    a = high[..., 3:].astype(np.float32) / 255 * (1 if amount is None else amount[..., None]); b = low[..., 3:].astype(np.float32) / 255
    o = a + b * (1 - a); rgb = (high[..., :3] * a + low[..., :3] * b * (1 - a)) / np.maximum(o, 1e-4)
    return np.dstack([rgb, o * 255]).clip(0, 255).astype(np.uint8)


def hold(f, grips, staff, radius, centre=None, tilt=None):
    """Lays the staff over the figure through the grips and puts the hands back on top."""
    P = 240; img = np.pad(f['img'], ((P, P), (P, P), (0, 0))); g = [(x + P, y + P) for x, y in grips]
    a, b = g[0], g[-1]; ang = np.degrees(np.arctan2(b[1] - a[1], b[0] - a[0])) if tilt is None else tilt
    c = np.mean(g, 0) if centre is None else np.array(centre) + P
    M = cv2.getRotationMatrix2D((staff.shape[1] / 2, staff.shape[0] / 2), -ang, 1); M[0, 2] += c[0] - staff.shape[1] / 2; M[1, 2] += c[1] - staff.shape[0] / 2
    q = staff.astype(np.float32); q[..., :3] *= q[..., 3:] / 255
    q = cv2.warpAffine(q, M, img.shape[1::-1], flags=cv2.INTER_LINEAR); al = np.maximum(q[..., 3:] / 255, 1e-3); q = np.dstack([q[..., :3] / al, q[..., 3]]).clip(0, 255).astype(np.uint8)
    out = over(img, q)
    for at in g: out = over(out, img, fist(img, at, radius))
    ys, xs = np.where(out[..., 3] > 8); x0, y0, x1, y1 = xs.min() - 2, ys.min() - 2, xs.max() + 3, ys.max() + 3
    r = np.deg2rad(ang); half = staff.shape[1] / 2 - 2; ends = [[c[0] - np.cos(r) * half, c[1] - np.sin(r) * half], [c[0] + np.cos(r) * half, c[1] + np.sin(r) * half]]
    n = np.array([-np.sin(r), np.cos(r)]) * 8; e = [np.array(p) for p in ends]
    mv = lambda p: [round(float(p[0] - x0), 1), round(float(p[1] - y0), 1)]
    return dict(img=out[y0:y1, x0:x1], pivot=mv([f['pivot'][0] + P, f['pivot'][1] + P]), belt=mv([f['belt'][0] + P, f['belt'][1] + P]) + [f['belt'][2]], back=False,
                weapon_grips=[mv(p) for p in reversed(g)], weapon_lines=[[mv(p) for p in ends]], weapon_regions=[[mv(e[0] - n), mv(e[1] - n), mv(e[1] + n), mv(e[0] + n)]], weapon_style='staff')


def biggest(img):
    """The largest connected piece, everything loose removed."""
    n, lab, st, _ = cv2.connectedComponentsWithStats((img[..., 3] > 90).astype(np.uint8), connectivity=4)
    img[cv2.dilate((lab == 1 + st[1:, 4].argmax()).astype(np.uint8), np.ones((3, 3), np.uint8)) == 0] = 0
    return img


def upright(top, grips, legs, radius, lean, edge=-8, at=(0, 0), slope=False):
    """The arms and body of a run behind the belt, jacket skirt and legs of a standing pose. Returns the figure and where its grips went."""
    deg = legs['belt'][2] - top['belt'][2] + lean; probe = [turned(dict(top, pivot=list(p)), deg)['pivot'] for p in grips]; t = turned(top, deg)
    ox, oy = (round(legs['belt'][k] + at[k] - t['belt'][k]) for k in (0, 1)); x0, y0 = min(0, ox), min(0, oy)
    (h, w), (H, W) = t['img'].shape[:2], legs['img'].shape[:2]; X, Y = max(W, ox + w) - x0, max(H, oy + h) - y0
    a = np.zeros((Y, X, 4), np.uint8); c = a.copy(); a[oy - y0:oy - y0 + h, ox - x0:ox - x0 + w] = t['img']; c[-y0:H - y0, -x0:W - x0] = legs['img']
    g = [(p[0] + ox - x0, p[1] + oy - y0) for p in probe]; belt = [legs['belt'][0] - x0, legs['belt'][1] - y0, legs['belt'][2]]
    s = np.deg2rad(belt[2]); yy, xx = np.mgrid[:Y, :X]; d = -(xx - belt[0]) * np.sin(s) + (yy - belt[1]) * np.cos(s)
    side = (xx - belt[0]) * np.cos(s) + (yy - belt[1]) * np.sin(s) > 46      # in front of the waist: the lead elbow, not jacket
    rear = (xx - belt[0]) * np.cos(s) + (yy - belt[1]) * np.sin(s) < -30      # the flared jacket of the run ends in a slope behind the belt
    body = a.copy(); body[(slope & rear & (d > -26 + ((xx - belt[0]) + 58).clip(0, 60)))] = 0; body[(d > 4) & ~(side & (d < 24))] = 0; body = biggest(body)
    low = c.copy(); low[d < edge] = 0; low[(d < 9) & skin(c)] = 0
    low = biggest(low)      # without the sleeves of the standing pose
    out = over(body, low); arm = fist(a, g[0], radius * 2.6)
    return dict(img=over(out, a, arm), pivot=[legs['pivot'][0] - x0, legs['pivot'][1] - y0], belt=belt, back=False), g


def build(name):
    art = f'{ROOT}/ArtSource/Characters/{name}'
    if os.path.exists(art + '/weapon/pack.py'): raise SystemExit(f'{name} has painted staff clips')
    d = json.load(open(art + '/staff.json', encoding='utf8')); get = load(name); staff = staff_art(); R = d.get('fist', 20); lean = d.get('lean', 6)
    clips = {'draw': [], 'armed': [], 'armed_run': []}
    f = get(d['pick']['pose']); hands = d['pick']['hands']; mid = np.mean(hands, 0)
    clips['draw'].append(hold(f, hands, staff, R, centre=(mid[0] + d['pick'].get('slide', 0), mid[1]), tilt=0))
    def made(spec, legs): k, i = spec['top'].split('/'); return upright(get(spec['top']), d['run'][int(i)], get(legs), R, spec.get('lean', lean), spec.get('edge', -8), spec.get('at', (0, 0)), spec.get('slope', False))
    clips['draw'].append(hold(*made(d['lift'], d['lift']['legs']), staff, R))
    clips['armed'] = [hold(*made(d['guard'], legs), staff, R) for legs in d['guard']['legs']]
    clips['armed_run'] = [hold(get(f'run/{i}'), d['run'][i], staff, R) for i in range(6)]
    S = 2048; page = Image.new('RGBA', (S, S)); x = y = 2; row = 0; out = {k: [] for k in clips}
    for h, k, i in sorted(((f['img'].shape[0], k, i) for k, fs in clips.items() for i, f in enumerate(fs)), reverse=True):
        f = clips[k][i]; w = f['img'].shape[1]
        if x + w + 2 > S: x = 2; y += row + 4; row = 0
        page.paste(Image.fromarray(f['img']), (x, y)); f['at'] = [x, y, w, h]; x += w + 4; row = max(row, h)
    page = page.crop((0, 0, S, y + row + 2)); A = np.array(page)
    for k, fs in clips.items():
        for f in fs:
            X, Y, w, h = f['at']; e = {key: v for key, v in f.items() if key not in ('img', 'at')}; e['pivot'] = [round(v, 1) for v in f['pivot']]
            e = dict(atlas=0, rect=f['at'], baked_weapon=True, **e)
            # The bamboo crosses some patches; lettering behind it is left alone, or the staff would be mirrored with it.
            a, b = (np.array(p) for p in f['weapon_lines'][0]); n = (b - a)[::-1] * [-1, 1] / np.linalg.norm(b - a); got = []
            for p in find(A[Y:Y + h, X:X + w]):
                corner = [(np.array(p[:2]) + sx * np.array(p[2:4]) / 2 + sy * np.array(p[4:6]) / 2 - a) @ n for sx in (-1, 1) for sy in (-1, 1)]
                if min(corner) > 7 or max(corner) < -7: got.append([round(v + o, 1) for v, o in zip(p, (X, Y, 0, 0, 0, 0))])
            if got: e['patches'] = got
            out[k].append(e)
    folder = f'{ROOT}/Source/Characters/{name}/sprites'; page.save(folder + '/weapon.webp', quality=94, method=4, exact=False)
    json.dump({'schema': 1, 'px_per_unit': PPU, 'anims': out}, open(folder + '/weapon.json', 'w', encoding='utf8', newline='\n'), separators=(',', ':'))
    pv = f'{ROOT}/build/art_preview/{name}'; os.makedirs(pv, exist_ok=True)
    sheet = Image.new('RGB', (2520, 940), (110, 122, 135))
    for n, (k, i) in enumerate([(k, i) for k in clips for i in range(len(clips[k]))]):
        f = clips[k][i]; im = Image.fromarray(f['img']); sheet.paste(im, (int(210 + n % 6 * 420 - f['pivot'][0]), int(450 + n // 6 * 470 - f['pivot'][1])), im)
    sheet.save(pv + '/_staff.png'); print(name, {k: len(v) for k, v in out.items()}, page.size)


if __name__ == '__main__':
    if len(sys.argv) < 2: raise SystemExit(__doc__)
    for n in sys.argv[1:]: build(n)
