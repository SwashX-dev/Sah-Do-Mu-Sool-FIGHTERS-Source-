"""Build Young George from original paintings. See README.md for the anchor format."""
from __future__ import annotations

import argparse
from collections import Counter
import json
from pathlib import Path
import shutil
import sys
import tempfile

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
NAME = HERE.name
ROOT = HERE.parents[2]
DEST = ROOT / 'Source' / 'Characters' / NAME
SPRITES = DEST / 'sprites'
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'Tools/art'))
import build_sprites as builder
import find_patches

PPU = builder.PPU


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def write(path, data):
    path.write_text(json.dumps(data, separators=(',', ':')) + '\n', encoding='utf-8', newline='\n')


def portraits():
    target = DEST / 'portraits'
    target.mkdir(exist_ok=True, parents=True)
    for name, size in [('bust', (512, 512)), ('icon', (256, 256)), ('select', (1086, 1448))]:
        art = Image.open(HERE / 'portraits' / (name + '.png')).convert('RGBA')
        assert art.getextrema()[3] == (0, 255) and art.width * size[1] == art.height * size[0]
        art = art.resize(size, Image.Resampling.LANCZOS)
        art.save(target / (name + '.webp'), lossless=True, method=4)
        print(name, art.size, art.getbbox())


def figures(path, cols, rows):
    art = Image.open(path)
    rgba = builder.key(art, 'green')
    cells = builder.split(rgba, cols, rows)
    for i, (_, box, _, _) in enumerate(cells):
        if box is not None and min(box[0], box[1], art.width-box[2], art.height-box[3]) < 1:
            raise ValueError(f'{path.name} cell {i} touches a sheet boundary')
    return cells


def anchors(cm):
    """Register contact points in source space, including feet above a virtual floor."""
    overrides, sockets = {}, {}
    for file in sorted(HERE.glob('*.png')):
        spec = read(file.with_suffix('.json'))
        cells = figures(file, spec['cols'], spec['rows'])
        ref = cells[0][1]
        base = cm * builder.STANCE * PPU * spec.get('scale', 1) / (ref[3] - ref[1])
        for key, row, (pixels, box, (ox, oy), _) in zip(spec['cells'], spec['anchors'], cells, strict=True):
            if key in ('calib', '-'):
                continue
            if box is None or key in overrides:
                raise ValueError(f'Missing or duplicate pose {key} on {file.name}')
            bx, by, rotation, hx, hy, rx, ry, px = row[:8]
            py, scale, behind = (row[8:] + [None, None, None])[:3]
            scale = scale or 1
            ratio = float(base * scale)
            if py is None:
                py = max(box[3], by + cm * .47 * PPU / ratio) if builder.is_air(key) else box[3] - 2
            overrides[key] = dict(belt=[bx-ox, by-oy, rotation], pivot=[px-ox, round(float(py-oy), 2)],
                                  back=bool(behind), scale=scale)
            # Use exactly the crop and uniform sampling scale of build_sprites.
            x, y = max(0, int(box[0])-2), max(0, int(box[1])-2)
            sockets[key] = [[round((u-x)*ratio, 1), round((v-y)*ratio, 1)] for u, v in [(hx,hy), (rx,ry)]]
            for u,v in [(bx,by), (hx,hy), (rx,ry)]:
                if pixels[v,u,3] < 100:
                    raise ValueError(f'{file.stem} / {key} has an anchor outside the figure at {(u,v)}')
        del cells
    write(HERE / 'overrides_anchors.json', overrides)
    return sockets


def body(cm):
    # Give the shared builder its usual directory layout in a disposable local
    # staging area. Only publish a fully validated bank. Its cache and grid
    # previews stay out of the game, and no other fighter is touched.
    sockets = anchors(cm)
    catalog = ROOT / 'Source/Animations/catalog.json'
    expected = {k: v['frames'] for k,v in read(catalog).items() if k != '_doc'}
    poses = {f'{k}/{n}' for k,count in expected.items() for n in range(count)}
    if set(sockets) != poses:
        raise ValueError(f'Check missing or extra poses: {sorted(poses ^ set(sockets))}')
    with tempfile.TemporaryDirectory(dir=HERE, prefix='.packing-') as tmp:
        tmp = Path(tmp)
        raw = tmp / 'ArtSource/Characters' / NAME
        out = tmp / 'Source/Characters' / NAME
        for folder in [raw, out, tmp / 'Source/Animations']:
            folder.mkdir(parents=True)
        shutil.copyfile(catalog, tmp / 'Source/Animations/catalog.json')
        shutil.copyfile(DEST / 'character.json', out / 'character.json')
        for src in HERE.iterdir():
            if src.suffix in ('.json', '.png'):
                shutil.copyfile(src, raw / src.name)
        saved = builder.ROOT, find_patches.ROOT, sys.argv
        try:
            builder.ROOT = find_patches.ROOT = str(tmp)
            sys.argv = ['build_sprites.py', NAME]
            builder.main()
        finally:
            builder.ROOT, find_patches.ROOT, sys.argv = saved
        out = out / 'sprites'
        data = read(out / 'sprites.json')
        assert {k: len(v) for k,v in data['anims'].items()} == expected
        for key, frames in data['anims'].items():
            for i, frame in enumerate(frames):
                frame['weapon_grips'] = sockets[f'{key}/{i}']
        data['authored_cm'] = cm
        verify(out, data)
        for atlas in out.glob('atlas_*.webp'):
            shutil.copyfile(atlas, SPRITES / atlas.name)
        write(SPRITES / 'sprites.json', data)
        for old in SPRITES.glob('atlas_*.webp'):
            if not (out / old.name).exists():
                old.unlink()


