"""Shared DSP helpers for the sound and music generators. Pure numpy/scipy, 44.1 kHz float."""
import os
import shutil
import subprocess
import tempfile
import time
import numpy as np
from scipy import signal
from scipy.ndimage import map_coordinates, maximum_filter1d, uniform_filter1d

SR = 44100


def db(x):
    return 10.0 ** (x / 20.0)


def ns(sec):
    return int(round(sec * SR))


def tt(sec):
    return np.arange(ns(sec)) / SR


def _sos(kind, f, order):
    f = np.clip(np.atleast_1d(np.asarray(f, float)), 15, SR * 0.49)
    return signal.butter(order, f if len(f) > 1 else f[0], kind, fs=SR, output="sos")


def lp(x, f, o=2): return signal.sosfilt(_sos("low", f, o), x, axis=0)
def hp(x, f, o=2): return signal.sosfilt(_sos("high", f, o), x, axis=0)
def bp(x, a, b, o=2): return signal.sosfilt(_sos("band", (a, b), o), x, axis=0)


def peak_eq(x, f, gain, q=1.0):
    a = 10 ** (gain / 40); w = 2 * np.pi * f / SR; al = np.sin(w) / (2 * q); c = np.cos(w)
    b = [1 + al * a, -2 * c, 1 - al * a]; d = [1 + al / a, -2 * c, 1 - al / a]
    return signal.lfilter(np.array(b) / d[0], np.array(d) / d[0], x, axis=0)


def shelf(x, f, gain, high=True):
    """Gentle shelf: x plus a scaled one-pole filtered copy."""
    return x + (db(gain) - 1) * (hp(x, f, 1) if high else lp(x, f, 1))


def decay(n, tau, attack=0.0006):
    t = np.arange(n) / SR
    return np.exp(-t / tau) * np.minimum(1.0, t / max(attack, 1e-5))


def fade(x, a=0.0, r=0.01):
    x = x.copy(); na, nr = ns(a), min(ns(r), len(x))
    sh = (slice(None),) + (None,) * (x.ndim - 1)
    if na: x[:na] *= np.linspace(0, 1, na)[sh]
    if nr: x[-nr:] *= (0.5 + 0.5 * np.cos(np.linspace(0, np.pi, nr)))[sh]
    return x


