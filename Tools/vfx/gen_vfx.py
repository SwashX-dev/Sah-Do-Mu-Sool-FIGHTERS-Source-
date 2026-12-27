"""Paints every effect texture of the match view into one atlas (Assets/VFX/fx.png + fx.json).

Ink-and-cel look: hard black contour, flat two-tone fill, dry-brush edges. Shapes are drawn at 4x and
reduced. Fills are white or grey so the game can tint them. Deterministic: same seed, same pixels.
Usage: python Tools/vfx/gen_vfx.py
"""
import json, math, os
import cv2
import numpy as np

SS = 4
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "Source", "Assets", "VFX")
rng = np.random.default_rng(4021)
items = {}


def blank(w, h):
    return np.zeros((h * SS, w * SS), np.float32)


def poly(m, pts, v=1.0):
    cv2.fillPoly(m, [np.round(np.array(pts) * SS * 16).astype(np.int32)], v, cv2.LINE_8, 4)
    return m


def down(m):
    return cv2.resize(m, (m.shape[1] // SS, m.shape[0] // SS), interpolation=cv2.INTER_AREA)


def grow(m, px):
    k = int(px * SS) | 1
    return cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k)))


def noise(w, h, cell, seed):
    r = np.random.default_rng(seed)
    g = r.random((max(2, int(h / cell) + 2), max(2, int(w / cell) + 2))).astype(np.float32)
    return cv2.resize(g, (w, h), interpolation=cv2.INTER_CUBIC)


def fbm(w, h, cell, seed, octs=4):
    out = np.zeros((h, w), np.float32); a = 1.0; t = 0.0
    for o in range(octs):
        out += noise(w, h, max(2, cell / 2 ** o), seed + o * 13) * a; t += a; a *= 0.5
    return out / t


def put(name, lum, alpha):
    """lum and alpha are final-size float arrays 0..1."""
    lum = np.clip(lum, 0, 1); alpha = np.clip(alpha, 0, 1)
    img = np.dstack([lum, lum, lum, alpha])
    items[name] = (img * 255 + 0.5).astype(np.uint8)


def ink(name, fill, shade=None, outline=3.0, shade_v=0.62, hi=None):
    """fill/shade/hi are 4x masks. Black contour round the fill, second tone where shade is set."""
    body = np.clip(fill, 0, 1)
    ol = grow(body, outline * 2) if outline > 0 else body
    lum = np.zeros_like(body)
    lum[body > 0.5] = 1.0
    if shade is not None:
        lum[(shade > 0.5) & (body > 0.5)] = shade_v
    if hi is not None:
        lum[(hi > 0.5) & (body > 0.5)] = 1.0
    a = down(ol); l = down(lum) / np.maximum(a, 1e-3)
    put(name, l, a)


def star(w, h, spikes, r_in, r_out, seed, stretch=1.0, bias=0.0):
    """Irregular burst: long and short spikes with slightly curved sides."""
    r = np.random.default_rng(seed); cx, cy = w / 2, h / 2; pts = []
    for i in range(spikes):
        a = (i + r.uniform(-0.22, 0.22)) / spikes * math.tau
        long = (1.0 if i % 2 == 0 else r.uniform(0.5, 0.72)) * r.uniform(0.82, 1.0)
        fwd = 1.0 + bias * math.cos(a)
        ro = r_out * long * fwd
        b = (i + 0.5 + r.uniform(-0.12, 0.12)) / spikes * math.tau
        pts.append((cx + math.cos(a) * ro * stretch, cy + math.sin(a) * ro))
        ri = r_in * r.uniform(0.8, 1.15)
        pts.append((cx + math.cos(b) * ri * stretch, cy + math.sin(b) * ri))
    return pts


def shards(m, w, h, seed, n, r0, r1, stretch=1.0):
    r = np.random.default_rng(seed)
    for i in range(n):
        a = r.uniform(0, math.tau); d = r.uniform(r0, r1); L = r.uniform(10, 24); t = r.uniform(2, 4.5)
        c, s = math.cos(a), math.sin(a); X, Y = w / 2 + c * d * stretch, h / 2 + s * d
        poly(m, [(X - s * t, Y + c * t), (X + c * L * stretch, Y + s * L), (X + s * t, Y - c * t), (X - c * 5, Y - s * 5)])
    return m


# ---------------------------------------------------------------- impacts
for i in range(3):
    ink(f"hit_hand_{i}", shards(poly(blank(256, 256), star(256, 256, 12 + i * 2, 27, 104, 10 + i)), 256, 256, 90 + i, 6, 74, 98), outline=2.6)
