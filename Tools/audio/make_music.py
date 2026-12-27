"""Composes and renders every music track into Source/Audio/Music. Usage: python make_music.py [track ...]

Notation: melodies are "degree:length" tokens in a pentatonic scale, one string per bar, length in subdivisions.
Suffixes: ~ wide vibrato, / scoop, \\ fall, t trill, ' accent. "." is a rest. Drum bars use one character per subdivision.
Each track is written for its loop: reverb and decays past the end are folded onto the start.
"""
import sys
import re
import pathlib
from concurrent.futures import ProcessPoolExecutor
from dsp import *
from instruments import *

OUT = pathlib.Path(__file__).resolve().parents[2] / "Source/Audio/Music"
MINOR, MAJOR, SOL = [0, 3, 5, 7, 10], [0, 2, 4, 7, 9], [0, 2, 5, 7, 9]      # gyemyeon-like, bright, pyeongjo-like
TAIL = 6.0
# bus: (gain dB, pan, reverb send, low cut, eq list, compressor threshold or None)
BUS = {
    "buk": (-7.5, 0, .16, 38, [(300, -2, 1), (1800, 3, .8)], None), "janggu": (-5, None, .18, 70, [(2600, 3, .8)], -20), "kkw": (-17.5, .35, .22, 400, [(3200, -3, 1)], None),
    "jing": (-13, -.2, .35, 60, [], None), "wood": (-12, -.4, .30, 200, [], None), "boom": (-10.5, 0, .25, 28, [], None), "riser": (-17, 0, .3, 200, [], None),
    "kick": (-9.5, 0, .03, 34, [(280, -3, 1), (3500, 5, .8)], None), "snare": (-10, .05, .16, 120, [(5000, 2, .7)], None), "hat": (-14, .3, .07, 4000, [], None),
    "bass": (-12.5, 0, .02, 36, [(220, -1.5, 1), (900, 4, .8)], -20), "pad": (-14, 0, .35, 140, [(450, -2, .8), (2500, 3, .7)], None),
    "gay": (-6, None, .22, 110, [(2500, 4, .8)], -20), "gay2": (-9.5, None, .25, 160, [(3000, 4, .8)], -20),
    "flute": (-10, .08, .34, 220, [(3000, 4, .9)], -20), "bow": (-12, -.25, .28, 170, [(3000, 3, 1)], -20), "low": (-14, .2, .2, 80, [], -20), "reed": (-13.5, .22, .30, 250, [], -20),
}