def sat(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def sweep(n, f1, f0, tau, phase=0.0):
    """Sine whose pitch falls (or rises) exponentially from f1 to f0."""
    t = np.arange(n) / SR
    f = f0 + (f1 - f0) * np.exp(-t / tau)
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def modal(n, base, ratios, amps, taus, glide=0.0, gtau=0.03, rng=None):
    t = np.arange(n) / SR
    ph = 2 * np.pi * np.cumsum(base * (1 + glide * np.exp(-t / gtau))) / SR
    out = np.zeros(n)
    for r, a, d in zip(ratios, amps, taus):
        if base * r > SR * 0.45: continue
        out += a * np.sin(ph * r + (rng.uniform(0, 6.28) if rng is not None else 0)) * np.exp(-t / d)
    return out * np.minimum(1, t / 0.0008)


def tf_noise(sec, mask, rng, nper=512):
    """Noise shaped by mask(t, f) in the STFT domain. Used for air, cloth and risers."""
    n = ns(sec); x = rng.standard_normal(n + nper)
    f, t, z = signal.stft(x, SR, nperseg=nper, noverlap=nper * 3 // 4)
    m = mask(np.clip(t, 0, sec)[None, :], np.maximum(f, 1.0)[:, None])
    _, y = signal.istft(z * m, SR, nperseg=nper, noverlap=nper * 3 // 4)
    y = y[:n]
    return y / (np.sqrt(np.mean(y ** 2)) * 4 + 1e-9)


def logbump(f, c, octs):
    return np.exp(-0.5 * (np.log2(f / c) / octs) ** 2)


def add(buf, x, at=0.0, g=1.0):
    i = ns(at); n = min(len(x), len(buf) - i)
    if n > 0: buf[i:i + n] += x[:n] * g
    return buf


def pan2(x, p=0.0):
    a = (np.clip(p, -1, 1) + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], 1) * 1.4142


def make_ir(rng, rt60=1.5, pre=0.012, bright=6000.0, early=8, width=1.0, low_cut=180.0, er_gain=0.6):
    """Synthetic stereo impulse response: early reflections plus noise whose highs die first."""
    n = ns(rt60 * 1.15); t = np.arange(n) / SR
    out = np.zeros((n + ns(pre), 2)); common = rng.standard_normal(n)
    for c in range(2):
        w = common * (1 - width) + rng.standard_normal(n) * width
        y = np.zeros(n)
        for lo, hi, k in ((low_cut, 500, 1.05), (500, 2000, 1.0), (2000, bright, 0.62), (bright, min(16000, bright * 2.2), 0.33)):
            y += bp(w, lo, hi, 1) * np.exp(-6.91 * t / (rt60 * k))
        y *= np.minimum(1, t / 0.018)
        y /= np.sqrt(np.sum(y ** 2))
        for _ in range(early):
            d = rng.uniform(0.004, 0.06)
            y[ns(d)] += er_gain * rng.choice([-1, 1]) * np.exp(-d / 0.03) * 0.35
        out[ns(pre):, c] = y
    return lp(out, bright * 1.6, 1)


def conv(x, ir):
    if x.ndim == 1: x = np.stack([x, x], 1)
    return np.stack([signal.oaconvolve(x[:, c], ir[:, c]) for c in range(2)], 1)


def warp(x, cents):
    """Resample with a time-varying pitch offset in cents."""
    pos = np.cumsum(2 ** (np.asarray(cents) / 1200.0))
    pos = pos[pos < len(x) - 2]
    return map_coordinates(x, [pos], order=3, mode="nearest")


# ---------------------------------------------------------------- loudness and dynamics
_KB1, _KA1 = [1.53512485958697, -2.69169618940638, 1.19839281085285], [1.0, -1.69065929318241, 0.73248077421585]
_KB2, _KA2 = [1.0, -2.0, 1.0], [1.0, -1.99004745483398, 0.99007225036621]


def kweight(x):
    return signal.lfilter(_KB2, _KA2, signal.lfilter(_KB1, _KA1, x, axis=0), axis=0)


def _pow(x):
    k = kweight(x)
    return np.sum(k ** 2, 1) if k.ndim > 1 else 2 * k ** 2   # mono plays on both speakers


def lufs(x):
    """Integrated loudness with BS.1770 gating (48 kHz coefficients, close enough at 44.1)."""
    p = _pow(x); w, h = ns(0.4), ns(0.1)
    c = np.concatenate([[0], np.cumsum(p)])
    b = (c[w::h] - c[:-w:h][:len(c[w::h])]) / w
    b = b[b > 10 ** ((-70 + 0.691) / 10)]
    b = b[b > np.mean(b) * 0.1]
    return -0.691 + 10 * np.log10(np.mean(b))


def burst_loud(x, win=0.1):
    """Loudest 100 ms, K-weighted. The level measure for short sounds."""
    p = np.concatenate([_pow(x), np.zeros(ns(win))])
    return -0.691 + 10 * np.log10(np.max(uniform_filter1d(p, ns(win))) + 1e-12)


def true_peak(x):
    return 20 * np.log10(np.max(np.abs(signal.resample_poly(x, 4, 1, axis=0))) + 1e-12)


def lim_gain(level, ceil, look=0.003, rel=0.09):
    """Look-ahead limiter gain for a peak level curve."""
    g = np.minimum(1.0, ceil / np.maximum(level, 1e-9)); w = ns(look) * 2 + 1
    g = -maximum_filter1d(-g, w)
    a = np.exp(-1 / (rel * SR))
    # release smoothing in the log domain: max of decaying reduction, done on 32-sample blocks
    blk = 32; m = int(np.ceil(len(g) / blk)); r = np.pad(-np.log(g), (0, m * blk - len(g))).reshape(m, blk).max(1)
    ab = a ** blk; s = 0.0
    for i in range(m):
        s = max(r[i], s * ab); r[i] = s
    r = np.maximum(r, np.maximum(np.roll(r, -1), np.roll(r, 1)))
    red = np.interp(np.arange(len(g)), np.arange(m) * blk + blk / 2, r)
    return uniform_filter1d(np.exp(-np.maximum(red, 0)), ns(look))


def limit(x, ceil_db=-1.5, **k):
    lev = np.abs(x) if x.ndim == 1 else np.abs(x).max(1)
    g = lim_gain(lev, db(ceil_db), **k)
    y = x * (g if x.ndim == 1 else g[:, None])
    return np.clip(y, -db(ceil_db), db(ceil_db))


def comp(x, thr=-18.0, ratio=2.0, atk=0.015, rel=0.18, knee=6.0, key=None, makeup=0.0):
    k = x if key is None else key
    lev = np.sqrt(uniform_filter1d(np.mean(np.atleast_2d(k.T) ** 2, 0), ns(0.01)) + 1e-12)
    blk = 64; m = len(lev) // blk + 1
    L = 20 * np.log10(np.pad(lev, (0, m * blk - len(lev)), mode="edge").reshape(m, blk).max(1) + 1e-9)
    o = L - thr
    red = np.where(o <= -knee / 2, 0, np.where(o >= knee / 2, o, (o + knee / 2) ** 2 / (2 * knee))) * (1 - 1 / ratio)
    ca, cr = np.exp(-blk / (atk * SR)), np.exp(-blk / (rel * SR)); s = 0.0
    for i in range(m):
        c = ca if red[i] > s else cr
        s = c * s + (1 - c) * red[i]; red[i] = s
    g = db(makeup - np.interp(np.arange(len(lev)), np.arange(m) * blk + blk / 2, red))
    return x * (g if x.ndim == 1 else g[:, None])


# ---------------------------------------------------------------- files
def write_ogg(path, x, q=4.0):
    """Encodes to a temporary file, then swaps it in (Godot may be reading the old one)."""
    ch = 1 if x.ndim == 1 else 2; fd, tmp = tempfile.mkstemp(suffix=".ogg"); os.close(fd)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", str(ch), "-i", "-",
                    "-map_metadata", "-1", "-c:a", "libvorbis", "-q:a", str(q), tmp], input=x.astype("<f4").tobytes(), check=True)
    for k in range(20):
        try: shutil.copyfile(tmp, path); break
        except OSError:
            if k == 19: raise
            time.sleep(.25)
    os.unlink(tmp)


def write_wav(path, x):
    from scipy.io import wavfile
    r = np.random.default_rng(1)
    d = (r.random(x.shape) - r.random(x.shape)) / 32768
    wavfile.write(str(path), SR, np.round(np.clip(x + d * (np.abs(x) > 1e-5), -1, 1) * 32767).astype("<i2"))


def read_audio(path):
    import soundfile
    return soundfile.read(str(path), dtype="float64")[0]