for i in range(3):
    ink(f"hit_heavy_{i}", shards(poly(blank(420, 420), star(420, 420, 18 + i * 2, 46, 184, 30 + i)), 420, 420, 95 + i, 10, 120, 170), outline=3.4)
for i in range(2):
    ink(f"hit_foot_{i}", shards(poly(blank(384, 224), star(384, 224, 16, 25, 90, 50 + i, 1.6, 0.18)), 384, 224, 99 + i, 7, 62, 84, 1.6), outline=2.8)
# the hot centre: no contour, soft edge
for i in range(2):
    m = down(poly(blank(200, 200), star(200, 200, 9, 34, 92, 70 + i)))
    put(f"core_{i}", np.ones_like(m), cv2.GaussianBlur(m, (0, 0), 1.2))


def brush_line(w, h, seed, dry=0.55, taper=(0.12, 0.75)):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32); u = x / w; v = (y - h / 2) / (h / 2)
    prof = np.clip(u / taper[0], 0, 1) ** 0.7 * np.clip((1 - u) / taper[1], 0, 1) ** 0.8
    wob = (noise(w, 1, w / 7, seed) - 0.5) * 0.22
    d = 1 - np.abs(v - wob) / np.maximum(prof * 0.92, 1e-3)
    a = np.clip(d * h * 0.35, 0, 1)
    fib = cv2.resize(np.random.default_rng(seed).random((h, 7)).astype(np.float32), (w, h), interpolation=cv2.INTER_LINEAR)
    cut = np.clip((fib - (1 - u) * 0.1 - u * dry) * 7 + 1.2, 0, 1)
    return a * np.where(u > 0.25, cut, 1)


m = brush_line(320, 36, 3); put("streak_0", np.ones_like(m), m[:, ::-1])
m = brush_line(320, 24, 9, 0.2); put("streak_1", np.ones_like(m), m[:, ::-1])


def ring(sz, r0, thick, seed, dry=0.5, gap=0.0):
    y, x = np.mgrid[0:sz, 0:sz].astype(np.float32); c = sz / 2
    r = np.hypot(x - c, y - c); a = np.arctan2(y - c, x - c)
    k = ((a / math.tau + 0.5) * 256).astype(int) % 256
    rr = np.random.default_rng(seed)
    base = np.convolve(np.tile(rr.random(256), 3), np.hanning(25) / np.hanning(25).sum(), "same")[256:512]
    t = thick * (0.45 + 1.1 * base[k])
    n = cv2.resize(rr.random((1, 90)).astype(np.float32), (sz, 1))[0]
    bristle = n[np.clip(((r - r0 + thick) / (thick * 2) * sz).astype(int), 0, sz - 1)]
    al = np.clip((t - np.abs(r - r0)) * 0.6, 0, 1)
    al *= np.clip((bristle - dry * np.abs(np.sin(a * 1.5 + 0.6))) * 6 + 1.6, 0, 1)
    if gap: al *= np.clip((np.abs(a) - gap) * 6, 0, 1)
    return al


m = cv2.GaussianBlur(ring(320, 136, 18, 5, 0.3), (0, 0), 0.9); put("ring", np.ones_like(m), m)
m = ring(256, 116, 6, 8, 0.2); put("ring_thin", np.ones_like(m), m)

