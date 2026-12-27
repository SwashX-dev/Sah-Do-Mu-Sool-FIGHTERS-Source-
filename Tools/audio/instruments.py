"""Synthesised instruments: Korean percussion, plucked and blown lines, bass, pads, electronic drums."""
import functools
import numpy as np
from scipy import signal
from dsp import *

MEM = [1, 1.59, 2.14, 2.30, 2.65, 2.92, 3.50, 4.06]


def R(*seed):
    return np.random.default_rng(abs(hash(seed)) % (2 ** 32))   # ints/floats only: stable across runs


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def norm(x, p=1.0):
    return x * (p / (np.max(np.abs(x)) + 1e-9))


# ------------------------------------------------------------------ percussion (var = round robin index)
@functools.lru_cache(None)
def gung(var=0, hard=1):
    """janggu low head, soft mallet"""
    r = R(11, var, hard); n = ns(0.7); f = 92 * r.uniform(0.985, 1.015)
    x = modal(n, f, MEM, [1, .5, .22, .2, .12, .1, .06, .04], [.24, .13, .09, .08, .06, .05, .04, .03], .30, .028)
    x += .5 * lp(r.standard_normal(n), 900) * decay(n, .012) + .16 * bp(r.standard_normal(n), 900, 3500) * decay(n, .006) * hard
    return norm(fade(sat(x, 1.4), 0, .1))


@functools.lru_cache(None)
def deok(var=0, hard=1):
    """janggu high head, bamboo stick"""
    r = R(12, var, hard); n = ns(0.3); f = 318 * r.uniform(0.98, 1.02)
    x = .75 * modal(n, f, MEM, [.8, 1, .7, .5, .5, .35, .3, .2], [.06, .05, .04, .035, .03, .028, .02, .018], .12, .01, r)
    x += .9 * bp(r.standard_normal(n), 1500, 5200) * decay(n, .011, .0002) + .5 * hp(r.standard_normal(n), 5000) * decay(n, .004, .0002) * hard
    return norm(fade(sat(x, 1.3), 0, .05))


@functools.lru_cache(None)
def buk(var=0):
    """barrel drum"""
    r = R(13, var); n = ns(1.1); f = 63 * r.uniform(0.985, 1.015)
    x = modal(n, f, MEM, [1, .55, .3, .22, .15, .1, .08, .05], [.34, .2, .13, .1, .08, .06, .05, .04], .55, .024)
    x += .55 * lp(r.standard_normal(n), 700) * decay(n, .018) + .28 * bp(r.standard_normal(n), 700, 2800) * decay(n, .009, .0003)
    return norm(fade(sat(x, 1.8), 0, .2))


@functools.lru_cache(None)
def rim(var=0):
    """stick on the wooden shell of the buk"""
    r = R(14, var); n = ns(0.2); f = 640 * r.uniform(.98, 1.02)
    x = modal(n, f, [1, 1.71, 2.6, 3.9], [1, .7, .5, .25], [.028, .02, .014, .008], 0, .01, r) + .35 * bp(r.standard_normal(n), 1800, 6000) * decay(n, .004, .0002)
    return norm(fade(x, 0, .04))


@functools.lru_cache(None)
def moktak(var=0, f=560):
    r = R(15, var, f); n = ns(0.45); f = f * r.uniform(.995, 1.005)
    x = modal(n, f, [1, 1.52, 2.41, 3.7], [1, .35, .3, .12], [.085, .04, .02, .01], .03, .01) + .2 * bp(r.standard_normal(n), 1200, 4000) * decay(n, .004, .0002)
    return norm(fade(x, 0, .1))


@functools.lru_cache(None)
def kkw(var=0, damp=0):
    """kkwaenggwari: small bright gong. damp=1 is a hand-stopped stroke"""
    r = R(16, var, damp); n = ns(.16 if damp else 1.1); t = np.arange(n) / SR; x = np.zeros(n)
    base = 592 * r.uniform(.995, 1.005); ph = 2 * np.pi * np.cumsum(base * (1 + .018 * (1 - np.exp(-t / .05)))) / SR
    for k, a, d in ((1, 1, .42), (1.49, .55, .3), (2.03, .6, .28), (2.51, .5, .22), (3.02, .42, .2), (3.67, .34, .15), (4.44, .3, .12), (5.31, .2, .09), (6.6, .14, .07), (8.2, .1, .05)):
        for s in (-1, 1):
            x += .5 * a * np.sin(ph * k * (1 + s * r.uniform(.0008, .003)) + r.uniform(0, 6)) * np.exp(-t / (d * (.16 if damp else 1))) * (1 - .6 * np.exp(-t / (.003 * k)))
    x += .5 * hp(r.standard_normal(n), 3000) * decay(n, .005, .0002)
    return norm(fade(x, 0, .03 if damp else .25))


