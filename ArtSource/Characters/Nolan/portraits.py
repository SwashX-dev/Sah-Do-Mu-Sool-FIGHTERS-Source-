"""Portraits of Nolan and Owen from their painted masters (transparent already).

Usage: python ArtSource/Characters/Nolan/portraits.py [Nolan|Owen]     (from the repository folder)
Output Source/Characters/<Name>/portraits/{select,bust,icon}.webp
"""
import os, sys
import cv2, numpy as np
from PIL import Image, ImageDraw

ART = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); ROOT = os.path.dirname(os.path.dirname(ART))
sys.path.insert(0, ROOT + '/Tools/art')
import find_patches

# bust: square in the master. head: outline of the cut-out head; neck: the part of it that cuts through skin
JOBS = {
    'Nolan': dict(src='generated/master-original.png', bust=(212, 0, 812), legs=True,
                  neck=[(434, 300), (440, 309), (458, 320), (490, 327), (522, 321), (546, 309), (562, 305), (574, 292)],
                  head=[(600, 300), (740, 300), (740, 0), (240, 0), (240, 306), (425, 306)]),
    'Owen': dict(src='master.png', bust=(284, 4, 824), legs=False,
                 neck=[(474, 250), (477, 264), (497, 284), (530, 293), (563, 286), (584, 276), (604, 268), (615, 250)],
                 head=[(640, 230), (760, 230), (760, 0), (340, 0), (340, 190), (400, 208), (415, 213), (440, 219), (457, 231), (463, 243)]),
}


def hangul_legs(a):
    """The leg patches of this master carry other characters than the chest patch: the chest patch goes over them."""
    r, g, b = (a[..., i].astype(int) for i in range(3))
    red = ((r > 95) & (r - g > 85) & (r - b > 75) & (g < 70) & (a[..., 3] > 200)).astype(np.uint8)
    n, lab, st, _ = cv2.connectedComponentsWithStats(cv2.morphologyEx(red, cv2.MORPH_CLOSE, np.ones((15, 15), np.uint8)), connectivity=8)
    quads = []
    for i in range(1, n):
        if st[i, 4] < 3000:
            continue
        q, _ = find_patches.corners((lab == i).astype(np.uint8)); q = q[np.argsort(q[:, 1])]
        quads.append(np.float32([*sorted(q[:2].tolist()), *sorted(q[2:].tolist())]))
    quads.sort(key=lambda q: q[:, 1].mean()); print(len(quads), 'patches'); chest, out = quads[0], a.astype(np.float32)
    for q in quads[1:]:
        grow = lambda p: p + (p - p.mean(0)) / np.abs(p - p.mean(0)) * 2.5
        M = cv2.getPerspectiveTransform(grow(chest), grow(q)); new = cv2.warpPerspective(a, M, a.shape[1::-1], flags=cv2.INTER_AREA).astype(np.float32)
        m = np.zeros(a.shape[:2], np.uint8); cv2.fillConvexPoly(m, np.round(grow(q)[[0, 1, 3, 2]]).astype(np.int32), 255); m = (cv2.GaussianBlur(m, (3, 3), 0) / 255.)[..., None]
        out[..., :3] = out[..., :3] * (1 - m) + new[..., :3] * m
    return np.clip(out, 0, 255).astype(np.uint8)


def fit(im, w, h):
    """Resized without a dark or bright rim."""
    q = np.asarray(im).astype(np.float32); al = q[..., 3:] / 255
    f = [Image.fromarray(np.ascontiguousarray(c)).resize((w, h), Image.LANCZOS) for c in np.moveaxis(np.dstack([q[..., :3] * al, al * 255]), -1, 0)]
    q = np.stack([np.asarray(c) for c in f], -1); al = np.clip(q[..., 3:], 0, 255)
    return Image.fromarray(np.dstack([np.clip(np.where(al > 1, q[..., :3] / np.maximum(al / 255, 1e-3), 0), 0, 255), al]).astype(np.uint8))


def save(im, path):
    """Written beside and swapped in: test copies hard-link these files, so they are never changed in place."""
    im.save(path + '.tmp', 'WEBP', quality=93, method=4); os.replace(path + '.tmp', path)


for name, j in JOBS.items():
    if sys.argv[1:] and name not in sys.argv[1:]:
        continue
    a = np.asarray(Image.open(f'{ART}/{name}/{j["src"]}').convert('RGBA')).copy()
    n, lab, st, _ = cv2.connectedComponentsWithStats((a[..., 3] > 40).astype(np.uint8), connectivity=8)
    body = cv2.dilate((lab == 1 + st[1:, 4].argmax()).astype(np.uint8), np.ones((5, 5), np.uint8)); a[..., 3] = np.where(body > 0, np.clip((a[..., 3].astype(int) - 20) * 255 // 235, 0, 255), 0)
    if j['legs']:
        a = hangul_legs(a)
    im = Image.fromarray(a); out = f'{ROOT}/Source/Characters/{name}/portraits'; os.makedirs(out, exist_ok=True)
    f = im.crop(im.getbbox()); z = min(1060 / f.width, 1420 / f.height); f = fit(f, round(f.width * z), round(f.height * z))
    s = Image.new('RGBA', (1086, 1448)); s.paste(f, ((1086 - f.width) // 2, 1436 - f.height)); save(s, out + '/select.webp')
    x0, y0, x1 = j['bust']; save(fit(im.crop((x0, y0, x1, y0 + x1 - x0)), 512, 512), out + '/bust.webp')
    m = Image.new('L', (im.width * 2, im.height * 2)); ImageDraw.Draw(m).polygon([(x * 2, y * 2) for x, y in j['neck'] + j['head']], fill=255); m = np.asarray(m.resize(im.size, Image.LANCZOS))
    h = im.copy(); ImageDraw.Draw(h).line(j['neck'], fill=(16, 10, 9, 255), width=6, joint='curve'); h = np.asarray(h).copy(); h[..., 3] = np.minimum(a[..., 3], m)
    h = Image.fromarray(h); h = h.crop(h.getbbox()); z = min(246 / h.width, 250 / h.height); h = fit(h, round(h.width * z), round(h.height * z))
    s = Image.new('RGBA', (256, 256)); s.paste(h, ((256 - h.width) // 2, max(2, (254 - h.height) // 2))); save(s, out + '/icon.webp'); print(name, 'done')
