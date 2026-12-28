"""Arena builder: fits painted scenery and terrain into the files an arena needs.

Usage: python Tools/art/build_arenas.py <Arena> [<Arena> ...]     e.g.  build_arenas.py Tide Harbor
Needs: Python 3.10+, pillow, numpy, opencv-python

Input   ArtSource/Arenas/<Set>/<Arena>/{sky,far,mid,near,surfaces}.png   surfaces holds the stage above the platform
        Source/Arenas/<Arena>/arena.json                                layout, used for the thumbnail
Output  Source/Arenas/<Arena>/{sky,far,mid,near,stage,platform,thumbnail}.webp and art.json
Only uniform scaling, cropping and WebP encoding happen here. Nothing is repainted.
"""
import sys, json, glob, os
import numpy as np, cv2
from PIL import Image
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SIZE = (1920, 1080)
PAD = 8


def source(folder, name):
    for p in (f'{folder}/{name}-v2.png', f'{folder}/{name}.png'):
        if os.path.exists(p):
            return Image.open(p)
    return None


def cover(im):
    im = im.convert('RGB')
    s = max(SIZE[0] / im.width, SIZE[1] / im.height)
    im = im.resize((round(im.width * s), round(im.height * s)), Image.LANCZOS)
    x, y = (im.width - SIZE[0]) // 2, (im.height - SIZE[1]) // 2
    return im.crop((x, y, x + SIZE[0], y + SIZE[1]))


def fit_bottom(im):
    im = im.convert('RGBA').convert('RGBa')      # premultiplied, so edges stay clean
    h = round(im.height * SIZE[0] / im.width)
    im = im.resize((SIZE[0], h), Image.LANCZOS).convert('RGBA')
    out = Image.new('RGBA', SIZE)
    out.paste(im, (0, SIZE[1] - h))
    return out


def terrain(atlas):
    """The two largest painted pieces, upper one first, cropped to their straight walking edge."""
    a = np.asarray(atlas.convert('RGBA'))
    n, lab, st, _ = cv2.connectedComponentsWithStats((a[..., 3] > 100).astype(np.uint8), connectivity=8)
    big = sorted(sorted(range(1, n), key=lambda i: -st[i, 4])[:2], key=lambda i: st[i, 1])
    if len(big) != 2:
        raise ValueError('expected a stage and a platform')
    out = []
    for i in big:
        x, y, w, h = st[i, :4]
        mask = lab[y:y + h, x:x + w] == i
        run = mask.sum(1)
        top = int(np.argmax(run >= run[:max(8, h // 3)].max() * .97))
        edge = np.where(mask[min(h - 1, top + 2)])[0]
        near = cv2.dilate(mask.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0
        c = a[y:y + h, x:x + w].copy()
        c[..., 3] = np.where(near, c[..., 3], 0)
        c = c[top:]
        im = Image.new('RGBA', (int(w) + 2 * PAD, c.shape[0] + 2 * PAD))
        im.paste(Image.fromarray(c), (PAD, PAD))
        out.append((im, {'size': list(im.size), 'top_y': PAD, 'left': int(edge[0]) + PAD, 'right': int(edge[-1]) + PAD}))
    return out


def place(canvas, piece, meta, x, y, w, k):
    s = w * k / (meta['right'] + 1 - meta['left'])
    im = piece.convert('RGBa').resize((max(1, round(piece.width * s)), max(1, round(piece.height * s))), Image.LANCZOS).convert('RGBA')
    canvas.alpha_composite(im, (max(0, round(x - meta['left'] * s)), max(0, round(y - meta['top_y'] * s))))


def build(name):
    folder = glob.glob(f'{ROOT}/ArtSource/Arenas/*/{name}')[0]
    dest = f'{ROOT}/Source/Arenas/{name}'
    arena = json.load(open(f'{dest}/arena.json', encoding='utf8'))
    layers = [l['file'] for l in arena['layers'] if 'file' in l]
    done = []
    for f in layers:
        src = source(folder, f[:-5])
        if src is None:
            raise FileNotFoundError(f'{name}: {f[:-5]} has not been painted')
        im = cover(src) if f == 'sky.webp' else fit_bottom(src)
        im.save(f'{dest}/{f}', quality=90, method=6)
        done.append(im.convert('RGBA'))
    (stage, sm), (plat, pm) = terrain(source(folder, 'surfaces'))
    stage.save(f'{dest}/stage.webp', quality=92, method=6)
    plat.save(f'{dest}/platform.webp', quality=92, method=6)
    json.dump({'stage': sm, 'platform': pm, 'layers': layers, 'light': arena.get('light', {}).get('rim', '#ffffff')}, open(f'{dest}/art.json', 'w'), indent=2)
    thumb = done[0]
    for im in done[1:]:
        thumb.alpha_composite(im)
    k, ox, oy = SIZE[0] / 2350.0, SIZE[0] / 2, SIZE[1] * .70
    for x, y, w, _h in arena['solids']:
        place(thumb, stage, sm, ox + x * k, oy + y * k, w, k)
    for x, y, w in arena['platforms']:
        place(thumb, plat, pm, ox + x * k, oy + y * k, w, k)
    thumb.convert('RGB').resize((768, 432), Image.LANCZOS).save(f'{dest}/thumbnail.webp', quality=88, method=6)
    print(name, sm, pm)


if __name__ == '__main__':
    for a in sys.argv[1:]:
        build(a)