@functools.lru_cache(None)
def jing(var=0, f=131.0, long=5.0):
    """large gong: slow bloom, beating pairs, pitch that settles upward"""
    r = R(17, var, int(f)); n = ns(long); t = np.arange(n) / SR; x = np.zeros(n)
    ph = 2 * np.pi * np.cumsum(f * (1 - .022 * np.exp(-t / .45))) / SR
    for k, a, d in ((1, 1, 2.2), (1.503, .42, 1.6), (2.01, .55, 1.5), (2.52, .3, 1.1), (3.03, .3, .9), (3.94, .2, .7), (4.71, .15, .5), (6.1, .1, .35), (7.9, .07, .22)):
        b = r.uniform(.4, 1.6)
        for s in (-1, 1):
            x += .5 * a * np.sin(ph * k + s * np.pi * b * t + r.uniform(0, 6)) * np.exp(-t / (d * long / 5)) * (1 - np.exp(-t / (.012 + .008 * k)))
    x += .35 * lp(r.standard_normal(n), 420) * decay(n, .05, .002) + .05 * bp(r.standard_normal(n), 1500, 5000) * np.exp(-t / .25) * (1 - np.exp(-t / .03))
    return norm(fade(x, 0, long * .3))


@functools.lru_cache(None)
def kick(var=0):
    r = R(18, var); n = ns(.42)
    x = sweep(n, 190, 47, .022) * np.exp(-np.arange(n) / SR / .13) + .25 * bp(r.standard_normal(n), 2000, 6000) * decay(n, .003, .0002)
    return norm(fade(sat(x, 2.0), 0, .08))


@functools.lru_cache(None)
def snare(var=0):
    r = R(19, var); n = ns(.32)
    x = .6 * modal(n, 186, [1, 1.62, 2.4], [1, .5, .25], [.07, .05, .03], .25, .012) + .55 * bp(r.standard_normal(n), 1100, 8500) * decay(n, .062, .0004) + .3 * bp(r.standard_normal(n), 500, 1500) * decay(n, .03, .0004)
    return norm(fade(sat(x, 1.6), 0, .06))


@functools.lru_cache(None)
def clap(var=0):
    r = R(20, var); n = ns(.3); x = np.zeros(n)
    for d, g in ((0, .6), (.011, .7), (.021, 1.0)):
        k = n - ns(d); x[ns(d):] += g * bp(r.standard_normal(k), 900, 5000) * decay(k, .008 if d < .02 else .07, .0003)
    return norm(fade(x, 0, .06))


@functools.lru_cache(None)
def hat(var=0, op=0):
    r = R(21, var, op); n = ns(.32 if op else .08)
    return norm(fade(hp(r.standard_normal(n), 7200, 4) * decay(n, .09 if op else .018, .0004), 0, .02))


@functools.lru_cache(None)
def shaker(var=0):
    r = R(22, var); n = ns(.09); t = np.arange(n) / SR
    return norm(fade(bp(r.standard_normal(n), 4200, 9500) * np.sin(np.pi * np.minimum(1, t / .07)) ** 2, 0, .01))


@functools.lru_cache(None)
def boom(var=0):
    r = R(23, var); n = ns(2.6); t = np.arange(n) / SR
    x = sweep(n, 105, 34, .09) * np.exp(-t / .7) + .5 * lp(r.standard_normal(n), 220) * np.exp(-t / .35) + .15 * bp(r.standard_normal(n), 400, 2500) * np.exp(-t / .09)
    return norm(fade(sat(x * np.minimum(1, t / .002), 1.6), 0, .8))


def riser(sec, seed=0, lo=400, hi=6500):
    r = R(24, seed, int(sec * 100))
    x = tf_noise(sec, lambda t, f: logbump(f, lo * (hi / lo) ** (t / sec), .7) * (t / sec) ** 2.2, r, 1024)
    return norm(fade(x, .01, .012))