class Song:
    def __init__(s, name, bpm, sub, beats, bars, root, scale, ir, seed):
        s.name, s.sub, s.bars, s.root, s.scale = name, sub, bars, root, scale
        s.st = 60 / bpm / (sub / beats); s.bar = s.st * sub; s.n = ns(s.bar * bars); s.r = np.random.default_rng(seed); s.seed = seed
        s.ir = make_ir(np.random.default_rng(seed + 1), **ir); s.buf = {}; s.lines = {}; s.kicks = []; s.cnt = 0; s.dyn = [(0, 0.0)]

    def t(s, bar, step=0.0): return bar * s.bar + step * s.st

    def put(s, stem, bus, x, at, vel=1.0, pan=None, human=.004):
        k = (stem, bus)
        if k not in s.buf: s.buf[k] = np.zeros((s.n + ns(TAIL), 2), np.float32)
        b = s.buf[k]; p = pan if pan is not None else (BUS[bus][1] or 0); i = ns(max(0, at + s.r.normal(0, human / 2) if human else at)) % s.n
        if x.ndim == 1: x = pan2(x, p)
        m = min(len(x), len(b) - i); b[i:i + m] += (x[:m] * vel).astype(np.float32)

    def note(s, d, octave=0):
        o, k = divmod(d, len(s.scale)); return s.root + 12 * (o + octave) + s.scale[k]

    # -------- percussion. one char per subdivision, `v` scales the whole bar
    def drums(s, bar, pat, v=1.0, stem="base"):
        for i, c in enumerate(pat.replace(" ", "")):
            if c == ".": continue
            s.cnt += 1; k = s.cnt % 4; a = v * (1.0 if i == 0 else .88 if i % (s.sub // 4 if s.sub != 10 else 5) == 0 else .76) * s.r.uniform(.9, 1.06); T = s.t(bar, i)
            P = lambda b, x, g, p=None, d=0.0: s.put(stem, b, x, T + d, a * g, p)
            if c in "DG": P("janggu", gung(k), 1.0, -.28)
            if c in "DT": P("janggu", deok(k), .62, .30)
            if c == "t": P("janggu", deok(k, 0), .26, .30)
            if c == "g": P("janggu", gung(k, 0), .45, -.28)
            if c == "k": P("janggu", deok(k, 0), .3, .30, -.045); P("janggu", deok(k), .62, .30)
            if c == "r":
                for q in range(2): P("janggu", deok((k + q) % 4, 0), .30 + .1 * q, .30, q * s.st / 2)
            if c == "B": P("buk", buk(k), 1.0)
            if c == "b": P("buk", buk(k), .55)
            if c == "x": P("wood", rim(k), .8)
            if c == "K": P("kick", kick(k), 1.0); s.kicks.append(T)
            if c == "S": P("snare", snare(k), 1.0)
            if c == "s": P("snare", snare(k), .32)
            if c == "C": P("snare", clap(k), .8)
            if c == "h": P("hat", hat(k), .7)
            if c == "H": P("hat", hat(k, 1), .8)
            if c == "z": P("hat", shaker(k), .9, -.35)
            if c == "Q": P("kkw", kkw(k), 1.0)
            if c == "q": P("kkw", kkw(k, 1), .7)
            if c == "J": P("jing", jing(k), 1.0)
            if c == "M": P("wood", moktak(k), 1.0)
            if c == "m": P("wood", moktak(k, 470), .6)
            if c == "O": P("boom", boom(k), 1.0)

    def loop(s, bars, pats, v=1.0, stem="base", ramp=None):
        """pats: list of pattern cells cycled bar by bar. A cell may hold several layers split by '|'"""
        bars = list(bars)
        for i, b in enumerate(bars):
            g = v if ramp is None else v * (ramp + (1 - ramp) * i / max(1, len(bars) - 1))
            for lay in pats[i % len(pats)].split("|"): s.drums(b, lay, g, stem)

    def fill(s, bar, start=0, stem="base", v=1.0):
        n = s.sub - start
        for i in range(n):
            g = v * (.35 + .65 * i / n); T = s.t(bar, start + i); s.cnt += 1; k = s.cnt % 4
            s.put(stem, "janggu", deok(k), T, .55 * g, .3); s.put(stem, "janggu", deok((k + 1) % 4, 0), T + s.st / 2, .4 * g, .3)
            if i % 2 == 0 or i > n - 4: s.put(stem, "buk", buk(k), T, .75 * g)

    def rise(s, bar, bars=1, v=1.0, stem="base"):
        x = riser(s.bar * bars, bar); s.put(stem, "riser", x, s.t(bar), v, human=0)

    # -------- pitched parts
    def mel(s, bar, bars_, inst="flute", octave=1, v=.8, stem="base", shift=0):
        for bi, txt in enumerate(bars_ if isinstance(bars_, list) else bars_.split("|")):
            p = 0.0
            for tok in txt.split():
                m = re.match(r"^(\.|-?\d+):([\d.]+)(.*)$", tok); L = float(m[2])
                if m[1] != ".":
                    acc = 1.12 if "'" in m[3] else 1.0
                    s.lines.setdefault((stem, inst), []).append((s.t(bar + bi, p) + s.r.uniform(0, .006), L * s.st * (.93 if L > 1 else .85), s.note(int(m[1]) + shift, octave), min(1, v * acc * s.r.uniform(.93, 1.03) * (1.05 if p == 0 else 1)), m[3]))
                p += L
            assert abs(p - s.sub) < 1e-6, f"{s.name} bar {bar + bi}: '{txt}' has {p} of {s.sub}"

    def gay(s, bars, pats, octave=0, v=.8, stem="base", bus="gay", bright=.6, roots=None, buzz=0.0):
        """plucked ostinato: tokens per subdivision, '.' rests, optional ornament suffix v/s/f, '+' adds the octave below"""
        for i, b in enumerate(bars):
            pat = pats[i % len(pats)].split(); assert len(pat) == s.sub, (s.name, pat, len(pat))
            tr = roots[i % len(roots)] if roots else 0
            for j, tok in enumerate(pat):
                if tok == ".": continue
                m = re.match(r"^(-?\d+)([vsf]?)(\+?)$", tok); mi = s.note(int(m[1]), octave) + tr; s.cnt += 1
                nxt = next((q for q in range(j + 1, len(pat)) if pat[q] != "."), len(pat)) - j
                d = round(min(2.2, max(.45, nxt * s.st * 2.2)), 1); a = v * (1 if j == 0 else .78 + .12 * (j % 3 == 0)) * s.r.uniform(.88, 1.05)
                s.put(stem, bus, pluck(mi, s.cnt % 3, m[2], d, bright, buzz), s.t(b, j), a, float(np.clip((mi - 62) / 26, -.5, .5)))
                if m[3]: s.put(stem, bus, pluck(mi - 12, s.cnt % 3, "", d, bright, buzz), s.t(b, j) + .012, a * .8, -.3)

    def bassline(s, bars, roots, pat, v=.85, stem="base", growl=.5):
        """pat: per subdivision r = root, o = octave, f = fifth, - = hold, . = rest"""
        p = pat.replace(" ", ""); assert len(p) == s.sub, (s.name, p)
        for i, b in enumerate(bars):
            for j, c in enumerate(p):
                if c in "-.": continue
                e = j + 1
                while e < len(p) and p[e] == "-": e += 1
                m = s.root - 24 + roots[i % len(roots)] + {"r": 0, "o": 12, "f": 7}[c]
                if m < 28: m += 12
                s.put(stem, "bass", bass(m, round((e - j) * s.st * .92, 3), 0, growl), s.t(b, j), v * s.r.uniform(.93, 1.03), human=.001)

    def pads(s, bars, roots, each=1, tones=(0, 7, 12), v=.8, stem="base", dark=1.0):
        bars = list(bars)
        for i in range(0, len(bars), each):
            s.put(stem, "pad", pad([s.root + roots[(i // each) % len(roots)] + q for q in tones], s.bar * each, i % 7, dark), s.t(bars[i]), v, human=0)

    # -------- mixdown
    def render(s, target=-16.0):
        N, T = s.n, ns(TAIL)
        for (stem, inst), nts in s.lines.items(): s.put(stem, inst, line(nts, s.bar * s.bars + 2, inst, s.seed), 0, 1, human=0)
        t = np.arange(N) / SR; duck = np.ones(N)
        for k in s.kicks:
            i = ns(k); m = min(ns(.24), N - i); duck[i:i + m] = np.minimum(duck[i:i + m], 1 - .5 * np.exp(-np.arange(m) / SR / .075))
        out = {}
        pre = ns(3.0); mid = slice(pre, pre + N); wrap = lambda x: np.concatenate([x[-pre:], x, x[:ns(.2)]])   # process with real pre-roll and look-ahead, then cut them off
        for (stem, bus), b in s.buf.items():
            g, _, send, cut, eq, th = BUS[bus]
            x = b[:N].astype(float); x[:T] += b[N:N + T]; x = wrap(x); x = hp(x, cut)
            for f, ga, q in eq: x = peak_eq(x, f, ga, q)
            if th is not None: x = comp(x / (np.sqrt(np.mean(x ** 2)) + 1e-9) * .1 * 1.0, th, 2.5, .008, .15) * (np.sqrt(np.mean(x ** 2)) * 10)
            x = x[mid] * db(g)
            if bus in ("bass", "pad", "low"): x *= duck[:, None]
            o = out.setdefault(stem, [np.zeros((N, 2)), np.zeros((N, 2))]); o[0] += x; o[1] += x * send
        stems = {}
        for stem, (dry, wet) in out.items():
            c = conv(np.concatenate([hp(wet, 160)[-len(s.ir):], hp(wet, 160)]), s.ir)[len(s.ir):len(s.ir) + N]   # circular reverb
            x = wrap(dry + c); m, d = x.mean(1), (x[:, 0] - x[:, 1]) / 2; d = hp(d, 130, 1) * 1.15; x = np.stack([m + d, m - d], 1)
            lev = np.sqrt(np.mean(x ** 2)); x = comp(x / lev * .12, -17, 1.8, .025, .2) * lev / .12
            stems[stem] = shelf(shelf(x[mid], 6000, 3.5), 90, -1.5, False)
        if len(s.dyn) > 1:                                                                          # section levels, so the piece breathes and the last section lifts
            e = np.zeros(N)
            for b0, v in s.dyn: e[ns(s.t(b0)):] = v
            e = uniform_filter1d(e, ns(.25), mode="wrap"); stems["base"] = stems["base"] * db(e)[:, None]
        g = db(target - lufs(stems["base"])); stems = {k: v * g for k, v in stems.items()}
        if "int" in stems:                                                                          # full mix lands about 2 LU above the base
            for _ in range(4):
                stems["int"] *= db(np.clip((target + 2.0 - lufs(stems["base"] + stems["int"])) * 1.6, -6, 6))
        both = wrap(sum(stems.values())); base = wrap(stems["base"])                                # one limiter curve for both stems, so base and full are both safe
        up = lambda x: np.abs(signal.resample_poly(x, 2, 1, axis=0)).max(1)[:len(x) * 2].reshape(-1, 2).max(1)
        gn = lim_gain(np.maximum(np.maximum(up(both), up(base)), up(wrap(stems["int"])) if "int" in stems else 0), db(-2.6))[mid, None]
        for k, x in stems.items(): write_ogg(OUT / (s.name + ("" if k == "base" else "_intensity") + ".ogg"), x * gn, 4.0 if k == "base" else 3.0)
        import soundfile
        for k, x in stems.items():                                                                  # does the encoder keep the loop edges?
            y = soundfile.read(str(OUT / (s.name + ("" if k == "base" else "_intensity") + ".ogg")))[0]; e = y[:N] - (x * gn)[:len(y)]; q = lambda z: 20 * np.log10(np.sqrt(np.mean(z ** 2)) + 1e-9)
            print(f"  {s.name} {k}: length error {len(y) - N} samples, codec error first 5 ms {q(e[:220]):.0f} dB, last 5 ms {q(e[-220:]):.0f} dB, whole file {q(e):.0f} dB")
        print(f"{s.name}: {N / SR:.2f}s, limiter max {20 * np.log10(gn.min()):.1f} dB, mean {20 * np.log10(gn).mean():.2f} dB", flush=True)


# ================================================================ dojo: jajinmori 12/8, D minor pentatonic, 48 bars
def dojo():
    s = Song("dojo", 132, 12, 4, 48, 50, MINOR, dict(rt60=1.3, bright=5200, pre=.014), 100)
    J = ["D..k..G.TG.t", "D..T.tG.TG..", "D..k..G.TG.t", "D.tT.tG.TGTt"]
    A = ["5:3 4:2 3:1 3:6~", "2:3 3:2 4:1 3:6~", "5:2 5:1 6:3' 5:2 4:1 3:3", "4:2 3:1 2:2 1:1 0:6~"]
    A2 = ["5:3 4:2 3:1 3:6~", "6:3' 7:2 6:1 5:6~", "8:3' 7:2 6:1 5:3 4:3", "3:2 4:1 5:9~\\"]
    B = ["3:6/ 5:6", "6:9~ 5:3", "4:3 5:2 4:1 3:6~", "2:3 3:3 2:6~\\", "3:6/ 5:6", "7:9~ 8:3", "7:2 6:1 5:3 6:2 5:1 4:3", "5:12~"]
    O = ["0+ . 3 5 . 3 4 . 3 2 . 3", "0+ . 3 5 . 3 6s . 5 4 . 3", "0+ . 2 4 . 2 3 . 2 1 . 2", "0+ . 3 5 . 6 5 4 3 2 1 2"]
    rA, rB = [0, 0, -2, 0], [3, 3, 5, 0, 3, 3, 5, 7]
    s.loop([0, 8, 16, 24, 32, 40], ["J...........|O..........."], .9)
    # intro
    s.loop(range(0, 4), ["D.....G....."], .8); s.loop(range(2, 4), ["x..x..x..x.x"], .5); s.gay(range(0, 4), O, 0, .75); s.pads(range(0, 4), [0], 4, v=.8); s.fill(3, 6)
    # A
    s.loop(range(4, 16), J, .85); s.loop(range(4, 16), ["B.....b..b..", "B.....b....."], .9); s.gay(range(4, 16), O, 0, .7)
    s.mel(4, A); s.mel(8, A2, v=.85); s.mel(12, [".:12", "9:2' 8:1 7:3 6:2 5:1 4:3", ".:12", "5:2 4:1 3:3 2:2 1:1 0:3"], v=.7)
    s.bassline(range(4, 16), rA, "r-.r-.r-.f-.", .85); s.pads(range(4, 16), rA, 2, v=.6)
    s.loop(range(4, 8), ["z..z..z..z.z"], .7); s.loop(range(8, 16), ["K.....K.....|......S.....|z.zz.zz.zz.z"], .75)
    s.gay([12, 14], ["5+ . 8 7s . 5 6 . 5 4 . 3v"], 1, .95); s.fill(15, 6); s.rise(15)
    # B: wider, bowed answer underneath
    s.loop(range(16, 24), ["D..T..G..T..", "D..T.tG.TG.t"], .85); s.loop(range(16, 24), ["B..b..B.....|K.....K.....|......S.....|h.hh.hh.hh.h"], .85)
    s.mel(16, B, v=.92); s.mel(16, ["0:12", "1:12", "2:12", "0:12", "1:12", "1:12", "2:12", "3:12"], "low", 0, .8)
    s.bassline(range(16, 24), rB, "r--r-rr--f-o", .85); s.pads(range(16, 24), rB, 1, (0, 7, 12, 19), .8); s.gay(range(16, 24), ["0+ . . 5 . . 7 . . 5 . ."], 0, .6); s.fill(23, 3); s.rise(22, 2)
    # break: drums speak, plucked call and answer
    s.loop(range(24, 28), ["D..k..G.TG.t", "D.tT.tG.TGTr"], 1.0); s.loop(range(24, 28), ["B..x..b.xb.x"], .9)
    s.loop(range(28, 32), ["D...........", "D.....G....."], .7); s.gay(range(28, 32), ["5+ . . 8s . 7 5 . . 3v . .", ". . . 3 . 4 5 . . 7v . ."], 1, .9)
    s.pads(range(24, 32), [0, -2], 4, v=.8); s.mel(28, ["10:12~/", "9:6 8:6~", "7:6 6:3 5:3", "5:12~\\"], v=.55, octave=0); s.fill(31, 0); s.rise(30, 2)
    # A again, full, then climax with the theme an octave up in answer
    s.loop(range(32, 48), J, .95); s.loop(range(32, 48), ["B..b..B..b..", "B..b..B..bb."], .95); s.loop(range(32, 48), ["K..K..K..K..|...S.....S..|h.hh.hh.hH.h"], .85)
    s.gay(range(32, 48), O, 0, .7); s.mel(32, A, v=.9); s.mel(36, A2, v=.95); s.mel(40, B, v=1.0)
    s.bassline(range(32, 40), rA, "r-rr-rr-rf-o", .9, growl=.7); s.bassline(range(40, 48), rB, "r-rr-rr-rf-o", .9, growl=.7)
    s.pads(range(32, 40), rA, 2, v=.7); s.pads(range(40, 48), rB, 1, (0, 7, 12, 19), .9); s.fill(39, 6); s.fill(47, 3)
    # intensity stem
    I = "int"
    s.loop(range(0, 48), ["Q..q.qQ.qq.q", "Q..q.qQqq.qq"], .8, I); s.loop(range(0, 48), ["K..K..K..K..|z.zz.zz.zz.z", "K..K..K..KK.|z.zz.zz.zzzz"], .8, I)
    s.bassline(range(0, 4), rA, "r.rr.rr.ro.r", .8, I, .9); s.bassline(range(4, 16), rA, "r.rr.rr.ro.r", .8, I, .9); s.bassline(range(24, 32), [0, -2], "r.rr.rr.ro.r", .8, I, .9)
    s.mel(4, ["0:3 0:3 2:3 3:3", "0:3 0:3 4:3 3:3", "-1:3 -1:3 2:3 1:3", "0:3 0:3 3:3 5:3"] * 3, "bow", 1, .75, I)
    s.mel(16, ["8:12~/", "8:6 6:6", "7:9 6:3", "5:12~", "8:12~/", "9:6 10:6~", "9:3 8:3 7:3 6:3", "8:12~"], "reed", 0, .8, I)
    s.mel(32, ["0:3 0:3 2:3 3:3", "0:3 0:3 4:3 3:3", "-1:3 -1:3 2:3 1:3", "0:3 0:3 3:3 5:3"] * 2, "bow", 1, .8, I); s.mel(40, B, "reed", 1, .85, I)
    for b in (7, 15, 23, 31, 39, 47): s.fill(b, 6, I, .8)
    return s


# ================================================================ rooftop: hwimori 4/4 with electronics, E minor pentatonic, 48 bars
def rooftop():
    s = Song("rooftop", 142, 16, 4, 48, 52, MINOR, dict(rt60=.9, bright=7000, pre=.02, er_gain=.9), 200)
    H = ["D...T..TG..TG...", "D..tT..TG.tTG.T."]
    R1 = ["0+ . 0 3 . 0 4 . 5 . 4 3 . 2 3 .", "0+ . 0 3 . 0 4 . 6s . 5 4 . 3 2 ."]; R2 = ["0+ . . 3 . . 4 . 5 . . 7 . . 6 .", "0+ . . 3 . . 4 . 3 . . 2 . . 1 ."]
    A = ["5:4' 7:2 6:2 5:6~ 4:2", "3:4 4:2 5:2 3:8~", "5:4' 7:2 8:2 7:6~ 6:2", "5:3 6:3 4:2 5:8~\\"]
    A2 = ["8:6'~ 7:2 6:4 5:4", "6:3 5:3 4:2 3:8~", "2:4 3:4 4:4 5:4", "7:3 6:3 5:10~"]
    B = ["10:8'/~ 9:4 8:4", "9:6 8:2 7:8~", "8:6 7:2 6:4 5:4", "6:4 7:4 5:8~", "10:8'/~ 11:4 12:4", "10:6 9:2 8:8~", "7:4 8:4 9:4 7:4", "10:16~"]
    r1, rB = [0, 0, -4, -2], [-4, -2, 0, 0, -4, -2, 3, -2]
    D1 = "K.....K.K......."; D2 = "K..K..K...K.K..."; BK = "....S.......S..."; HH = "h.hhh.hHh.hhh.hH"
    s.loop([0, 8, 16, 28, 40], ["O...............|J..............."], .9)
    s.gay(range(0, 8), R1, 0, .85, buzz=.15); s.loop(range(0, 4), ["x..x..x...x.x..."], .5); s.loop(range(4, 8), [D1 + "|" + HH], .8); s.bassline(range(4, 8), [0], "r---------------", .7); s.fill(7, 8); s.rise(6, 2)
    s.loop(range(8, 16), [D1 + "|" + BK + "|" + HH, D2 + "|" + BK + "|" + HH], .85); s.loop(range(8, 16), H, .7); s.gay(range(8, 16), R1, 0, .7, buzz=.15)
    s.mel(8, A, "bow", 1, .9); s.mel(12, A2, "bow", 1, .92); s.bassline(range(8, 16), r1, "r.rr..r.r.rr..o.", .9, growl=.8); s.pads(range(8, 16), r1, 1, (0, 7, 12), .7); s.fill(15, 8); s.rise(15)
    s.loop(range(16, 24), [D2 + "|" + "....C.......C..." + "|" + BK + "|" + HH], .92); s.loop(range(16, 24), ["B.....B...b.....", "B.....B...b.b.b."], .7); s.gay(range(16, 24), R2, 1, .6)
    s.mel(16, B, "flute", 0, .95); s.bassline(range(16, 24), rB, "r--r--r-r--r--o-", .9, growl=.7); s.pads(range(16, 24), rB, 1, (0, 7, 12, 19), .9); s.fill(23, 8)
    # drop to drums, then a half-time bridge
    s.loop(range(24, 28), ["D..tT..TG.tTG.T.|B.......B...b...", "D.tTr..TG.tTGrT.|B.......B..b..b."], 1.0); s.loop(range(24, 28), ["q.q.q.qqq.q.q.qq"], .4); s.bassline(range(24, 28), [0], "r-------r-----o-", .7)
    s.loop(range(28, 36), ["K...............|........S.......|z.z.z.z.z.z.z.z."], .9); s.gay(range(28, 36), ["5 . . 3 . . 4 . 5v . . . 7 . 6 .", "5 . . 3 . . 2 . 3v . . . . . . ."], 1, .85)
    s.pads(range(28, 36), [-4, -2, 0, 3], 2, (0, 7, 12, 19), 1.0); s.bassline(range(28, 36), [-4, -4, -2, -2, 0, 0, 3, -2], "r---------------", .85)
    s.mel(28, [".:16", ".:16", "10:12~/ 9:4", "8:16~", ".:16", ".:8 7:4 8:4", "9:8 10:8", "12:16~"], "flute", 0, .75); s.loop(range(34, 36), ["r.r.r.r.rrrrrrrr"], .8, ramp=.4); s.rise(34, 2); s.fill(35, 8)
    s.loop(range(36, 48), [D2 + "|" + BK + "|" + HH, "K..K..K.K.K.K..K|" + BK + "|" + HH], .95); s.loop(range(36, 48), H, .8); s.gay(range(36, 48), R1, 0, .7, buzz=.2)
    s.mel(36, A, "bow", 1, .95); s.mel(40, B, "bow", 0, .95); s.mel(40, B, "flute", 0, .85); s.bassline(range(36, 40), r1, "r.rr.rr.r.rr.ro.", .92, growl=.9); s.bassline(range(40, 48), rB, "r.rr.rr.r.rr.ro.", .92, growl=.9)
    s.pads(range(36, 40), r1, 1, v=.8); s.pads(range(40, 48), rB, 1, (0, 7, 12, 19), 1.0); s.fill(39, 8); s.fill(47, 4)
    I = "int"
    s.loop(range(0, 48), ["Q..q..q.Q..qq.q.", "Q..q..q.Q.qqq.qq"], .7, I); s.loop(range(0, 48), ["K...K...K...K...|zzzzzzzzzzzzzzzz|..H...H...H...H."], .75, I)
    s.bassline(range(0, 16), r1, "r.rrr.rrr.rrr.or", .75, I, 1.0); s.bassline(range(24, 28), [0], "r.rrr.rrr.rrr.or", .75, I, 1.0); s.bassline(range(28, 36), [-4, -4, -2, -2, 0, 0, 3, -2], "r.rrr.rrr.rrr.or", .75, I, 1.0)
    s.mel(8, ["0:2 0:2 3:2 0:2 4:2 3:2 2:2 3:2", "0:2 0:2 3:2 0:2 2:2 1:2 0:4"] * 4, "low", 0, .85, I); s.mel(16, ["5:16~", "4:16", "5:8 3:8", "5:16~", "5:16~", "4:8 5:8", "7:16", "8:16~"], "reed", 1, .7, I)
    s.mel(36, ["8:12'/ 7:4", "5:16~", "8:12'/ 10:4", "10:16~\\"], "reed", 0, .8, I); s.mel(40, ["5:8 7:8", "6:8 5:8", "5:16~", "3:8 5:8", "5:8 7:8", "6:16~", "8:8 7:8", "10:16~"], "reed", 0, .8, I)
    for b in (7, 15, 23, 35, 39, 47): s.fill(b, 8, I, .8)
    return s


# ================================================================ temple: gutgeori 12/8, slow and heavy, A minor pentatonic, 32 bars
def temple():
    s = Song("temple", 94, 12, 4, 32, 45, MINOR, dict(rt60=2.8, bright=3800, pre=.03, er_gain=.4), 300)
    G = ["D..k.tG..rrr", "G..k.tG..rrt", "D..k.tG..rrr", "G.tk.tG.TrrT"]
    A = ["5:9~/ 4:3", "3:3 2:3 3:6~", "5:6 7:3 6:3", "5:12~\\", "8:9~/ 7:3", "6:3 5:3 6:6~", "5:3 4:3 3:3 2:3", "3:12~\\"]
    B = ["10:9'~/ 9:3", "8:6 7:3 8:3", "7:9~ 6:3", "5:3 6:3 5:6~", "10:6' 11:3 12:3", "10:9~ 8:3", "9:3 8:3 7:3 5:3", "8:12~\\"]
    O = ["0+ . . 3 . . 5 . 4 3 . .", "0+ . . 2 . . 4 . 3 2 . 1", "0+ . . 3 . . 7s . 5 4 . 3", "0+ . . 3 . 2 3v . . . . ."]
    ra, rb = [0, 0, -4, -4, 0, 3, -2, 0], [-4, -4, -2, -2, 0, 0, 3, -2]
    s.loop([0, 4, 8, 12, 16, 20, 24, 28], ["J...........|O..........."], .95); s.loop(range(0, 32), ["M.....m.....", "M.....m...m."], .8)
    s.mel(0, ["0:12"] * 4, "low", 0, .8); s.pads(range(0, 4), [0], 4, v=.8); s.loop(range(0, 4), ["B...........", "B........b.."], .8); s.gay(range(2, 4), O[2:], 1, .7); s.rise(3)
    s.loop(range(4, 12), G, .8); s.loop(range(4, 12), ["B.....b.....", "B.....b..b.."], .9); s.gay(range(4, 12), O, 1, .75); s.mel(4, A, "flute", 1, .85); s.bassline(range(4, 12), ra, "r-----r--f--", .85, growl=.3); s.pads(range(4, 12), ra, 1, v=.8); s.fill(11, 6)
    s.loop(range(12, 20), G, .95); s.loop(range(12, 20), ["B..b..B..b..|K.....K.....|......S.....|z..z..z..z.z"], .9); s.gay(range(12, 20), ["0+ 3 5 7 5 3 0 3 5 7 5 3", "0+ 2 5 7 5 2 0 2 5 7 5 2"], 1, .6, roots=rb)
    s.mel(12, B, "flute", 0, 1.0); s.mel(12, ["0:12", "0:12", "4:12", "4:12", "5:12", "5:12", "6:12", "4:12"], "low", 0, .85); s.bassline(range(12, 20), rb, "r--r--r--f-o", .9, growl=.6); s.pads(range(12, 20), rb, 1, (0, 7, 12, 19), 1.0); s.fill(19, 3)
    # stillness: plucked solo over gong and wood
    s.gay(range(20, 24), ["5+ . . 8v . . . . 7 5 . .", "6s . . 5 . 4 3v . . . . .", "2 . 3 5 . . 7v . . 8 . 7", "5+ . . . . 3 5 6 7 8 9 10"], 1, 1.0, bright=.7); s.pads(range(20, 24), [0, -4], 2, v=.9); s.mel(20, ["0:12"] * 2 + ["-1:12"] * 2, "low", 0, .7); s.loop(range(20, 24), ["b.....b.....", "b.....b..b..", "b..b..b..b..", "b.bb.bBbbBBB"], .8); s.gay(range(20, 24), ["0 . 3 . 5 . 3 . 5 . 3 ."], 0, .5, bus="gay2", roots=[0, 0, -4, -4]); s.rise(23); s.fill(23, 6)
    s.loop(range(24, 32), G, 1.0); s.loop(range(24, 32), ["B..b..B.bb..|K..K..K.....|......S....s|h.hh.hh.hh.h"], .95); s.gay(range(24, 32), ["0+ 3 5 7 5 3 0 3 5 7 5 3"], 1, .6, roots=rb); s.mel(24, B, "flute", 0, 1.0); s.mel(24, B, "bow", 0, .8)
    s.bassline(range(24, 32), rb, "r-rr-rr-rf-o", .92, growl=.7); s.pads(range(24, 32), rb, 1, (0, 7, 12, 19), 1.0); s.fill(31, 6)
    I = "int"
    s.loop(range(0, 32), ["Q.....q..q.q", "Q..q..Q..qqq"], .75, I); s.loop(range(0, 32), ["K..K..K..K..|zzzzzzzzzzzz", "K..K..K..K.K|zzzzzzzzzzzz"], .8, I); s.loop(range(0, 32), ["b.bb.bb.bb.b"], .55, I)
    s.bassline(range(0, 4), [0], "rrrrrrrrrrro", .7, I, .8); s.bassline(range(4, 12), ra, "rrrrrrrrrrro", .7, I, .8); s.bassline(range(20, 24), [0, 0, -4, -4], "rrrrrrrrrrro", .7, I, .8)
    s.mel(4, ["0:3 3:3 2:3 3:3", "0:3 2:3 1:3 2:3"] * 4, "bow", 1, .75, I); s.mel(12, ["5:12~/", "3:12~", "4:12", "6:12~", "5:12~/", "7:12~", "6:6 7:6", "8:12~"], "reed", 1, .75, I); s.mel(24, ["5:12~/", "3:12~", "4:12", "6:12~", "5:12~/", "7:12~", "6:6 7:6", "8:12~"], "reed", 1, .85, I)
    for b in (11, 19, 23, 31): s.fill(b, 6, I, .8)
    return s


# ================================================================ forest: eotmori 10/8 (3+2+3+2), G pyeongjo, 44 bars
def forest():
    s = Song("forest", 156, 10, 5, 44, 55, SOL, dict(rt60=1.7, bright=6500, pre=.022, er_gain=.3), 400)
    E = ["D..T.G..T.", "D.tT.G.tTt", "D..k.G..T.", "D.tT.GrtT."]
    O = ["0 2 3 5 3 2 3 5 6 5", "0 2 3 5 3 1 3 4 6 4", "-1 1 3 4 3 0 2 3 5 3", "0 2 3 5 6 7 6 5 3 2"]
    A = ["5:3 6:2 7:5~", "8:3 7:2 6:3 5:2", "6:3 5:2 3:5~", "2:3 3:2 5:5~", "5:3 6:2 7:5~", "8:3 9:2 10:5~t", "9:2 8:1 7:2 6:3 5:2", "5:10~\\"]
    B = ["10:5'/~ 8:3 7:2", "8:8~ 7:2", "6:3 7:2 8:3 6:2", "7:10~", "10:5'/~ 11:3 10:2", "9:3 8:2 7:5~", "6:3 8:2 7:3 6:2", "5:10~"]
    ra, rb = [0, 0, -3, -5, 0, 0, -7, 0], [5, 5, -3, -5, 5, 5, -5, 0]
    s.loop([0, 12, 20, 28, 36], ["J.........|O........."], .75)
    s.gay(range(0, 4), O, 0, .8); s.mel(1, ["12:3t 10:2 9:5~\\", ".:10", "10:2 12:1 10:2 9:5~"], "flute", 0, .6); s.pads(range(0, 4), [0], 4, (0, 7, 14), .9); s.loop(range(2, 4), ["z.zz.z.zz."], .6); s.fill(3, 5)
    s.loop(range(4, 12), E, .75); s.loop(range(4, 12), ["B....b....", "B....b..b."], .8); s.gay(range(4, 12), O, 0, .7); s.mel(4, A, "flute", 1, .85); s.bassline(range(4, 12), ra, "r--f-r--o-", .8, growl=.3); s.pads(range(4, 12), ra, 2, (0, 7, 14), .7); s.loop(range(4, 12), ["z.zz.z.zz."], .7); s.fill(11, 5)
    s.loop(range(12, 20), E, .85); s.loop(range(12, 20), ["B..b.B..b.|K....K....|...S....S.|h.hh.h.hh."], .85); s.gay(range(12, 20), ["0+ . 3 . 5 . 3 . 5 .", "0+ . 3 5 . 7 . 5 3 ."], 0, .7, roots=[0]); s.mel(12, B, "flute", 0, .95); s.mel(12, ["3:10", "3:10", "2:10", "1:10", "3:10", "3:10", "1:10", "0:10"], "low", 0, .7)
    s.bassline(range(12, 20), rb, "r-rf-r-ro-", .85, growl=.45); s.pads(range(12, 20), rb, 1, (0, 7, 12, 19), .9); s.fill(19, 5)
    # clearing: two plucked voices trade over shaker and soft drum
    s.gay(range(20, 28), ["5+ . 7 8v . . . . . .", ". . . . . 6 7 5 3v .", "10+ . 9 8 . 7 . . 5v .", ". . . 3 5 6 7 8 9 10"], 0, .95, bright=.7); s.gay(range(20, 28), ["0 . . 3 . 0 . . 3 .", "-2 . . 2 . -2 . . 2 ."], 0, .5, bus="gay2"); s.pads(range(20, 28), [0, -3, -7, -5], 2, (0, 7, 14), 1.0)
    s.loop(range(20, 28), ["g..t.g..t.|z.zz.z.zz."], .7); s.mel(24, [".:5 12:5~t", "10:10~\\", ".:5 9:3 10:2", "12:10~"], "flute", 0, .55); s.fill(27, 0); s.rise(26, 2)
    s.loop(range(28, 44), E, .9); s.loop(range(28, 44), ["B..b.B..b.|K..K.K..K.|...S....S.|h.hh.h.hH.", "B..b.B..bb|K..K.K..K.|...S....Ss|h.hh.h.hH."], .88); s.gay(range(28, 44), O, 0, .7)
    s.mel(28, A, "bow", 1, .85); s.mel(28, ["10:10~", "8:10", "7:10~", "8:10~", "10:10~", "12:10~", "11:5 10:5", "10:10~\\"], "flute", 0, .7); s.mel(36, B, "flute", 0, 1.0); s.mel(36, B, "bow", 0, .75)
    s.bassline(range(28, 36), ra, "r-rf-r-ro-", .88, growl=.5); s.bassline(range(36, 44), rb, "r-rf-r-ro-", .9, growl=.55); s.pads(range(28, 36), ra, 1, (0, 7, 14), .8); s.pads(range(36, 44), rb, 1, (0, 7, 12, 19), 1.0); s.fill(35, 5); s.fill(43, 5)
    I = "int"
    s.loop(range(0, 44), ["Q.qq.Q.qq.", "Q.qq.Qqqqq"], .7, I); s.loop(range(0, 44), ["K..K.K..K.|zzzzzzzzzz"], .8, I); s.bassline(range(0, 4), [0], "r.rr.r.ror", .75, I, .8); s.bassline(range(4, 12), ra, "r.rr.r.ror", .75, I, .8); s.bassline(range(20, 28), [0, 0, -3, -3, -7, -7, -5, -5], "r.rr.r.ror", .75, I, .8)
    s.mel(4, ["0:3 3:2 0:3 3:2", "0:3 3:2 2:3 3:2", "-1:3 2:2 -1:3 2:2", "-2:3 1:2 2:3 1:2"] * 2, "bow", 1, .7, I); s.mel(12, ["8:10~/", "7:10", "6:5 8:5", "7:10~", "8:10~/", "9:10~", "8:5 7:5", "8:10~"], "reed", 0, .7, I); s.mel(36, ["8:10~/", "7:10", "6:5 8:5", "7:10~", "8:10~/", "9:10~", "8:5 7:5", "8:10~"], "reed", 0, .8, I)
    for b in (11, 19, 27, 35, 43): s.fill(b, 5, I, .7)
    return s


# ================================================================ menu: 4/4, D pyeongjo, broad and proud, 32 bars
def menu():
    s = Song("menu", 100, 16, 4, 32, 50, SOL, dict(rt60=2.2, bright=5000, pre=.025, er_gain=.4), 500)
    A = ["5:6~ 7:2 8:8~", "10:6 9:2 8:4 7:4", "8:6 7:2 5:8~", "3:4 5:4 6:8~", "5:6~ 7:2 8:8~", "10:6 12:2 11:4 10:4", "8:4 9:4 7:4 6:4", "5:16~\\"]
    B = ["12:8'~/ 11:4 10:4", "10:6 8:2 9:8~", "8:6 9:2 10:4 8:4", "7:16~", "12:8'~/ 13:4 12:4", "10:6 11:2 10:8~", "8:4 7:4 6:4 7:4", "5:16~"]
    O = ["0+ . 3 . 5 . 3 5 7 . 5 . 3 . 5 .", "0+ . 3 . 6 . 3 6 8 . 6 . 3 . 6 .", "-2+ . 2 . 4 . 2 4 6 . 4 . 2 . 4 .", "-1+ . 1 . 4 . 1 4 6 . 4 . 3 . 1 ."]
    ra, rb = [0, 5, -3, -5, 0, 5, -5, 0], [5, 5, -3, -5, 5, 5, -5, 0]
    HW = ["D...T..tG..tT...", "D...T..tG.tTG.t."]
    s.loop([0, 4, 12, 20, 24], ["J...............|O..............."], .7)
    s.gay(range(0, 4), O, 0, .85); s.pads(range(0, 4), [0, -3], 2, (0, 7, 14), .9); s.loop(range(2, 4), ["g.....g.g......."], .7); s.fill(3, 8, v=.7)
    s.gay(range(4, 12), O, 0, .7); s.mel(4, A, "flute", 0, .85); s.loop(range(4, 12), HW, .65); s.loop(range(4, 12), ["B.......b.b.....|z.z.z.z.z.z.z.z."], .75); s.bassline(range(4, 12), ra, "r-----r-r---f---", .8, growl=.3); s.pads(range(4, 12), ra, 1, (0, 7, 14), .8); s.fill(11, 8); s.rise(11)
    s.gay(range(12, 20), O, 0, .7); s.mel(12, B, "flute", 0, .95); s.mel(12, ["3:16", "3:16", "2:16", "1:16", "3:16", "3:16", "1:16", "0:16"], "low", 0, .75); s.loop(range(12, 20), HW, .8); s.loop(range(12, 20), ["B.....b.B.......|K.......K.K.....|....S.......S...|h.h.h.h.h.h.h.hh"], .8); s.bassline(range(12, 20), rb, "r--r--r-r--f--o-", .85, growl=.45); s.pads(range(12, 20), rb, 1, (0, 7, 12, 19), 1.0); s.fill(19, 8)
    s.gay(range(20, 24), ["10+ . . 8 . . 7 . 8v . . . . . 5 7", "8+ . . 7 . . 5 . 6v . . . . . . ."], 0, .95, bright=.7); s.pads(range(20, 24), [-3, -5], 2, (0, 7, 14), 1.0); s.loop(range(20, 24), ["g.......g.......|M.......m.......|z...z...z...z.z."], .8); s.gay(range(20, 24), O[2:], 0, .45, bus="gay2"); s.fill(23, 8); s.rise(22, 2)
    s.gay(range(24, 32), O, 0, .7); s.mel(24, B, "flute", 0, .95); s.mel(24, B, "bow", 0, .75); s.loop(range(24, 32), HW, .85); s.loop(range(24, 32), ["B.....b.B...b...|K.....K.K.K.....|....S.......S...|h.hhh.h.h.hhh.hH"], .85); s.bassline(range(24, 32), rb, "r-rr--r-r-rf--o-", .88, growl=.55); s.pads(range(24, 32), rb, 1, (0, 7, 12, 19), 1.0); s.fill(31, 8, v=.8)
    return s


# ================================================================ select: 4/4, tense pulse, D minor pentatonic, 32 bars
def select():
    s = Song("select", 124, 16, 4, 32, 50, MINOR, dict(rt60=1.2, bright=6000, pre=.016), 600)
    P = ["0+ . . 0 . . 3 . 0 . . 4 . . 3 .", "0+ . . 0 . . 3 . 5s . . 4 . . 2 ."]; r = [0, 0, -4, -2]
    s.loop([0, 8, 16, 24], ["J...............|O..............."], .7)
    s.gay(range(0, 32), P, 0, .75, buzz=.1); s.bassline(range(0, 16), r, "r.r.r.r.r.r.r.o.", .75, growl=.5); s.bassline(range(16, 32), r, "r.rrr.rrr.rrr.or", .75, growl=.65); s.pads(range(0, 32), r, 1, v=.7)
    s.loop(range(0, 8), ["K.......K.......|z.z.z.z.z.z.z.z.|x.....x...x....."], .75); s.fill(7, 8, v=.8)
    s.loop(range(8, 16), ["K.......K.K.....|....C.......C...|h.hhh.hHh.hhh.hH"], .8); s.loop(range(8, 16), ["D...T..TG..TG...", "D...T..TG.tTG.T."], .6); s.mel(8, ["5:8/~ 4:4 3:4", "4:16~", "3:6 4:2 5:8~", "2:16~\\", "5:8/~ 7:4 6:4", "5:16~", "8:6 7:2 6:4 4:4", "5:16~\\"], "bow", 1, .75); s.fill(15, 8); s.rise(15)
    s.loop(range(16, 24), ["B..x..x.b..x..x.", "B..x..x.b.xb.b.b"], .85); s.loop(range(16, 24), ["K...K...K...K...|zzzzzzzzzzzzzzzz"], .7); s.mel(16, ["10:12~/ 9:4", "8:16~", "7:4 8:4 9:8~", "7:16~\\", "10:12~/ 12:4", "10:16~", "9:8 8:8", "10:16~\\"], "flute", 0, .75); s.fill(23, 8); s.rise(23)
    s.loop(range(24, 32), ["K..K..K.K.K.....|....S.......S...|h.hhh.hHh.hhh.hH"], .85); s.loop(range(24, 32), ["D...T..TG..TG...", "D..tT..TG.tTG.T."], .75); s.mel(24, ["5:8/~ 4:4 3:4", "4:16~", "3:6 4:2 5:8~", "2:16~", "5:8/~ 7:4 6:4", "5:16~", "8:6 7:2 6:4 4:4", "5:16~\\"], "bow", 1, .85); s.mel(24, ["8:16~", "7:16", "6:16", "7:16~", "10:16~", "8:16", "9:16", "8:16~\\"], "flute", 0, .65); s.fill(31, 8)
    return s


# ================================================================ results: short relaxed loop, 12 bars
def results():
    s = Song("results", 112, 12, 4, 12, 50, SOL, dict(rt60=1.9, bright=5500, pre=.02), 700)
    r = [0, 5, -3, -5]; s.loop([0], ["J...........|O...........|Q..........."], .9); s.loop([8], ["J..........."], .7)
    s.gay(range(0, 12), ["0+ . 3 5 . 7 5 . 3 5 . 3", "0+ . 3 6 . 8 6 . 3 6 . 3", "-2+ . 2 4 . 6 4 . 2 4 . 2", "-1+ . 1 4 . 6 4 . 3 1 . 3"], 0, .8)
    s.mel(0, ["5:3 7:3 8:6~", "10:6~ 8:3 7:3", "8:3 7:3 5:6~", "6:9~\\ .:3", "5:3 7:3 8:6~", "10:6 12:6~", "11:3 10:3 8:3 9:3", "10:12~\\"], "flute", 0, .8); s.mel(8, [".:12", ".:6 10:6t", "8:12~", "7:9~\\ .:3"], "flute", 0, .6)
    s.loop(range(0, 12), ["D..k..G.TG.t", "D..T..G.TG.."], .65); s.loop(range(0, 12), ["B.....b.....|K.....K.....|......S.....|z.zz.zz.zz.z"], .7); s.bassline(range(0, 12), r, "r--r-rr--f--", .8, growl=.35); s.pads(range(0, 12), r, 1, (0, 7, 14), .9); s.fill(7, 6, v=.7); s.fill(11, 6, v=.8)
    return s


# (bar, dB) from that bar on. Set after looking at the level curves of the first render
DYN = {
    "dojo": [(0, 2.5), (4, -2), (8, -1), (16, 0), (24, 1.5), (28, 1.5), (32, 0), (40, 1.2)],
    "rooftop": [(0, 3), (4, 1), (8, -1), (16, -.3), (24, 0), (28, 1.5), (36, 0), (40, 1.0)],
    "temple": [(0, 2), (4, -1.5), (12, 0), (20, 3), (24, 1.2)],
    "forest": [(0, 3), (4, -1.5), (12, -.3), (20, 3), (28, 0), (36, 1.2)],
    "menu": [(0, 3), (4, -1), (12, 0), (20, 4), (24, 1)],
    "select": [(0, 1), (8, -1), (16, 0), (24, .5)],
}
TRACKS = {f.__name__: f for f in (dojo, rooftop, temple, forest, menu, select, results)}


def build(n):
    s = TRACKS[n](); s.dyn = DYN.get(n, s.dyn); s.render(-15.8)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    with ProcessPoolExecutor(4) as ex: list(ex.map(build, sys.argv[1:] or list(TRACKS)))
