"""Pose-tailored costumes. Offline only; never starts Godot or accesses player data.

python Tools/art/bake_outfits.py --characters Kyle Isaiah --model PATH/pose_landmarker_full.task
python Tools/art/bake_outfits.py --all                 # reproduce from committed fitted landmarks
python Tools/art/bake_outfits.py --all --check         # completeness / source freshness

The original atlas is immutable. Anatomical landmarks and optional artist polygons
are saved in ArtSource/Outfits/rigs. Each output has the exact original atlas layout,
so belt anchors, hand sockets, text rectangles and weapon occlusion remain valid.
No runtime pose model, Python dependency, generated geometry or per-pixel work.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
import os
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import sys
import numpy as np
import cv2
from PIL import Image, ImageDraw
import bare_arms

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / 'ArtSource/Outfits'
OUT = ROOT / 'Source/Assets/Outfits'
VERSION = 8
SINGLE_PAINT = {'jovanni', 'natalie', 'annemarie', 'younggeorge', 'mastergeorge'}
STAFF = {'kyle', 'logan', 'isaiah', 'gavin', 'mason', 'owen', 'nolan', 'noel'}
OUTFITS = ('classic', 'tank', 'hoodie', 'sleeveless', 'white', 'red', 'midnight', 'dragon', 'tee', 'elite')
PREVIEW = ('idle', 'run', 'light1', 'air_u', 'heavy_down', 'armed', 'victory')
HEIGHTS = {'kyle': 170, 'kaden': 186, 'gavin': 175, 'isaiah': 165, 'logan': 168, 'noel': 170,
           'nolan': 152, 'mason': 150, 'owen': 175, 'jonathan': 195}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    replace_file(path, lambda p: p.write_text(json.dumps(value, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8'))


def replace_file(path, write):
    """Swap in a finished file. Isolated test projects hard-link the atlases, so never write into one."""
    part = path.with_name(path.name + '.tmp')
    write(part); os.replace(part, path)


def mask_poly(shape, points):
    out = np.zeros(shape, np.uint8)
    cv2.fillPoly(out, [np.rint(points).astype(np.int32)], 255, lineType=cv2.LINE_AA)
    return out.astype(np.float32) / 255


class PoseFitter:
    def __init__(self, model):
        self.detector = None
        if model:
            import mediapipe as mp
            self.mp = mp
            opts = mp.tasks.vision.PoseLandmarkerOptions(
                base_options=mp.tasks.BaseOptions(model_asset_path=str(model)),
                min_pose_detection_confidence=.2, min_pose_presence_confidence=.2)
            self.detector = mp.tasks.vision.PoseLandmarker.create_from_options(opts)

    def fit(self, rgba, frame, cm, ppu):
        h, w = rgba.shape[:2]
        if self.detector:
            # Padding avoids losing raised fists or soles on tightly packed cells.
            flat = Image.new('RGB', (w+80, h+80), (214, 216, 220))
            crop = Image.fromarray(rgba)
            flat.paste(crop, (40, 40), crop)
            for rotation in (0, 90, 270, 180):
                im = flat.rotate(rotation, expand=True)
                result = self.detector.detect(self.mp.Image(image_format=self.mp.ImageFormat.SRGB, data=np.array(im)))
                if not result.pose_landmarks:
                    continue
                pts=[]
                for lm in result.pose_landmarks[0]:
                    x, y = lm.x*im.width, lm.y*im.height
                    if rotation == 90: x, y = flat.width-y, x
                    elif rotation == 270: x, y = y, flat.height-x
                    elif rotation == 180: x, y = flat.width-x, flat.height-y
                    pts.append([round(x-40, 2), round(y-40, 2), round(lm.visibility, 3)])
                return {'landmarks': pts, 'method': 'mediapipe-full', 'rotation': rotation}
        # Deterministic contour fit for completely occluded/tucked poses. The
        # manifest flags it for inspection; explicit artist points override it.
        b = np.array(frame['belt'][:2], float)
        a = math.radians(float(frame['belt'][2] if len(frame['belt']) > 2 else 0))
        right = np.array([math.cos(a), math.sin(a)])
        up = np.array([right[1], -right[0]])
        unit = cm*ppu
        sc = b + up*unit*.23
        hc = b - up*unit*.06
        p = np.zeros((33, 3)); p[:, :2] = sc; p[:, 2] = .1
        p[0,:2] = sc + up*unit*.12
        for s, e, wr, hip, sign in [(11,13,15,23,-1),(12,14,16,24,1)]:
            p[s,:2] = sc + right*unit*.075*sign
            p[e,:2] = sc + right*unit*.13*sign - up*unit*.11
            p[wr,:2] = sc + right*unit*.10*sign + up*unit*.015
            p[hip,:2] = hc + right*unit*.06*sign
        return {'landmarks': p.tolist(), 'method': 'contour-fallback', 'needs_review': True}


def source_sets(directory):
    for filename, prefix in [('sprites.json', 'atlas'), ('weapon.json', 'weapon')]:
        file = directory/filename
        if not file.exists(): continue
        data = json.loads(file.read_text(encoding='utf-8'))
        grouped = {}
        for anim, frames in data['anims'].items():
            for index, frame in enumerate(frames):
                sheet = 'weapon.webp' if prefix == 'weapon' else f'atlas_{frame.get("atlas", 0)}.webp'
                grouped.setdefault(sheet, []).append((anim, index, frame))
        for sheet, frames in grouped.items():
            path = directory/sheet
            if path.exists(): yield path, frames, float(data.get('px_per_unit', 2.2))


LUM=np.array([.299,.587,.114],np.float32)
def ell(r): return cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*r+1,2*r+1))
def segd(P,a,b):
    """Distance to a bone and the place along it."""
    x,y=P[...,0]-float(a[0]),P[...,1]-float(a[1]); vx,vy=float(b[0]-a[0]),float(b[1]-a[1]); t=np.clip((x*vx+y*vy)*(1/max(vx*vx+vy*vy,1e-3)),0,1); x-=t*vx; y-=t*vy; return np.sqrt(x*x+y*y),t
def bright_cores(mask, lum):
    """Lettering is the whitest thing on the back; a highlight on a fold is not."""
    if mask.sum() < 60: return np.zeros(mask.shape, bool)
    level = float(np.percentile(lum[mask], 97))*.90; n, lab, st, _ = cv2.connectedComponentsWithStats(mask.astype(np.uint8)); share = np.bincount(lab[mask & (lum > level)], minlength=n)/np.maximum(st[:, 4], 1); share[0] = 0; return (share > .16)[lab]
def skinmask(q):
    r,g,b,a=[q[...,i].astype(np.float32) for i in range(4)]
    return (a>128)&(r>g*1.10)&(g>b*1.08)&(r>95)&(g>50)&(r<g*1.95)
KIDS = ('mason', 'nolan')   # drawn as children: painted neckline in every outfit
BROWN = ('gavin', 'isaiah')  # coloured belts are found by colour, black ones by their ink lines
LONG = ('kyle',)            # painted with sleeves to the wrist
CURLS = {'nolan': .27, 'isaiah': .19}     # reach of the hair round the nose, in body heights
PRINTED = ('gavin', 'isaiah', 'kaden')   # white lettering round a gold crown on the back
UNDER = {'tee': [62, 80, 118]}


def soft(mask, sigma): return cv2.GaussianBlur(mask.astype(np.float32), (0, 0), sigma)
def grow(mask, r): return cv2.dilate(mask.astype(np.uint8), ell(r)) > 0


def trace_belt(rgba, belt, unit, skin):
    """The belt lies between two ink lines. Fit both lines near the knot, then follow them outwards."""
    h, w = rgba.shape[:2]; lum = (rgba[..., :3].astype(np.float32)@LUM)*(rgba[..., 3] > 128)+90*(rgba[..., 3] <= 128)
    lum = cv2.GaussianBlur(lum, (0, 0), .8); base = math.radians(float(belt[2]) if len(belt) > 2 else 0); hb = unit*.0165; hl = unit*.12
    mask = np.zeros((h, w), bool); best = None; o = np.arange(-unit*.066, unit*.066, 2.); cloth = ((rgba[..., 3] > 128) & ~skin).astype(np.float32)
    reach = hb*4.9+5; offs = np.arange(-reach, reach, .5)
    for da in np.radians(np.arange(-14, 15, 3.5)):      # mean brightness of every parallel line, once per angle
        s = np.array([math.cos(base+da), math.sin(base+da)]); n = np.array([-s[1], s[0]])
        X = np.clip(np.rint(belt[0]+s[0]*o[None]+n[0]*offs[:, None]).astype(int), 0, w-1); Y = np.clip(np.rint(belt[1]+s[1]*o[None]+n[1]*offs[:, None]).astype(int), 0, h-1); part = cloth[Y, X]; cover = part.sum(1); mean = np.where(cover > .38*len(o), (lum[Y, X]*part).sum(1)/np.maximum(cover, 1), 60.)
        c = np.arange(-hb*3.3, hb*3.31, 1.); at = lambda x: mean[np.clip(np.rint((x+reach)*2).astype(int), 0, len(mean)-1)]
        for k in (.8, .95, 1.1, 1.25):
            rim = np.minimum(np.minimum(at(c), at(c-hb*k-3.5)+4), at(c+hb*k+3.5)+4)
            score = rim-(at(c-hb*k)+at(c+hb*k))/2-.35*abs(math.degrees(da))-.22*np.abs(c+hb*.3)-3*np.maximum(0, np.abs(c/hb+.3)-.9); q = int(score.argmax())
            if best is None or score[q] > best[0]: best = (float(score[q]), base+da, float(c[q]), hb*k)
    if best is None or best[0] < 2.6: return mask
    _, ang, off, k = best; s = np.array([math.cos(ang), math.sin(ang)]); n = np.array([-s[1], s[0]]); alpha = rgba[..., 3]
    polys = []
    for sign in (1, -1):
        top, bot, bad, pts = off-k, off+k, 0, []
        for bu in np.arange(0, hl, 1.):
            def walk(p):
                q = np.array([p+dd for dd in (-1., -.5, 0, .5, 1.)]); x = belt[0]+s[0]*bu*sign+n[0]*q; y = belt[1]+s[1]*bu*sign+n[1]*q
                X = np.clip(np.rint(x).astype(int), 0, w-1); Y = np.clip(np.rint(y).astype(int), 0, h-1); v = lum[Y, X]+3*np.abs(q-p); i = int(v.argmin()); return q[i], lum[Y[i], X[i]]
            t2, lt = walk(top); b2, lb = walk(bot)
            if k*1.45 < b2-t2 < k*2.7: top, bot = t2, b2
            m = (top+bot)/2; x, y = belt[0]+s[0]*bu*sign+n[0]*m, belt[1]+s[1]*bu*sign+n[1]*m; xi, yi = int(round(x)), int(round(y))
            if not (0 <= xi < w and 0 <= yi < h) or alpha[yi, xi] < 100: break
            inner = np.mean([lum[min(h-1, max(0, int(round(belt[1]+s[1]*bu*sign+n[1]*z)))), min(w-1, max(0, int(round(belt[0]+s[0]*bu*sign+n[0]*z))))] for z in (m-k*.35, m, m+k*.35)])
            bad = bad+1 if min(lt, lb) > inner*.86 or max(lt, lb) > inner*1.12 else max(0, bad-1)
            pts.append((top, bot, bu*sign))
            if bad > 7: pts = pts[:-8]; break
        if len(pts) > 3:
            up = [(belt[0]+s[0]*u+n[0]*t, belt[1]+s[1]*u+n[1]*t) for t, b, u in pts]; lo = [(belt[0]+s[0]*u+n[0]*b, belt[1]+s[1]*u+n[1]*b) for t, b, u in pts][::-1]; polys.append(np.rint(up+lo).astype(np.int32))
    if polys and sum(len(p) for p in polys)/2 < unit*.062: return mask      # a scrap, not a belt
    m = np.zeros((h, w), np.uint8)
    for p in polys: cv2.fillPoly(m, [p], 1)
    return cv2.dilate(m, ell(1)) > 0


def belt_strip(shape, line):
    """A belt placed by hand: its middle line and half its width."""
    p = np.asarray(line['points'], np.float32); d = np.gradient(p, axis=0); n = np.stack([-d[:, 1], d[:, 0]], 1); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-3)
    m = np.zeros(shape, np.uint8); cv2.fillPoly(m, [np.rint(np.concatenate([p+n*line['half'], (p-n*line['half'])[::-1]])*8).astype(np.int32)], 1, cv2.LINE_8, 3)
    return m > 0


def shadow_skin(rgba, L, belt, unit, nearhead, down, rig):
    """Noel's skin and cloth are the same grey, but an ink line always parts them: grow both sides up to it."""
    h, w = rgba.shape[:2]; lum = rgba[..., :3].astype(np.float32)@LUM; solid = rgba[..., 3] > 60; m = np.zeros((h, w), np.int32); m[~solid] = 1
    def mark(a, b, v, t):
        q = np.zeros((h, w), np.uint8); cv2.line(q, tuple(int(round(float(z))) for z in a), tuple(int(round(float(z))) for z in b), 1, t); m[(q > 0) & solid] = v
    sc = (L[11]+L[12])/2; n, lab, st, cen = cv2.connectedComponentsWithStats(((lum > 170) & solid).astype(np.uint8)); head = L[0]
    # the white eye is the only small white spot with solid black round it
    eyes = []
    for i in range(1, n):
        if 3 <= st[i, 4] <= 90 and np.linalg.norm(cen[i]-belt) > unit*.10:
            x, y = np.rint(cen[i]).astype(int); q = (slice(max(0, y-9), y+10), slice(max(0, x-9), x+10)); ring = ~grow(lab[q] == i, 2) & solid[q]
            if ring.sum() > 90: eyes.append((float(np.percentile(lum[q][ring], 70))+.10*float(np.linalg.norm(cen[i]-L[0])), cen[i]))
    if eyes and min(eyes, key=lambda e: e[0])[0] < 34: head = np.array(min(eyes, key=lambda e: e[0])[1], np.float32)
    limbs = rig.get('limbs'); head = np.array(rig.get('head', head), np.float32)
    if limbs is None: mark(sc, sc+(belt-sc)*.8, 2, 5)
    if limbs is None:
        for a, b, e in ((11, 13, 15), (12, 14, 16)): mark(L[a], L[a]+(L[b]-L[a])*.62, 2, 5)
        for a, b, e in ((23, 25, 27), (24, 26, 28)): mark(L[a], L[b], 2, 7); mark(L[b], L[b]+(L[e]-L[b])*.62, 2, 5)
        for b, e, t in ((13, 15, 19), (14, 16, 20)): mark(L[b]+(L[e]-L[b])*.45, L[e], 3, 5); mark(L[e], L[t], 3, 5)
        for e, t in ((27, 31), (28, 32), (27, 29), (28, 30)): mark(L[e]+(L[t]-L[e])*.3, L[t], 3, 3)
    up = np.array(rig['up'], np.float32) if 'up' in rig else head-sc; up = up/max(np.linalg.norm(up), 1); mark(head-up*unit*.02, head+up*unit*.035, 3, 9)
    yy, xx = np.mgrid[:h, :w].astype(np.float32); grid = np.stack([xx, yy], -1); body = grow(cv2.morphologyEx((rgba[..., 3] > 100).astype(np.uint8), cv2.MORPH_OPEN, ell(6)) > 0, 1)
    rise = up if 'up' in rig else -down+up*.6; rise = rise/max(float(np.linalg.norm(rise)), 1e-3); skull = (np.linalg.norm(grid-(head+rise*unit*.008), axis=-1) < unit*.088) & (((grid-head)@rise) > -unit*.030); skull |= np.linalg.norm(grid-(head-rise*unit*.016), axis=-1) < unit*.044; skull &= body
    near = np.linalg.norm(grid-head, axis=-1) < unit*.068
    if limbs is not None:      # hands and feet placed by hand; whatever is far from them is cloth
        far = np.full((h, w), 1e6, np.float32); lines = [np.asarray(q, np.float32).reshape(-1, 2) for q in limbs]
        for q in lines:
            for a, b in zip(q[:-1], q[1:]): far = np.minimum(far, segd(grid, a, b)[0])
        m[(far > unit*.062) & ~grow(skull, 5) & (np.linalg.norm(grid-head, axis=-1) > unit*.10) & solid & (lum > 14)] = 2; near = (far < unit*.050) | (np.linalg.norm(grid-head, axis=-1) < unit*.068)
        for q in lines:
            for a, b in zip(q[:-1], q[1:]): mark(a, b, 3, 5)
        mark(sc, belt, 2, 3)
    else:
        for a, b in ((13, 15), (14, 16), (15, 19), (16, 20)): near |= segd(grid, L[a], L[b])[0] < unit*.034
        for a, b in ((27, 31), (28, 32), (27, 29), (28, 30)): near |= segd(grid, L[a], L[b])[0] < unit*.036
    q = np.clip(255-lum*3.2, 0, 255).astype(np.uint8); cv2.watershed(np.dstack([q, q, q]), m)
    out = grow(((m == 3) & near) | skull | (np.linalg.norm(grid-head, axis=-1) < unit*.028), 1) & solid
    # lit rims of toes, knuckles and the back of the head: thin scraps beside skin are skin, not cloth
    cloth = solid & ~out & ~(grow(lum > 215, 2) & (np.linalg.norm(grid-belt, axis=-1) < unit*.10)); core = cv2.morphologyEx(cloth.astype(np.uint8), cv2.MORPH_OPEN, ell(5)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(core)
    core = np.isin(cl, [k for k in range(1, cn) if cs[k, 4] > unit*unit*.0022]); scrap = cloth & ~grow(core, 3) & grow(near, 6)
    return out | (scrap & grow(out, int(unit*.02)))


def warm_scraps(garment, tint, yellow, r, bare, hair, nearhead, unit, weapon):
    """Fingers, toes and curls in deep shadow are as dark as the cloth, but still red brown where cloth is grey."""
    out = np.zeros(garment.shape, bool); own = tint[garment & (r < 130)]      # some uniforms are painted a little warm themselves
    least = float(np.clip(np.percentile(own, 90)+5, 12, 18)) if own.size > 50 else 12.; ratio = tint/np.maximum(r, 1); warm = garment & (tint > least) & (ratio > .40)
    dense = garment & (soft(warm, 1.4)/np.maximum(soft(garment, 1.4), .05) > .5) & (nearhead < unit*.24); n, lab, st, _ = cv2.connectedComponentsWithStats(dense.astype(np.uint8)); touch = np.unique(lab[dense & grow(hair, 4)])
    out |= np.isin(lab, [i for i in touch if i and st[i, 4] >= 6])                      # hair hanging over the collar
    vivid = garment & (tint > max(24, least*2)) & (ratio > .22) & (yellow > tint*.2)      # lit rims of toes, sword pommels; not the glow of a red patch
    n, lab, st, _ = cv2.connectedComponentsWithStats(vivid.astype(np.uint8)); touch = np.unique(lab[vivid & grow(bare | hair, 3)]); out |= garment & grow(np.isin(lab, [i for i in touch if i and 5 <= st[i, 4] < unit*unit*.004]), 1) & (tint > least)
    staff = np.zeros(garment.shape, bool)
    if weapon is not None and weapon.sum() > 200:
        out |= garment & grow(weapon, 3) & (tint > 18)
        p = np.argwhere(weapon)[:, ::-1].astype(np.float32); vx, vy, x0, y0 = cv2.fitLine(p, cv2.DIST_HUBER, 0, .01, .01).ravel(); yy, xx = np.mgrid[:garment.shape[0], :garment.shape[1]]
        staff = (np.abs((yy-y0)*vx-(xx-x0)*vy) < unit*.022) & ~grow(weapon, 1)          # the dark caps at both ends
    n, lab, st, _ = cv2.connectedComponentsWithStats((garment & ~out).astype(np.uint8))
    for i in range(1, n):
        if st[i, 4] > unit*unit*.004: continue
        x, y, w, h = st[i, :4]; m = lab[y:y+h, x:x+w] == i
        t = float(np.median(tint[y:y+h, x:x+w][m])); q = float(np.median(ratio[y:y+h, x:x+w][m]))
        if (t > least and q > .40) or (t > least*2 and q > .20) or (st[i, 4] < unit*unit*.0016 and staff[y:y+h, x:x+w][m].mean() > .6): out[y:y+h, x:x+w] |= m
    return out


def segmentation(rgba, f, rig, name, cm, ppu, drawn=None):
    """Cloth, skin, hair, belt and badges of one pose, measured in the picture; landmarks only say where things are."""
    h, w = rgba.shape[:2]; yy, xx = np.mgrid[:h, :w].astype(np.float32); grid = np.stack([xx, yy], -1); unit = cm*ppu
    L = np.asarray(rig['landmarks'], np.float32)[:, :2]; belt = np.asarray(f['belt'][:2], np.float32); sc = (L[11]+L[12])*.5
    axis = belt-sc; length = float(np.linalg.norm(axis))
    if length < unit*.09: axis = (L[23]+L[24])*.5-sc; length = max(float(np.linalg.norm(axis)), unit*.15)
    down = axis/max(float(np.linalg.norm(axis)), 1); side = np.array([down[1], -down[0]]); sep = abs(float((L[12]-L[11])@side)); sw = float(np.clip(sep, unit*.12, unit*.2))
    u, v = ((grid-sc)@side), ((grid-sc)@down); alpha = rgba[..., 3]/255.; rgb = rgba[..., :3].astype(np.float32); r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    lum = rgb@LUM; chroma = rgb.max(-1)-rgb.min(-1); mono = name.lower() == 'noel'; solid = alpha > .02
    drawn = np.zeros((h, w), np.float32) if drawn is None else drawn
    gold = (r > 140) & (g > 95) & (b < g*.55) & solid; skin = ((skinmask(rgba) & ~gold) | (drawn > .3)) & solid; head = L[0]-down*unit*.022; nearhead = np.linalg.norm(grid-head, axis=-1)
    sn, sl, ss, _ = cv2.connectedComponentsWithStats(skin.astype(np.uint8)); core = np.bincount(sl[cv2.morphologyEx(skin.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0], minlength=sn)
    skin &= ((core > 12) | (np.bincount(sl[nearhead < unit*.10], minlength=sn) > 0))[sl]      # a warm glint on a fold is not skin
    if name.lower() == 'nolan':      # his trousers have tan glints as big as a hand; real skin is far more orange
        pale = (r-b)/np.maximum(r, 1); ids = [i for i in range(1, sn) if core[i] > 0 and np.median(pale[sl == i]) < .36]; skin &= ~np.isin(sl, ids) | (drawn > .3)
    warm = (chroma > 26) & (r > b*1.18) & ~skin & (alpha > .5) & (lum < 190)      # hair, coloured belts, staff
    warm &= (nearhead < unit*(.36 if name.lower() == 'jonathan' else .17)) | (name.lower() in BROWN)
    dens = soft(warm, 2.2)/np.maximum(soft(alpha > .5, 2.2), .05)
    hair = (dens > .34) & solid & (chroma < 400); hair |= grow(warm & (dens > .3), 1); hair &= nearhead < unit*(.36 if name.lower() == 'jonathan' else .17)
    if name.lower() in CURLS:      # a ball of curls with near black gaps: take the whole outline of it
        up = -down; curls = (r > b*1.12) & (r > g*1.04) & (chroma > 9) & solid & ~grow(skin, 2) & (np.linalg.norm(grid-(L[0]+up*unit*.06), axis=-1) < unit*CURLS[name.lower()]) & (((grid-sc)@up) > unit*.035)
        curls = cv2.morphologyEx(cv2.morphologyEx(curls.astype(np.uint8), cv2.MORPH_CLOSE, ell(3)), cv2.MORPH_OPEN, ell(3)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(curls)
        if cn > 1:
            pts = np.argwhere(cl == 1+int(cs[1:, 4].argmax()))[:, ::-1].astype(np.int32); ball = np.zeros((h, w), np.uint8); cv2.fillConvexPoly(ball, cv2.convexHull(pts), 1); hair |= grow(ball, 2) & solid & ~skin
    if f.get('back') and name.lower() in PRINTED:      # the gold crest on the back is as warm as hair, and lies close to the head
        hair &= (v < unit*.02) | (nearhead < unit*.07); hn, hl, hs, hc = cv2.connectedComponentsWithStats(hair.astype(np.uint8))
        if name.lower() in CURLS and hn > 1:      # near black curls at the nape
            i = 1+int(hs[1:, 4].argmax()); nape = solid & ~skin & (v < -unit*.012) & (np.linalg.norm(grid-hc[i], axis=-1) < math.sqrt(hs[i, 4]/math.pi)*1.38) & (r-b > 7) & (r > b*1.25)      # the collar below them is grey
            hair |= cv2.morphologyEx(cv2.morphologyEx((nape | hair).astype(np.uint8), cv2.MORPH_CLOSE, ell(2)), cv2.MORPH_OPEN, ell(1)) > 0; hair &= ~skin
    red = (r > 95) & (r > g*1.7) & (r > b*1.5) & solid; blue = (b > r*1.8) & (b > 75) & (chroma > 55) & solid; gold &= (nearhead > unit*.09) & ~skin
    dim = (r > 60) & (r > g*1.55) & (r > b*1.3) & (lum < 95) & (u > -sw*.6) & (u < sw*.6) & (v > unit*.03) & (v < length*.7) & ~grow(skin, 5) & ~grow(red | blue, 6) & solid; dim = cv2.morphologyEx(dim.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0      # a flag in shadow
    seeds = cv2.morphologyEx((red | blue).astype(np.uint8), cv2.MORPH_OPEN, ell(1)) > 0
    white = (lum > 165) & (chroma < 45) & solid; badge = (red | blue) & grow(seeds, 2) & ~grow(skin, 1); badge |= white & grow(seeds & ~skin, 7)
    badge |= dim | ((lum > 88) & (chroma < 50) & grow(dim, 6) & ~skin); seeds |= dim
    badge = cv2.morphologyEx(badge.astype(np.uint8), cv2.MORPH_CLOSE, ell(4)) > 0
    badge = (grow(badge & grow(seeds, 9), 1) | gold) & ~skin
    dark = badge & (lum < 70) & (chroma < 48) & ~gold; dn, dl = cv2.connectedComponents(dark.astype(np.uint8), connectivity=4); rim = np.unique(dl[dark & grow(~badge, 1)]); inside = badge & ~np.isin(dl, rim[rim > 0]); badge &= grow(inside, 1)      # cloth round a patch is cloth
    outline = grow(skin & (alpha > .4), 2) & ~skin & (lum < 52)                   # ink round hands, face and feet
    outline |= grow(hair & (nearhead < unit*.12), 3) & ~skin & ~hair & (lum < 60) & (nearhead < unit*.13)
    beltmask = trace_belt(rgba, f['belt'] if not rig.get('belt') else rig['belt'], unit, skin) if not mono else (lum > 170) & (np.linalg.norm(grid-belt, axis=-1) < unit*.13) & (np.abs((grid-belt)@down) < unit*.06)
    if mono: beltmask = grow(cv2.morphologyEx(beltmask.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0, 3) & (soft(beltmask, 3) > .2)
    if name.lower() in BROWN:
        beltmask = warm & (np.linalg.norm(grid-belt, axis=-1) < unit*.16); beltmask = cv2.morphologyEx(cv2.morphologyEx(beltmask.astype(np.uint8), cv2.MORPH_CLOSE, ell(4)), cv2.MORPH_OPEN, ell(2)) > 0; beltmask = grow(beltmask, 2)
        if f.get('back'): beltmask &= np.abs((grid-belt)@down) < unit*.050      # not the crest above it
    if rig.get('belt') is False: beltmask[:] = False
    if rig.get('belt_line'): beltmask = belt_strip((h, w), rig['belt_line'])
    beltmask &= ~skin
    gold &= ~grow(beltmask, 2) & (np.linalg.norm(grid-belt, axis=-1) > unit*.05)
    crown = cv2.morphologyEx((gold & ~grow(hair, 2) & (v > -unit*.02) & (v < length) & (np.abs(u) < unit*.16) & (rig['_weapon_mask'] < 1 if '_weapon_mask' in rig else True)).astype(np.uint8), cv2.MORPH_OPEN, ell(2)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(cv2.dilate(crown, ell(3))); crown = (cl == 1+int(cs[1:, 4].argmax())) & (crown > 0) if cn > 1 else crown > 0
    letters = bright_cores((lum > 150) & (chroma < 40) & grow(crown, int(unit*.125)) & ~badge & solid, lum) if crown.sum() > 40 and name.lower() in PRINTED and not mono else np.zeros((h, w), bool)
    outline |= grow(outline | hair, 1) & (alpha < .92) & ~skin
    garment = solid & ~skin & ~hair & ~badge & ~letters & ~outline & ~beltmask
    if not mono: garment &= ~((nearhead < unit*.06) & (v < -unit*.03) & (chroma > 14))
    else:
        limbs = shadow_skin(rgba, L, belt, unit, nearhead, down, rig)
        limbs |= solid & ~grow(cv2.morphologyEx((alpha > .4).astype(np.uint8), cv2.MORPH_OPEN, ell(5)) > 0, 2)      # smoke
        garment &= ~limbs
    solidcloth = grow(cv2.morphologyEx(garment.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0, 1); garment &= solidcloth | ~grow(skin | hair, 4)
    if not mono:      # nothing above the mouth is cloth, except a raised sleeve
        mouth = (L[9]+L[10])*.5; brow = (L[2]+L[5])*.5-mouth; brow = brow/max(float(np.linalg.norm(brow)), 1e-3); sleeve = np.zeros((h, w), bool)
        for s, el, ha in ((11, 13, 15), (12, 14, 16)): sleeve |= np.minimum(segd(grid, L[s], L[el])[0], segd(grid, L[el], L[ha])[0]) < unit*.05
        garment &= ~((((grid-mouth)@brow) > unit*.004) & (nearhead < unit*.085) & ~sleeve)
    trunk = (np.abs(u) < sw*(.62-.06*np.clip(v/max(length, 1), 0, 1))) & (v > -unit*.03) & (v < length-unit*.012)
    arms = np.zeros((h, w), bool)
    for s, el, ha in ((11, 13, 15), (12, 14, 16)): arms |= np.minimum(segd(grid, L[s]+(L[el]-L[s])*.35, L[el])[0], segd(grid, L[el], L[ha])[0]) < unit*.040
    legs = np.zeros((h, w), bool)
    for hp, kn, an in ((23, 25, 27), (24, 26, 28)): legs |= np.minimum(segd(grid, L[hp]+(L[kn]-L[hp])*.3, L[kn])[0], segd(grid, L[kn], L[an])[0]) < unit*.055
    for poly in rig.get('preserve', []): garment &= mask_poly((h, w), poly) < .5
    if '_weapon_mask' in rig: garment &= ~rig['_weapon_mask']
    if not mono: garment &= ~warm_scraps(garment, r-b, g-b, r, skin | gold, hair, nearhead, unit, rig.get('_weapon_mask'))
    exact = rig.get('_weapon_mask'); exact = grow(exact, 2) if exact is not None and exact.sum() > 200 else True      # the drawn regions are wider than the weapon
    for poly in f.get('weapon_regions', []): garment &= (mask_poly((h, w), poly) < .01) | ~(exact & solid)
    # open neck: skin between the head and the chest, never a fist held in front of it
    fists = np.zeros((h, w), bool)
    for a_, b_ in ((15, 19), (16, 20), (15, 17), (16, 18), (13, 15), (14, 16)): fists |= segd(grid, L[a_], L[b_])[0] < unit*.030
    neck = skin & (np.abs(u) < unit*.05) & (v > -unit*.075) & (v < length*.45) & ~fists & (nearhead > unit*.035) & (drawn < .1)
    ncount, nlab, nstat, _ = cv2.connectedComponentsWithStats(neck.astype(np.uint8))
    if ncount > 1:
        i = 1+int(nstat[1:, 4].argmax()); neck = nlab == i if nstat[i, 4] > 25 else neck & False
    vs = v[neck]; low = float(np.percentile(vs, 98)) if len(vs) else length*.10; at = float(np.median(u[neck & (v > low-3)])) if len(vs) and (neck & (v > low-3)).any() else 0.
    front = not f.get('back', False) and sep > unit*.065 and letters.sum() < 20 and length > unit*.11
    return dict(grid=grid, u=u, v=v, sw=sw, length=length, unit=unit, sc=sc, side=side, down=down, garment=garment, trunk=trunk & ~arms & ~legs, skin=skin, neck=neck, low=float(np.clip(low, 0, length*.45)), at=at,
                front=front, letters=letters, alpha=alpha, lum=lum, drawn=drawn, badge=badge, belt=beltmask, name=name.lower())


def line_mask(shape, pts, width):
    k = 4; out = np.zeros((shape[0]*k, shape[1]*k), np.uint8); p = (np.asarray(pts, np.float32)+.5)*k; x0, y0 = np.maximum(p.min(0)-width*k-4, 0).astype(int)//k; x1, y1 = np.minimum((p.max(0)+width*k+4)//k+1, [shape[1], shape[0]]).astype(int)
    full = np.zeros(shape, np.float32)
    if x1 <= x0 or y1 <= y0: return full
    part = np.zeros(((y1-y0)*k, (x1-x0)*k), np.uint8); cv2.polylines(part, [np.rint(p-[x0*k, y0*k]).astype(np.int32)], False, 255, max(1, round(width*k)), cv2.LINE_AA)
    full[y0:y1, x0:x1] = cv2.resize(part, (x1-x0, y1-y0), interpolation=cv2.INTER_AREA)/255.; return full


PALETTE = {'classic': [45, 47, 53], 'hoodie': [66, 69, 78], 'white': [230, 230, 223], 'red': [124, 24, 33],
           'midnight': [33, 43, 62], 'dragon': [41, 39, 43], 'tee': [47, 50, 57], 'elite': [32, 39, 53]}
COLLAR = {'classic': ([74, 76, 84], None), 'tee': ([25, 26, 31], [104, 107, 115]), 'white': ([33, 32, 37], [168, 34, 42]),
          'red': ([26, 22, 26], None), 'dragon': ([190, 146, 62], None), 'midnight': ([92, 106, 132], None), 'elite': ([176, 142, 78], None), 'hoodie': ([88, 92, 103], None)}


def undersleeves(seg, J, outfit):
    """Which cloth is sleeve. The ink lines of the painting part arm, body and leg; the joints only say where to start."""
    garment, unit, g, u, v, sw, ln = seg['garment'], seg['unit'], seg['grid'], seg['u'], seg['v'], seg['sw'], seg['length']; h, w = garment.shape
    m = np.zeros((h, w), np.int32); far = np.full((h, w), 1e6, np.float32); leg = far.copy(); start = np.zeros((h, w), bool); cut = .52 if outfit == 'tee' else .14
    def mark(a, b, value, thick):
        q = np.zeros((h, w), np.uint8); cv2.line(q, tuple(int(round(float(z))) for z in a), tuple(int(round(float(z))) for z in b), 1, thick); m[(q > 0) & garment] = value
    for a, b in ((23, 25), (24, 26), (25, 27), (26, 28)): mark(J[a]+(J[b]-J[a])*.25, J[b], 4, 5); leg = np.minimum(leg, segd(g, J[a], J[b])[0])
    mark(seg['sc']+seg['down']*unit*.01, seg['sc']+seg['down']*ln*.97, 2, max(3, round(unit*.05)))
    for s, el, ha in ((11, 13, 15), (12, 14, 16)):
        e = J[s]+(J[el]-J[s])*cut; mark(J[s]+(seg['sc']-J[s])*.25, J[s]+(seg['sc']-J[s])*.7, 2, 5); mark(J[s]+(J[el]-J[s])*max(cut, .35), J[el], 3, 5); mark(J[el], J[ha], 3, 5)
        d1, d2 = segd(g, e, J[el])[0], segd(g, J[el], J[ha])[0]; ahead = ((g-e)@(J[el]-J[s])) > 0; start |= (ahead & (d1 < unit*.085)) | (d2 < unit*(.080 if seg['front'] or seg['neck'].any() else .05)); far = np.minimum(far, np.where(ahead, np.minimum(d1, d2), np.where(d2 < unit*.05, d2, 1e6)))
    m[~garment & (m == 0)] = 1; q = np.clip(255-seg['lum']*3.2, 0, 255).astype(np.uint8); cv2.watershed(np.dstack([q, q, q]), m)
    side = (np.abs(u) > sw*.60) & (v < ln*1.05) & (far < unit*.062) & (far < leg*.9)      # hangs clear of the body
    arm = garment & start & (((m == 3) & (far < np.where((np.abs(u) < sw*.52) & (v > 0) & (not seg['front'] and not seg['neck'].any()), unit*.046, unit*.080))) | side | (far < unit*(.044 if seg['front'] or seg['neck'].any() else .018))) & (far < leg*1.2)
    arm = cv2.morphologyEx(cv2.morphologyEx(arm.astype(np.uint8), cv2.MORPH_CLOSE, ell(6)), cv2.MORPH_OPEN, ell(3)); n, lab, st, _ = cv2.connectedComponentsWithStats(arm)
    arm = np.isin(lab, [i for i in range(1, n) if st[i, 4] > unit*unit*.0021]) & garment
    rest = garment & ~arm; n, lab, st, _ = cv2.connectedComponentsWithStats(rest.astype(np.uint8)); size = np.maximum(st[:, 4], 1)      # crumbs of body colour inside a sleeve
    crumb = (size < unit*unit*.0035) & (np.bincount(lab[grow(arm, 2)], minlength=n) > 0) & (np.bincount(lab.ravel(), weights=far.ravel(), minlength=n)/size < unit*.06); crumb[0] = False
    arm |= crumb[lab]
    return arm


def open_collar(put, seg, k, outfit, shape):
    """Bare neck, then the band that frames it. Everything stays behind fists, sleeves, patches and weapons."""
    unit, down, side, room = seg['unit'], seg['down'], seg['side'], k['room'].astype(np.float32); c, thin = COLLAR[outfit]; ink = [17, 16, 20]
    t = np.clip(k['along']/(unit*.012)+.5, 0, 1)[..., None]; put(k['mask'], [28, 17, 15]); inner = np.clip(cv2.GaussianBlur((cv2.erode((k['mask'] > .5).astype(np.uint8), ell(1)) > 0).astype(np.float32), (0, 0), .6), 0, 1)*k['mask']
    put(inner, k['shd']); put(inner*t[..., 0], k['base'])
    L_, R_ = k['poly'][4 if k['gi'] else -1], k['poly'][2]
    if k['gi']:
        end = seg['sc']+down*seg['length']*1.03+side*seg['sw']*.22; back = down*unit*.030
        for a, b in ((R_-back, k['tip']+(k['tip']-R_)*.18), (L_-back, None)):
            line = [a, a+back, b] if b is not None else [a, a+back, k['tip'], end]
            put(line_mask(shape, line, unit*.0165)*room, ink); put(line_mask(shape, line, unit*.0105)*room, c)
            if thin: put(line_mask(shape, line, 1.1)*room, thin)
    else:
        rim = np.concatenate([k['poly'][2:], k['poly'][:0]]); put(line_mask(shape, rim, unit*.014)*room, ink); put(line_mask(shape, rim, unit*.009)*room, c)
        if thin: put(line_mask(shape, rim, 1.1)*room, thin)


def open_neck(rgba, seg, L, outfit):
    """Kyle is painted in a stand collar. Uniforms cross over below a bare neck, shirts have a round neck."""
    unit, down, side, sc, grid = seg['unit'], seg['down'], seg['side'], seg['sc'], seg['grid']; h, w = seg['garment'].shape
    mouth = (L[9]+L[10])*.5; ears = (L[7]+L[8])*.5; turn = float(np.clip(((L[0]-ears)@side)/(unit*.035), -1, 1))
    pit = sc+side*turn*unit*.014-down*unit*.004; top = mouth+(pit-mouth)*.12; ax = pit-top; n = float(np.linalg.norm(ax))
    if not seg['front'] or n < unit*.028 or n > unit*.13 or (ax/n)@down < .35: return None
    ax = ax/n; sd = np.array([ax[1], -ax[0]]); gi = outfit != 'tee'
    if gi: tip = pit+down*seg['length']*.23+side*turn*unit*.004; poly = [top-sd*unit*.015, top+sd*unit*.015, pit+side*unit*.027-down*unit*.012, tip, pit-side*unit*.027-down*unit*.012]
    else:
        a = np.linspace(0, math.pi, 13); poly = [top-sd*unit*.018, top+sd*unit*.018]+[pit-down*unit*.006+side*unit*.036*math.cos(t)+down*unit*.026*math.sin(t) for t in a]; tip = pit+down*unit*.02
    arms = np.zeros((h, w), bool)
    for s, el, ha in ((11, 13, 15), (12, 14, 16)): arms |= np.minimum(segd(grid, L[s]+(L[el]-L[s])*.5, L[el])[0], segd(grid, L[el], L[ha])[0]) < unit*.027
    room = seg['garment'] & ~arms & (np.linalg.norm(grid-pit, axis=-1) < unit*.10)
    band = seg['garment'] & ~arms & (seg['v'] < seg['length']*1.04); m = mask_poly((h, w), poly)*room*((segd(grid, top, pit)[0] < unit*.023) | ((grid-pit)@down > 0)); px = rgba[seg['skin'] & (seg['alpha'] > .9)][:, :3].astype(np.float32)
    if m.sum() < unit*unit*.0006 or len(px) < 60: return None
    lu = px@LUM; q = np.percentile(lu, [12, 28, 45, 80]); shd = np.median(px[(lu >= q[0]) & (lu <= q[1])], 0); base = np.median(px[(lu >= q[2]) & (lu <= q[3])], 0)
    return dict(mask=m, room=band, pit=pit, tip=tip, gi=gi, shd=shd, base=base, along=(grid-pit)@down, poly=np.array(poly))


def paint(rgba, seg, outfit, materials, joints=None):
    rgb = rgba[..., :3].astype(np.float32).copy(); h, w = rgb.shape[:2]; u, v, sw, ln, unit = seg['u'], seg['v'], seg['sw'], seg['length'], seg['unit']; garment, trunk = seg['garment'], seg['trunk']; sc, side, down = seg['sc'], seg['side'], seg['down']
    kid = seg['name'] in KIDS; kyle = seg['name'] in LONG; lum = seg['lum']
    if (outfit in ('tee', 'hoodie', 'midnight', 'elite') and not kid and seg['front']) or (kyle and seg['front']):
        # a knit or zipped front has no cross-over lapel: smooth the old one away inside the chest
        k = (garment & trunk).astype(np.float32); m = soft(k, 1.5)*k; b = cv2.GaussianBlur(lum*k, (0, 0), 3.2)/np.maximum(cv2.GaussianBlur(k, (0, 0), 3.2), .05); lum = lum*(1-m)+np.maximum(b, 20)*m
    shade = np.clip(lum/74., .10, 1.7)
    if seg['name'] == 'noel': shade = np.minimum(shade, 1.35)
    if outfit == 'white':
        x = np.clip(cv2.GaussianBlur(lum, (0, 0), .7)/95., 0, 1); shade = .40+.60*np.power(x, .5); edge = cv2.erode((seg['alpha'] > .5).astype(np.uint8), ell(1)) == 0; shade = np.where(edge & (lum < 60), np.minimum(shade, .22), shade)
    tile = materials[{'classic': 2, 'hoodie': 4, 'white': 7, 'red': 2, 'midnight': 1, 'dragon': 5, 'tee': 0, 'elite': 3}[outfit]]
    out = np.array(PALETTE[outfit], np.float32)*shade[..., None]
    if outfit in ('red', 'dragon', 'midnight', 'elite', 'hoodie'): out += np.clip(lum-95, 0, 90)[..., None]*.35
    if outfit == 'dragon':
        k = .90; sample = tile[np.mod(np.rint(v*k).astype(int), tile.shape[0]), np.mod(np.rint(u*k).astype(int), tile.shape[1])].astype(np.float32)
        gold = (sample[..., 0] > sample[..., 2]*1.8) & (sample[..., 0] > 85) & trunk & (v > unit*.05) & (v < ln*.93) & (np.abs(u) > sw*.08) & (seg['front'] or seg['letters'].sum() > 20) & ~grow(seg['letters'], 6)
        out = np.where(gold[..., None], sample*(.55+.38*np.clip(shade, 0, 1))[..., None], out)
    if outfit in UNDER:
        shape = 'arm_tee' if outfit == 'tee' else 'arm_vest'      # two vests share one shape
        if shape not in seg: seg[shape] = undersleeves(seg, joints, outfit)
        arm = seg[shape]; k = np.clip(soft(arm, .9)*1.5-.25, 0, 1)*garment; seam = grow(arm, 1) & ~arm & garment & ~grow(~garment, 1)
        out = out*(1-k[..., None])+(np.array(UNDER[outfit], np.float32)*np.interp(lum, [0, 10, 30, 95, 150], [.15, .22, .58, 1.0, 1.12])[..., None])*k[..., None]; out = np.where(seam[..., None], out*.4, out)
    a = np.clip(cv2.GaussianBlur(garment.astype(np.float32), (0, 0), .75)*1.5-.25, 0, 1)*(garment if seg['name'] == 'noel' else ~(seg['skin'] | seg['badge'] | seg['belt'] | seg['letters'])); rgb = rgb*(1-a[..., None])+out*a[..., None]
    chest = garment & trunk
    def put(m, color, lit=.0):
        nonlocal rgb
        c = np.array(color, np.float32)*(1 if not lit else (1-lit+lit*np.clip(shade, .3, 1.15))[..., None]); rgb = rgb*(1-m[..., None])+c*m[..., None]
    def world(x, y): return sc+side*x+down*y
    def middle(y): return seg['at']*(1-np.clip((y-seg['low'])/max(ln-seg['low'], 1), 0, 1))     # from the neck opening to the knot
    def stroke(points, color, width=1.1, strength=1.): put(line_mask((h, w), [world(x, y) for x, y in points], width)*chest*strength, color)
    low = seg['low']
    cross = [(seg['at']-sw*.20, -unit*.012), (seg['at']+sw*.02, ln*.34), (sw*.16, ln*.74)]; free = line_mask((h, w), [world(x, y) for x, y in cross], 2.) if kyle else chest
    neck = open_neck(rgba, seg, joints, outfit) if kyle and joints is not None and outfit not in ('hoodie', 'midnight', 'elite') else None
    if neck is not None:
        open_collar(put, seg, neck, outfit, (h, w))
    elif seg['front'] and kyle and (free*chest).sum() > .8*free.sum() and outfit in ('classic', 'white', 'red', 'dragon'):
        c = COLLAR[outfit][0]; x = seg['at']; stroke([(x-sw*.20, -unit*.012), (x+sw*.02, ln*.34), (sw*.16, ln*.74)], [16, 16, 20], 3.6); stroke([(x-sw*.20, -unit*.012), (x+sw*.02, ln*.34), (sw*.16, ln*.74)], c, 2.2); stroke([(x+sw*.20, -unit*.012), (x+sw*.03, ln*.31)], c, 2.2)
    if seg['front'] and outfit == 'hoodie':
        for q in (-1, 1): stroke([(middle(low)+q*sw*.09, low+unit*.016), (middle(ln*.5)+q*sw*.11, max(low+unit*.05, ln*.52))], [186, 185, 178], 1.2)
        x = middle(ln*.8); stroke([(x-sw*.31, ln*.93), (x-sw*.29, ln*.76), (x-sw*.20, ln*.66), (x+sw*.20, ln*.66), (x+sw*.29, ln*.76), (x+sw*.31, ln*.93)], [27, 28, 34], 1.5)
    if seg['front'] and outfit == 'elite':
        path = [(middle(y), y) for y in np.linspace(low+1, ln, 12)]; stroke(path, [20, 23, 30], 3.4); stroke(path, [176, 181, 188], 1.5)
    if seg['front'] and outfit in ('midnight', 'elite'):
        for q in (-1, 1): stroke([(q*sw*.36, unit*.012), (q*sw*.43, ln*.3), (q*sw*.37, ln*.95)], COLLAR[outfit][0], 1.2, .8)
    # collar: follows the painted edge of the open neck, so it is right in every turn of the body
    if seg['neck'].any() and neck is None:
        near = garment & (v > -unit*.055) & (np.abs(u-seg['at']) < unit*.075); d = cv2.distanceTransform((~seg['neck']).astype(np.uint8), cv2.DIST_L2, 5); c, thin = COLLAR[outfit]; wide = {'hoodie': 7.5, 'tee': 4.6, 'white': 4.4, 'elite': 5.}.get(outfit, 3.4)
        put(np.clip(wide+.5-d, 0, 1)*np.clip(d-1.2, 0, 1)*near, c, .5)
        if thin: put(np.clip(1.1-np.abs(d-wide-.6), 0, 1)*near, thin)
        if outfit == 'hoodie': put(np.clip(1.1-np.abs(d-wide-.4), 0, 1)*near, [24, 25, 30])
    if seg['letters'].any():
        m = np.clip((seg['lum']-70)/110, 0, 1)*grow(seg['letters'], 1)*~seg['badge']; base = np.array(PALETTE[outfit], np.float32)*(.86 if outfit == 'white' else .8); ink = np.array([30, 30, 35.] if outfit == 'white' else [236, 234, 226.]); z = grow(seg['letters'], 1) & ~seg['badge'] & ~seg['skin']; rgb = np.where(z[..., None], base*(1-m[..., None])+ink*m[..., None], rgb)
    out = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), rgba[..., 3]])
    out[~grow(out[..., 3] > 0, 2)] = 0
    return out


def load_materials():
    source=np.array(Image.open(ART/'materials.png').convert('RGB'))
    h,w=source.shape[:2]
    return [np.array(Image.fromarray(source[(i//4)*h//2:(i//4+1)*h//2,(i%4)*w//4:(i%4+1)*w//4]).resize((96,96),Image.Resampling.LANCZOS)) for i in range(8)]


def whole_staff(mask):
    """The staff mask skips the cloth wrap in the middle. Fill the band between its two ends."""
    p = np.argwhere(mask)[:, ::-1].astype(np.float32)
    if len(p) < 200: return mask
    vx, vy, x0, y0 = cv2.fitLine(p, cv2.DIST_HUBER, 0, .01, .01).ravel(); t = (p-[x0, y0])@[vx, vy]; c = np.abs((p-[x0, y0])@[-vy, vx]); near = c < 8; lo, hi = np.percentile(t[near], [.5, 99.5]); half = float(np.percentile(c[near], 90))+1
    m = np.zeros(mask.shape, np.uint8); q = [(x0+vx*a-vy*b, y0+vy*a+vx*b) for a, b in ((lo, -half), (hi, -half), (hi, half), (lo, half))]; cv2.fillPoly(m, [np.rint(np.array(q)*8).astype(np.int32)], 1, cv2.LINE_8, 3)
    return mask | (m > 0)


def dress(name, crop, f, rig, cm, ppu, materials, wanted):
    """All cuts share the same hand, belt, elbow, and weapon sockets."""
    if rig.get('points'):      # single joints corrected by hand
        rig = dict(rig, landmarks=[list(q) for q in rig['landmarks']])
        for k, q in rig['points'].items(): rig['landmarks'][int(k)][:2] = q
    if name.lower() in STAFF and rig.get('_weapon_mask') is not None:
        rig = dict(rig, _weapon_mask=whole_staff(rig['_weapon_mask']))
    joints = np.asarray(rig['landmarks'], np.float32)[:, :2]
    dressed = {}
    if any(o in bare_arms.CUTS for o in wanted):
        dressed = bare_arms.tailor(crop, name.lower(), f, rig, joints)
    if any(o not in dressed for o in wanted):
        seg = segmentation(crop, f, rig, name, cm, ppu)
        for o in wanted:
            if o not in dressed:
                dressed[o] = paint(crop, seg, o, materials, joints)
    return dressed


def dress_job(job):
    cv2.setNumThreads(1); return dress(*job)


def fighter_folder(name):
    return next(p for p in (ROOT/'Source/Characters').iterdir() if p.name.lower() == name.lower())


def fitted_cuts(name):
    if name.lower() in SINGLE_PAINT:
        return bare_arms.CUTS
    return [o for o in OUTFITS if o != 'classic' or name.lower() == 'kyle']


def bake(name,args,fitter,materials,pool=None):
    directory=fighter_folder(name)/'sprites'
    name=directory.parent.name
    character=directory.parent/'character.json'
    if not (directory/'sprites.json').exists():
        print(f'{name}: sprites not ready',flush=True); return False
    cm=float(json.loads(character.read_text(encoding='utf-8')).get('height_cm',HEIGHTS.get(name.lower(),170)))
    rigfile=ART/'rigs'/f'{name.lower()}.json'
    rigs=json.loads(rigfile.read_text()) if rigfile.exists() else {'schema':1,'poses':{}}
    overrides=ART/'overrides'/f'{name.lower()}.json'
    override=json.loads(overrides.read_text()) if overrides.exists() else {}
    manifest={'schema':1,'version':VERSION,'character':name.lower(),'outfits':{},'sources':{},'poses':0,'fallbacks':[],'arms':{}}
    thumbnails={key:[] for key in OUTFITS}
    target=OUT/name.lower(); target.mkdir(parents=True,exist_ok=True)
    before=target/'manifest.json'; before=json.loads(before.read_text()) if before.exists() else {}
    selected=bare_arms.CUTS if args.arms_only or args.masks_only else fitted_cuts(name)
    if args.arms_only:
        manifest['outfits']={o:files for o,files in before.get('outfits',{}).items() if o not in bare_arms.CUTS}
    adjustments=ART/'arms'/f'{name.lower()}.json'
    fit_notes=json.loads(adjustments.read_text()) if adjustments.exists() else {}
    for path,frames,ppu in source_sets(directory):
        content=path.read_bytes(); stamp=digest(content)
        source=np.array(Image.open(path).convert('RGBA'))
        manifest['sources'][path.name]=stamp
        if args.arms_only and name.lower() not in SINGLE_PAINT and before.get('sources',{}).get(path.name)!=stamp:
            raise RuntimeError(f'{name}: other costumes also need a new {path.name}, run a full bake')
        atlases={o:source.copy() for o in selected}
        weapon_mask=np.zeros(source.shape[:2],bool)
        maskfile=ROOT/'Source/Assets/Gear/weapon_masks.json'
        if path.name=='weapon.webp' and maskfile.exists():
            masks=json.loads(maskfile.read_text()).get('atlases',{})
            entry=masks.get(f'res://Characters/{name}/sprites/{path.name}',{})
            if entry.get('width')==source.shape[1] and entry.get('height')==source.shape[0]:
                for wy,wx,count in entry.get('runs',[]): weapon_mask[wy,wx:wx+count]=True
        rendered={}
        order=[]
        changed=False
        for anim,index,f in frames:
            x,y,w,h=f['rect']; crop=source[y:y+h,x:x+w]
            key=f'{path.stem}/{anim}/{index}'
            signature=digest(crop.tobytes())[:16]
            rig=rigs['poses'].get(key)
            if not rig or rig.get('source')!=signature:
                if not fitter.detector:
                    raise RuntimeError(f'{name} {key}: new art needs --model; refusing a stale outfit bake')
                rig=fitter.fit(crop,f,cm,ppu); rig['source']=signature
                rigs['poses'][key]=rig
                changed=True
            fitted=dict(rig); fitted.update(override.get(key,{}))
            if key in fit_notes:
                fitted['arm_adjustments']=fit_notes[key]
            fitted['_weapon_mask']=weapon_mask[y:y+h,x:x+w]
            if fitted.get('needs_review') and key not in fit_notes: manifest['fallbacks'].append(key)
            order.append((anim,index,f,crop,fitted))
            manifest['poses']+=1
        if changed: write_json(rigfile,rigs)
        keep=args.masks_only or (bool(args.sheets) and path.stem not in args.sheets)
        if keep:
            files={o:target/o/path.name for o in selected}
            if before.get('version')!=VERSION or before.get('sources',{}).get(path.name)!=stamp or not all(p.exists() for p in files.values()):
                raise RuntimeError(f'{name} {path.name} is out of date too; bake it as well')
            if args.preview: atlases={o:np.array(Image.open(p).convert('RGBA')) for o,p in files.items()}
        else:
            work={}
            for anim,index,f,crop,fitted in order: work.setdefault((tuple(f['rect']),tuple(f['belt']),f.get('back',False)),(name,crop,f,fitted,cm,ppu,materials,selected))
            rendered=dict(zip(work,(pool.map(dress_job,work.values()) if pool else map(dress_job,work.values()))))
        for anim,index,f,crop,fitted in order:
            identity=(tuple(f['rect']),tuple(f['belt']),f.get('back',False)); x,y,w,h=f['rect']
            if keep: looks={o:atlases[o][y:y+h,x:x+w].copy() for o in selected}
            else:
                looks=rendered[identity]
                for o in selected: atlases[o][y:y+h,x:x+w]=looks[o]
            pick=0 if anim in ('idle','armed') else (2 if anim in ('run','heavy_down','victory') else 1)
            if anim in PREVIEW and index==pick:
                for o in selected: thumbnails[o].append((anim,Image.fromarray(looks[o])))
        for outfit,atlas in atlases.items():
            manifest['outfits'].setdefault(outfit,{})[path.name]=f'{outfit}/{path.name}'
            if keep: continue
            dest=target/outfit/path.name; dest.parent.mkdir(parents=True,exist_ok=True)
            quality=89 if outfit in bare_arms.CUTS else 84
            replace_file(dest,lambda p: Image.fromarray(atlas).save(p,'WEBP',quality=quality,method=4,exact=True))
        mask_path=target/'tank'/f'{path.stem}_skin.png'
        manifest['arms'][path.name]=f'tank/{mask_path.name}'
        if not keep or args.masks_only:
            body=np.array(Image.open(target/'sleeveless'/path.name).convert('RGBA'))
            matte=np.zeros(source.shape[:2]+((3,) if name.lower()=="noel" else ()),np.uint8)
            seen=set()
            for anim,index,f,crop,fitted in order:
                x,y,w,h=f['rect']
                if (x,y) in seen: continue
                seen.add((x,y))
                matte[y:y+h,x:x+w]=bare_arms.coverage(body[y:y+h,x:x+w],name.lower(),fitted)
            small=cv2.resize(matte,((matte.shape[1]+3)//4,(matte.shape[0]+3)//4),interpolation=cv2.INTER_AREA)
            replace_file(mask_path,lambda p: Image.fromarray(small).save(p,'PNG'))
        elif not mask_path.is_file():
            raise RuntimeError(f'{name}: missing arm mask {mask_path.name}, run --masks-only')
        if not keep: print(f'{name} {path.name}: fitted {len(frames)} poses x {len(selected)} costumes',flush=True)
    write_json(target/'manifest.json',manifest)
    if args.preview:
        pv=ROOT/'build/outfit_preview'; pv.mkdir(parents=True,exist_ok=True)
        cols=len(PREVIEW); cw,ch=210,300
        sheet=Image.new('RGB',(cw*cols,ch*len(selected)),(30,34,43)); dr=ImageDraw.Draw(sheet)
        for row,outfit in enumerate(selected):
            for anim,im in thumbnails[outfit]:
                col=PREVIEW.index(anim); im.thumbnail((cw-16,ch-32),Image.Resampling.LANCZOS)
                sheet.paste(im,(col*cw+(cw-im.width)//2,row*ch+ch-26-im.height),im)
                dr.text((col*cw+8,row*ch+ch-21),f'{outfit} / {anim}',fill=(236,223,193))
        sheet.save(pv/f'{name}.jpg',quality=90)
    print(f'{name}: {manifest["poses"]} poses; {len(manifest["fallbacks"])} contour fits require review',flush=True)
    return True


def check(names):
    failures=[]
    for name in names:
        directory=fighter_folder(name)/'sprites'
        mpath=OUT/name.lower()/'manifest.json'
        if not mpath.exists(): failures.append(f'{name}: no costume manifest'); continue
        manifest=json.loads(mpath.read_text())
        if manifest.get('version')!=VERSION: failures.append(f'{name}: outdated baker version')
        for path,frames,ppu in source_sets(directory):
            if manifest['sources'].get(path.name)!=digest(path.read_bytes()): failures.append(f'{name}: stale {path.name}')
            if path.name=='weapon.webp':
                entry=json.loads((ROOT/'Source/Assets/Gear/weapon_masks.json').read_text())['atlases'].get(f'res://Characters/{directory.parent.name}/sprites/weapon.webp',{})
                if entry.get('source')!=digest(path.read_bytes()): failures.append(f'{name}: weapon mask made from another weapon.webp, run bake_weapon_gear.py')
            alpha=np.asarray(Image.open(path).convert('RGBA').getchannel('A'))
            mask=mpath.parent/manifest.get('arms',{}).get(path.name,'')
            expected=((alpha.shape[1]+3)//4,(alpha.shape[0]+3)//4)
            if not mask.is_file() or Image.open(mask).size!=expected:
                failures.append(f'{name}: missing or wrong arm mask {path.name}')
            else:
                coverage=np.asarray(Image.open(mask).convert('RGB'))[...,0]
                for anim,index,f in frames:
                    x,y,w,h=f['rect']
                    if not (coverage[(y+3)//4:(y+h)//4,(x+3)//4:(x+w)//4]>90).any():
                        failures.append(f'{name}: no arm coverage {path.name} {anim}/{index}')
            for outfit in fitted_cuts(name):
                rel=manifest['outfits'].get(outfit,{}).get(path.name)
                if not rel or not (mpath.parent/rel).exists(): failures.append(f'{name}: missing {outfit}/{path.name}')
                else:
                    dressed=np.asarray(Image.open(mpath.parent/rel).convert('RGBA').getchannel('A'))
                    if dressed.shape!=alpha.shape: failures.append(f'{name}: size mismatch {rel}')
                    elif outfit in bare_arms.CUTS:
                        if np.array_equal(dressed,alpha): failures.append(f'{name}: sleeves never recut {rel}')
                        for anim,index,f in frames:
                            x,y,w,h=f['rect']
                            outline=dressed[y:y+h,x:x+w]
                            # Catch a broken wrist, a severed forearm or a loose
                            # sleeve. Allow the small wisps surrounding Noel.
                            _,_,stats,_=cv2.connectedComponentsWithStats((outline>100).astype(np.uint8))
                            limits=192 if name.lower()=='noel' else 34
                            if np.count_nonzero(stats[1:,cv2.CC_STAT_AREA]>limits)>1:
                                failures.append(f'{name}: detached paint {rel} {anim}/{index}')
                            ratio=outline.sum()/max(1,alpha[y:y+h,x:x+w].sum())
                            if not .73 < ratio < 1.07:
                                failures.append(f'{name}: check silhouette {rel} {anim}/{index} ({ratio:.2f})')
                    elif not np.array_equal(dressed,alpha): failures.append(f'{name}: outline changed {rel}')
        print(f'{name}: {manifest.get("poses",0)} poses / {len(manifest.get("outfits",{}))} baked outfits',flush=True)
    for failure in failures: print('FAIL',failure)
    return not failures


def main():
    # The user may be playing a separate installation. Limit this offline bake
    # to background CPU priority; never inspect or control another process.
    if sys.platform=='win32':
        import ctypes
        ctypes.windll.kernel32.SetPriorityClass(ctypes.windll.kernel32.GetCurrentProcess(),0x4000)
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--characters',nargs='+')
    parser.add_argument('--all',action='store_true')
    parser.add_argument('--arms-only',action='store_true',help='only replace the tank and sleeveless cuts')
    parser.add_argument('--masks-only',action='store_true',help='refresh the shared exposed arm coverage maps')
    parser.add_argument('--sheets',nargs='+',help='bake only these sheets (atlas_2 weapon); the others must be current')
    parser.add_argument('--jobs',type=int,default=1,help='poses dressed at the same time')
    parser.add_argument('--model',type=Path)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--preview',action='store_true')
    args=parser.parse_args()
    if args.masks_only: args.arms_only=True
    names=args.characters or [p.name for p in sorted((ROOT/'Source/Characters').iterdir()) if (p/'sprites/sprites.json').exists()]
    cv2.setNumThreads(1)
    if args.check: return 0 if check(names) else 1
    fitter=PoseFitter(args.model); materials=None if args.arms_only else load_materials()
    pool=ProcessPoolExecutor(args.jobs) if args.jobs>1 else None
    try:
        for name in names: bake(name,args,fitter,materials,pool)
    finally:
        if pool: pool.shutdown()
    return 0


if __name__=='__main__': sys.exit(main())