# ------------------------------------------------------------------ plucked string
@functools.lru_cache(None)
def pluck(midi, var=0, orn="", dur=1.6, bright=.55, buzz=0.0):
    """gayageum-like string: Karplus-Strong, silk-string damping, body resonance, left-hand bends.
    orn: v = wide vibrato, s = scoop from below, f = fall at the end"""
    r = R(31, int(midi * 10), var, len(orn) + (ord(orn[0]) if orn else 0), int(dur * 100)); f = hz(midi); N = int(SR / f)
    real = SR / (N + .5); n = ns(dur * 1.3 + .1)
    ex = np.zeros(n); b = r.uniform(-1, 1, N); b = lp(np.concatenate([b, b]), 900 + 9000 * bright, 1)[N:]
    ex[:N] = b - np.mean(b); p = max(1, int(N * r.uniform(.13, .17))); ex[p:] -= .85 * ex[:-p].copy()
    a = np.zeros(N + 2); a[0] = 1
    t60 = np.clip(3.6 * (220 / f) ** .45, .8, 4.5); g = 10 ** (-3 * N / SR / t60); a[N] = a[N + 1] = -.5 * g
    x = signal.lfilter([1.0], a, ex)
    if buzz: x = x + buzz * hp(np.abs(x), 900) * decay(n, .25)
    t = np.arange(ns(dur)) / SR
    c = 1200 * np.log2(f / real) + 9 * np.exp(-t / .03)
    if "v" in orn: c = c + 42 * np.sin(2 * np.pi * 5.1 * np.maximum(0, t - .13)) * np.clip((t - .13) / .22, 0, 1) * np.exp(-t / 1.6)
    if "s" in orn: c = c - 190 * np.exp(-(np.maximum(0, t - .03) / .055) ** 1.5)
    if "f" in orn: c = c - 200 * np.clip((t - .26) / .2, 0, 1)
    y = warp(x, c)
    y = y + 1.0 * bp(y, 170, 260, 1) + .8 * bp(y, 380, 520, 1) + .35 * bp(y, 1500, 2600, 1)
    k = min(len(y), ns(.02)); y[:k] += .10 * np.max(np.abs(y)) * bp(r.standard_normal(k), 700, 3000) * decay(k, .004, .0002)
    return norm(fade(hp(y, 70), .0008, min(.25, dur * .4)))


# ------------------------------------------------------------------ continuous lines (flute, reed, bowed)
def _formant(f, peaks):
    return sum(a * np.exp(-.5 * (np.log2(np.maximum(f, 20) / c) / w) ** 2) for c, w, a in peaks)


TIMBRE = {
    "flute": dict(h=11, amp=lambda h, f, l: (h ** -1.45 if h > 1 else 1.0) * (1 if h == 1 else .35 + .9 * l) * (.75 if h % 2 == 0 else 1), breath=.085, atk=.045, rel=.07, vib=(5.0, 26, .28), glide=.022, scoop=70, chiff=.5),
    "reed": dict(h=16, amp=lambda h, f, l: h ** -.55 * _formant(h * f, ((950, .55, 1), (2100, .45, .65), (3400, .4, .3), (400, .7, .35))) * (.6 + .4 * l), breath=.012, atk=.02, rel=.05, vib=(5.6, 32, .2), glide=.028, scoop=130, chiff=.1),
    "bow": dict(h=18, amp=lambda h, f, l: h ** -.95 * (_formant(h * f, ((330, .8, .9), (800, .6, .7), (1900, .6, .45))) + .12), breath=.03, atk=.05, rel=.08, vib=(5.3, 28, .22), glide=.035, scoop=60, chiff=.25),
    "low": dict(h=22, amp=lambda h, f, l: h ** -1.0 * (_formant(h * f, ((130, .9, 1), (420, .7, .55), (1100, .6, .28))) + .06), breath=.03, atk=.07, rel=.12, vib=(4.6, 12, .4), glide=.03, scoop=25, chiff=.2),
}


def line(notes, sec, timbre="flute", seed=0):
    """Rendered at half rate (nothing here lives above 10 kHz), then upsampled."""
    import dsp
    g = globals(); full = dsp.SR; dsp.SR = g["SR"] = full // 2
    try: y = _line(notes, sec, timbre, seed)
    finally: dsp.SR = g["SR"] = full
    return signal.resample_poly(y, 2, 1)[:ns(sec)]