# ---------------------------------------------------------------- dust and smoke
def blob(w, h, lobes, seed, base_y=0.62):
    r = np.random.default_rng(seed); m = blank(w, h); sh = blank(w, h); hi = blank(w, h)
    for i in range(lobes):
        a = i / lobes * math.tau + r.uniform(-0.3, 0.3)
        rad = r.uniform(0.17, 0.27) * h
        cx = w / 2 + math.cos(a) * w * 0.23; cy = h * 0.54 + math.sin(a) * h * 0.18
        c = (int(cx * SS), int(cy * SS))
        cv2.circle(m, c, int(rad * SS), 1.0, -1)
    cv2.circle(m, (w * SS // 2, int(h * 0.54 * SS)), int(h * 0.25 * SS), 1.0, -1)
    # cel shadow: the fill minus itself shifted up-left, cut by angular facets
    M = np.float32([[1, 0, -w * 0.07 * SS], [0, 1, -h * 0.13 * SS]])
    lit = cv2.warpAffine(m, M, (m.shape[1], m.shape[0]))
    sh = ((m > 0.5) & (lit < 0.5)).astype(np.float32)
    return m, sh


for i in range(4):
    m, sh = blob(144, 120, 6 + i % 2, 100 + i)
    # no contour here: the game draws an ink pass behind all puffs first, so a trail reads as one shape
    a = cv2.GaussianBlur(down(m), (0, 0), 1.5); tone_ = cv2.GaussianBlur(down(sh), (0, 0), 1.2)
    put(f"puff_{i}", 1 - 0.27 * tone_, a)
for i in range(2):  # low sideways skid dust
    m, sh = blob(220, 84, 8, 140 + i)
    tail = poly(blank(220, 84), [(10, 62), (70, 40), (120, 64)])
    put(f"skid_{i}", 1 - 0.27 * cv2.GaussianBlur(down(sh), (0, 0), 1.2), cv2.GaussianBlur(down(np.maximum(m, tail)), (0, 0), 1.4))


def wisp(w, h, seed):
    r = np.random.default_rng(seed); m = blank(w, h); n = 60
    ph = r.uniform(0, 6); amp = r.uniform(0.2, 0.3) * w
    L, R = [], []
    for i in range(n):
        u = i / (n - 1); y = h * (0.96 - 0.9 * u)
        x = w / 2 + math.sin(ph + u * 5.6) * amp * (0.25 + u)
        dx = math.cos(ph + u * 5.6) * amp * 5.6 / h
        t = w * 0.10 * math.sin(u * math.pi) ** 0.9 * (1.25 - 0.8 * u) + 0.25
        L.append((x - t, y - dx * t)); R.append((x + t, y + dx * t))
    return poly(m, L + R[::-1])


for i in range(3):
    m = down(wisp(72, 128, 160 + i)); put(f"wisp_{i}", np.ones_like(m), m)

# ---------------------------------------------------------------- small debris
for i, pts in enumerate([[(8, 30), (18, 8), (38, 12), (42, 32), (24, 42)], [(6, 26), (28, 6), (44, 26), (22, 40)],
                         [(10, 14), (34, 8), (40, 30), (16, 40)]]):
    ink(f"chip_{i}", poly(blank(48, 48), pts), poly(blank(48, 48), [pts[0], pts[-1], pts[-2], (24, 26)]), outline=1.6, shade_v=0.5)


def leafshape(w, h, notch, bend=0.0):
    pts = []
    for i in range(24):
        u = i / 23; x = w * (0.1 + 0.8 * u); t = math.sin(u ** 0.8 * math.pi) * h * 0.34
        pts.append((x, h / 2 + bend * math.sin(u * math.pi) * h - t))
    if notch: pts.append((w * 0.8, h * 0.5))
    for i in reversed(range(24)):
        u = i / 23; x = w * (0.1 + 0.8 * u); t = math.sin(u ** 0.8 * math.pi) * h * 0.34
        pts.append((x, h / 2 + bend * math.sin(u * math.pi) * h + t))
    return pts


for i in range(3):
    f = poly(blank(48, 40), leafshape(48, 40, True, -0.08 + 0.1 * i))
    sh = poly(blank(48, 40), [(4, 22 + i), (44, 20), (44, 40), (4, 40)])
    ink(f"petal_{i}", f, sh, outline=0, shade_v=0.86)
for i in range(2):
    f = poly(blank(56, 32), leafshape(56, 32, False, 0.1 - 0.2 * i))
    ink(f"leaf_{i}", f, poly(blank(56, 32), [(2, 16), (54, 16), (54, 32), (2, 32)]), outline=0, shade_v=0.74)

# ---------------------------------------------------------------- light
def radial(sz, p, core=0.0):
    y, x = np.mgrid[0:sz, 0:sz].astype(np.float32); r = np.hypot(x - sz / 2 + .5, y - sz / 2 + .5) / (sz / 2)
    return np.clip(np.clip(1 - r, 0, 1) ** p + (r < core), 0, 1)


m = radial(192, 2.0); put("glow", np.ones_like(m), m)
m = radial(48, 1.6, 0.22); put("spark_dot", np.ones_like(m), m)
m = blank(128, 128)
for a in range(4):
    c, s = math.cos(a * math.pi / 2), math.sin(a * math.pi / 2)
    poly(m, [(64 + c * 60, 64 + s * 60), (64 - s * 6, 64 + c * 6), (64 + s * 6, 64 - c * 6)])
m = np.clip(down(m) + radial(128, 5) * 0.8, 0, 1); put("glint", np.ones_like(m), m)
y, x = np.mgrid[0:384, 0:192].astype(np.float32)
u = (x / 192 - 0.5) / (0.18 + 0.30 * y / 384)
m = np.clip(1 - np.abs(u), 0, 1) ** 1.3 * np.clip(1 - y / 384, 0, 1) ** 1.1 * np.clip(y / 40, 0, 1)
m *= 0.72 + 0.28 * noise(192, 1, 14, 77); put("shaft", np.ones_like(m), m)
m = fbm(384, 128, 70, 300, 4); y, x = np.mgrid[0:128, 0:384].astype(np.float32)
m = np.clip((m - 0.36) * 2.6, 0, 1) * np.sin(x / 384 * math.pi) ** 1.2 * np.sin(y / 128 * math.pi) ** 1.5
put("mist", np.ones_like(m), m)

# ---------------------------------------------------------------- ground
def crack(w, h, seed, arms):
    r = np.random.default_rng(seed); m = blank(w, h)
    for i in range(arms):
        a = i / arms * math.tau + r.uniform(-0.25, 0.25)
        x, y = w / 2, h / 2; L = r.uniform(0.6, 1.0); n = 6; t = 6.5
        for k in range(n):
            a2 = a + r.uniform(-0.55, 0.55)
            nx = x + math.cos(a2) * w * 0.075 * L; ny = y + math.sin(a2) * h * 0.075 * L
            px, py = -math.sin(a2) * t, math.cos(a2) * t * 0.6; t2 = t * 0.66
            poly(m, [(x + px, y + py), (nx + px * .66, ny + py * .66), (nx - px * .66, ny - py * .66), (x - px, y - py)])
            if k in (1, 3):
                b = a2 + r.choice([-0.9, 0.9])
                poly(m, [(x + px * .6, y + py * .6), (x + math.cos(b) * w * 0.07, y + math.sin(b) * h * 0.07), (x - px * .6, y - py * .6)])
            x, y, t = nx, ny, t2
    poly(m, star(w, h, 9, h * 0.07, h * 0.16, seed + 5, w / h * 0.8))
    return m


for i in range(2):
    m = crack(460, 130, 400 + i, 11); lip = np.roll(m, 3 * SS, 0)
    a = np.maximum(down(m), down(lip) * 0.55); put(f"crack_{i}", np.clip(down(lip) - down(m), 0, 1), a)

# ---------------------------------------------------------------- shield, respawn stand, markers
y, x = np.mgrid[0:320, 0:320].astype(np.float32); r = np.hypot(x - 160, y - 160) / 150
body = np.clip((1 - r) * 60, 0, 1) * (0.10 + 0.55 * np.clip(r, 0, 1) ** 4)
hatch = np.clip(np.sin((x * 0.8 + y) * 0.16) * 3 - 2.0, 0, 1) * np.clip((r - 0.45) * 2, 0, 1) * np.clip((1 - r) * 40, 0, 1)
arc = ring(320, 140, 11, 21, 0.35)
put("shield", np.clip(0.75 + arc + hatch, 0, 1), np.clip(body + arc + hatch * 0.35, 0, 1))
m = blank(320, 110); sh = blank(320, 110)
cv2.ellipse(m, (160 * SS, 40 * SS), (150 * SS, 26 * SS), 0, 0, 360, 1.0, -1)
poly(m, [(10, 40), (310, 40), (270, 74), (210, 98), (110, 98), (50, 74)])
poly(sh, [(10, 42), (90, 62), (160, 67), (230, 62), (310, 42), (270, 74), (210, 98), (110, 98), (50, 74)])
hi = blank(320, 110); cv2.ellipse(hi, (160 * SS, 38 * SS), (112 * SS, 16 * SS), 0, 0, 360, 1.0, 5 * SS)
lum_sh = np.maximum(sh, hi); ink("stand", m, lum_sh, outline=2.6, shade_v=0.42)
ink("marker", poly(blank(64, 48), [(6, 8), (32, 18), (58, 8), (32, 42)]), poly(blank(64, 48), [(32, 18), (58, 8), (32, 42)]), outline=2.4, shade_v=0.72)
ink("pointer", poly(blank(72, 72), [(66, 36), (14, 8), (26, 36), (14, 64)]), poly(blank(72, 72), [(66, 36), (26, 36), (14, 64)]), outline=2.6, shade_v=0.72)
y, x = np.mgrid[0:176, 0:176].astype(np.float32); r = np.hypot(x - 88, y - 88)
put("bubble", np.clip(1 - np.abs(r - 76) / 4 + 0.6, 0, 1) * (np.abs(r - 76) < 5.5), np.clip((84 - r) * 1.0, 0, 1) * np.clip((r - 68) * 0.8, 0, 1))
m = np.clip((74 - r), 0, 1); put("bubble_fill", np.ones_like(m), m)
put("shadow", np.zeros((96, 256), np.float32),
    np.clip(1.25 - np.hypot((np.mgrid[0:96, 0:256][1] - 128) / 122, (np.mgrid[0:96, 0:256][0] - 48) / 44) * 1.25, 0, 1).astype(np.float32) ** 0.8)

# ---------------------------------------------------------------- hand-cut numerals for damage popups
DIG = {"0": [[(18, 14), (44, 12), (48, 40), (44, 72), (18, 74), (13, 42), (18, 14)]],
       "1": [[(18, 24), (34, 12), (32, 76)]], "2": [[(14, 24), (28, 12), (46, 18), (44, 36), (16, 74)], [(14, 73), (50, 71)]],
       "3": [[(14, 14), (46, 14), (28, 38), (46, 50), (42, 68), (26, 76), (12, 68)]],
       "4": [[(32, 12), (12, 54), (52, 52)], [(40, 34), (37, 78)]], "5": [[(48, 13), (20, 14), (17, 40), (38, 38), (48, 54), (38, 72), (14, 74)]],
       "6": [[(42, 11), (20, 32), (13, 58), (26, 76), (44, 70), (46, 50), (30, 44), (16, 54)]], "7": [[(12, 15), (50, 13), (26, 77)]],
       "8": [[(30, 42), (16, 28), (22, 13), (42, 13), (46, 26), (30, 42), (13, 58), (20, 75), (42, 75), (49, 58), (30, 42)]],
       "9": [[(46, 34), (32, 46), (16, 38), (16, 20), (32, 11), (46, 18), (46, 40), (30, 77)]],
       "dot": [[(15, 72), (21, 72)]], "pct": [[(48, 14), (14, 74)], [(14, 16), (22, 16), (21, 28), (13, 27), (14, 16)], [(41, 60), (50, 60), (49, 73), (40, 72), (41, 60)]]}
for k, strokes in DIG.items():
    w = 34 if k == "dot" else 62; m = blank(w, 88)
    for s in strokes:
        th = 6 if k == "pct" else 12
        cv2.polylines(m, [np.round(np.array(s) * SS).astype(np.int32)], False, 1.0, th * SS, cv2.LINE_8)
    sh = np.zeros_like(m); sh[int(48 * SS):, :] = 1.0
    ink("d_" + k, m, sh, outline=3.4, shade_v=0.86)

# ---------------------------------------------------------------- pack: simple shelves, 4 px gutters
W = 2048; x = y = 4; shelf = 0; meta = {}; canvas = np.zeros((2048, W, 4), np.uint8)
for name, img in sorted(items.items(), key=lambda t: -t[1].shape[0]):
    h, w = img.shape[:2]
    if x + w + 4 > W: x = 4; y += shelf + 4; shelf = 0
    canvas[y:y + h, x:x + w] = img; meta[name] = [x, y, w, h]; x += w + 4; shelf = max(shelf, h)
H = (y + shelf + 4 + 63) // 64 * 64; canvas = canvas[:H]
os.makedirs(OUT, exist_ok=True)
cv2.imwrite(os.path.join(OUT, "fx.png"), canvas)
json.dump({"size": [W, H], "regions": meta}, open(os.path.join(OUT, "fx.json"), "w"), separators=(",", ":"), sort_keys=True)

# smear ribbon: dry-brush strokes along U, fading to the tail (left). Tiles nowhere, drawn on a strip mesh.
tw, th = 512, 128; fib = np.random.default_rng(9).random((44, 9)).astype(np.float32)
fib = cv2.resize(fib, (tw, th), interpolation=cv2.INTER_CUBIC); uu = np.linspace(0, 1, tw, dtype=np.float32)[None, :]; vv = np.abs(np.linspace(-1, 1, th, dtype=np.float32))[:, None]
a = np.clip((fib - (1 - uu) * 0.95) * 5 + 0.9, 0, 1) * np.clip((1 - vv) * 14, 0, 1) * np.clip(uu * 3, 0, 1) * np.clip((1 - uu) * 26, 0, 1)
lum = 0.72 + 0.28 * (vv < 0.5) * np.ones_like(uu)
t = np.dstack([lum, lum, lum, a]); cv2.imwrite(os.path.join(OUT, "smear.png"), (np.clip(t, 0, 1) * 255).astype(np.uint8))

bg = np.full((H, W, 3), (120, 90, 80), np.uint8); al = canvas[:, :, 3:] / 255.0
cv2.imwrite(os.path.join(os.path.dirname(__file__), "..", "..", "..", "shots", "view", "_fx_atlas.png"), (bg * (1 - al) + canvas[:, :, :3] * al).astype(np.uint8))
print("atlas", W, H, len(items), "regions")