def cane_pose(pixels, box, marks, ratio, width):
    """Pack the entire painting, leaving the fingers over the original oak shaft."""
    pivot, belt, lead, rear, cane = marks
    x0,y0,x1,y1 = (int(v)+d for v,d in zip(box, (-3,-3,3,3)))
    assert x0 >= 0 and y0 >= 0 and x1 <= pixels.shape[1] and y1 <= pixels.shape[0]
    picture = Image.fromarray(pixels[y0:y1,x0:x1])
    picture = picture.resize((round(picture.width*ratio), round(picture.height*ratio)), Image.Resampling.LANCZOS)

    def local(p):
        return [round((p[0]-x0)*picture.width/(x1-x0),1), round((p[1]-y0)*picture.height/(y1-y0),1)]

    points = np.array([local(p) for p in cane])
    regions = []
    # The centreline follows the hook as well as the shaft. Each segment's
    # corridor is short enough to preserve the negative space inside the crook.
    for a,b in zip(points,points[1:]):
        along = (b-a) / np.linalg.norm(b-a)
        across = along[::-1] * [-1,1] * width
        start, end = a-along*2, b+along*2
        regions.append(np.round([start-across, end-across, end+across, start+across], 1).tolist())
    lettering = np.array(picture)
    material = np.zeros(lettering.shape[:2], np.uint8)
    for poly in regions:
        cv2.fillPoly(material,[np.round(poly).astype(np.int32)],1)
    lettering[material>0,3] = 0
    meta = dict(atlas=0, pivot=local(pivot), belt=local(belt)+[belt[2]], back=False,
                baked_weapon=True, weapon_style='cane', weapon_grips=[local(lead),local(rear)],
                weapon_lines=[[a.tolist(),b.tolist()] for a,b in zip(points,points[1:])],
                weapon_regions=regions, patches=find_patches.find(lettering))
    return picture, meta


def weapon(cm):
    marks = read(HERE / 'weapon/anchors.json')
    out = {'draw': [], 'armed': [], 'armed_run': []}
    atlas = Image.new('RGBA',(2048,2048))
    x = y = 4
    tallest = 0
    for name, cols, ref, width in [('draw_guard',2,587,7.5), ('armed_run',3,465,7)]:
        cells = figures(HERE / 'weapon' / (name+'.png'), cols, 2)
        ratio = cm * builder.STANCE * PPU / ref
        for i, ((pixels,box,_,_), row) in enumerate(zip(cells, marks[name], strict=True)):
            sprite, f = cane_pose(pixels, box, row, ratio, width)
            anim = ('draw' if i < 2 else 'armed') if cols == 2 else 'armed_run'
            f['source_pose'] = f'{anim}/{len(out[anim])}'
            if x + sprite.width + 4 > atlas.width:
                x,y,tallest = 4, y+tallest+8, 0
            assert y + sprite.height + 4 < atlas.height
            atlas.paste(sprite, (x,y))
            f['rect'] = [x,y,*sprite.size]
            f['patches'] = [[round(float(v)+o,1) for v,o in zip(p,(x,y,0,0,0,0))] for p in f['patches']]
            out[anim].append(f)
            tallest = max(tallest, sprite.height)
            x += sprite.width + 8
        del cells
    atlas = atlas.crop((0,0,atlas.width,y+tallest+4))
    atlas.save(SPRITES/'weapon.webp', lossless=True, method=4)
    data = dict(schema=1, px_per_unit=PPU, authored_cm=cm, unique_frames=10, anims=out)
    verify(SPRITES, data, armed=True)
    write(SPRITES / 'weapon.json', data)


def verify(folder, data, armed=False):
    assert data['px_per_unit'] == 2.2 and data['schema'] == 1
    pages, rects = {}, set()
    count = Counter()
    for clip, frames in data['anims'].items():
        for i,f in enumerate(frames):
            idx = f['atlas']
            if idx not in pages:
                path = folder / ('weapon.webp' if armed else f'atlas_{idx}.webp')
                pages[idx] = np.asarray(Image.open(path).convert('RGBA'))
            page = pages[idx]
            x,y,w,h = f['rect']
            assert 0 <= x < x+w <= page.shape[1] and 0 <= y < y+h <= page.shape[0]
            rects.add((idx,x,y,w,h))
            patch = page[y:y+h,x:x+w]
            alpha = patch[:,:,3]
            assert np.count_nonzero(alpha>128) > 5000
            for u,v in [f['belt'][:2], *f['weapon_grips']]:
                assert 0<=u<w and 0<=v<h and alpha[round(v),round(u)]>100, (clip,i,u,v)
            assert len(f['weapon_grips']) == 2
            if armed:
                assert f['baked_weapon'] and f['weapon_regions'] and f['weapon_lines']
            count[clip] += 1
    print('weapon' if armed else 'body', len(count), 'clips,', sum(count.values()), 'frames,', len(rects), 'distinct atlas rectangles')
    assert len(rects) == sum(count.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--only', choices=['body','weapon','portraits','verify'])
    item = parser.parse_args().only
    cv2.setNumThreads(1)
    SPRITES.mkdir(parents=True,exist_ok=True)
    cm = read(DEST / 'character.json')['height_cm']
    if item in (None,'portraits'):
        portraits()
    if item in (None,'weapon'):
        weapon(cm)
    if item in (None,'body'):
        body(cm)
    if item == 'verify':
        verify(SPRITES,read(SPRITES/'sprites.json'))
        verify(SPRITES,read(SPRITES/'weapon.json'),armed=True)


if __name__ == '__main__':
    main()