def _line(notes, sec, timbre, seed):
    """notes: (t, dur, midi, vel, orn). Monophonic, legato where notes touch. Returns mono."""
    T = TIMBRE[timbre]; r = R(41, seed, len(notes), len(timbre)); n = ns(sec); out = np.zeros(n)
    groups, cur = [], []
    for nt in sorted(notes):
        if cur and nt[0] - (cur[-1][0] + cur[-1][1]) > .25: groups.append(cur); cur = []
        cur.append(nt)
    if cur: groups.append(cur)
    for g in groups:
        t0 = g[0][0]; m = ns(g[-1][0] + g[-1][1] - t0 + .35); t = np.arange(m) / SR
        p = np.zeros(m); a = np.zeros(m); vib = np.zeros(m); ch = np.zeros(m); last = 0
        for (s, d, mi, v, orn) in g:
            i, j = ns(s - t0), min(m, ns(s - t0 + d)); tl = t[i:j] - t[i]
            p[last:j] = mi; last = j
            q = mi + np.zeros(j - i)
            if "/" in orn: q -= 2.0 * np.exp(-(tl / .07) ** 2)
            else: q -= T["scoop"] / 100 * np.exp(-tl / .03)
            if "\\" in orn: q -= 2.2 * np.clip((tl - d + .16) / .16, 0, 1) ** 1.5
            if "t" in orn: q += 2.0 * (np.sin(2 * np.pi * 8.5 * tl) > .2) * (tl < min(d, .5))       # trill
            p[i:j] = q
            swell = .82 + .18 * np.sin(np.pi * np.clip(tl / max(d, .05), 0, 1)) if d > .3 else 1.0
            a[i:j] = v * swell * np.where(tl > d - .03, .55, 1.0)
            vib[i:j] = np.clip((tl - T["vib"][2]) / .3, 0, 1) * (1.9 if "~" in orn else .8)
            ch[i:j] += v * np.exp(-tl / .025)
        p[last:] = g[-1][2]
        k = np.exp(-1 / (T["glide"] * SR)); p = signal.lfilter([1 - k], [1, -k], p, zi=[p[0] * k])[0]
        up = np.exp(-1 / (T["atk"] * SR)); a = signal.lfilter([1 - up], [1, -up], a); a = signal.lfilter([1 - up], [1, -up], a)
        drift = lp(r.standard_normal(m), 3, 1); drift *= 6 / (np.std(drift) + 1e-9)
        cents = T["vib"][1] * vib * np.sin(2 * np.pi * T["vib"][0] * t + r.uniform(0, 6)) + drift
        f = hz(p + cents / 100); ph = 2 * np.pi * np.cumsum(f) / SR
        lvl = np.clip(a, 0, 1); y = np.zeros(m); fm = f[::64]; lm = lvl[::64]; xi = np.arange(m) / 64
        for h in range(1, T["h"] + 1):
            if h * fm.mean() > 9500: break
            y += np.interp(xi, np.arange(len(fm)), np.broadcast_to(T["amp"](h, fm, lm), fm.shape)) * np.sin(h * ph + h * .7)
        y *= a * (1 + .05 * vib * np.sin(2 * np.pi * T["vib"][0] * t + 1))
        w = r.standard_normal(m); fc = float(np.median(f))
        y += T["breath"] * a * (bp(w, fc * .9, min(fc * 5, 12000), 1) * 2 + .3 * hp(w, 5000, 1)) + T["chiff"] * .16 * ch * bp(w, fc * 1.5, min(fc * 6, 14000), 1)
        add(out, fade(y, 0, .1), t0)
    return out


# ------------------------------------------------------------------ bass and pad
@functools.lru_cache(None)
def bass(midi, dur, var=0, growl=.5):
    n = ns(dur + .06); t = np.arange(n) / SR; f = hz(midi); x = np.zeros(n)
    k = .16 + (1 - growl) * .25 + .55 * (1 - np.exp(-t / .16))
    for h in range(1, 28):
        if h * f > 6000: break
        x += np.sin(2 * np.pi * f * h * t + h * .3) / h * np.exp(-(h - 1) * k)
        if h > 2: x += .6 * np.sin(2 * np.pi * f * h * 1.004 * t) / h * np.exp(-(h - 1) * k)
    x = sat(x * (.75 + .5 * np.exp(-t / .05)), 1.5) * np.minimum(1, t / .003) * np.clip((dur + .05 - t) / .05, 0, 1)
    return x * .8


def pad(midis, dur, seed=0, dark=1.0):
    """wide detuned strings, stereo. Wavetable lookup: one band-limited cycle per voice"""
    r = R(51, seed, int(dur * 100)); n = ns(dur + 1.2); t = np.arange(n) / SR; out = np.zeros((n, 2)); K = 16384; cyc = 2 * np.pi * np.arange(K) / K
    for m in midis:
        f0 = hz(m); h = np.arange(1, max(2, min(20, int(7000 / f0) + 1)))
        for c in (0, 1):
            tab = ((np.sin(np.outer(h, cyc) + r.uniform(0, 6, len(h))[:, None])) * (h ** -1.15 * np.exp(-h * f0 / (1900 / dark)))[:, None]).sum(0)
            for _ in range(2):
                f = hz(m + r.uniform(-.09, .09)); ph = f * t + .06 * np.sin(2 * np.pi * r.uniform(.12, .3) * t + r.uniform(0, 6)) + r.uniform(1, 2)
                out[:, c] += tab[(ph * K).astype(np.int64) % K]
    e = np.clip(t / min(.9, dur * .3), 0, 1) ** 1.3 * np.clip((dur + 1.1 - t) / 1.2, 0, 1)
    return out * e[:, None] / (len(midis) ** .6 * 3.5)
