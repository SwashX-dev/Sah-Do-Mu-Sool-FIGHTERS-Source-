"""Measures the generated audio and draws spectrograms. Usage: python analyze.py sfx|music [out_dir]"""
import sys
import pathlib
import re
import subprocess
from concurrent.futures import ProcessPoolExecutor
from dsp import *
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = pathlib.Path(__file__).resolve().parents[2] / "Source/Audio"


def ebur(path_args):
    e = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", *path_args, "-f", "null", "-"], capture_output=True, text=True).stderr
    s = e[e.rfind("Summary:"):]
    g = lambda k: float(re.search(k + r":\s+(-?[\d.]+|-inf)", s).group(1))
    return g("I"), g("LRA"), g("Peak")


def spec(ax, x, title, nper=2048, fmin=30):
    m = x.mean(1) if x.ndim > 1 else x; hop = max(nper // 8, len(m) // 1400)
    f, t, z = signal.spectrogram(m, SR, nperseg=nper, noverlap=max(0, nper - hop), scaling="spectrum")
    g = np.geomspace(fmin, 18000, 160); d = 10 * np.log10(z[np.clip(np.searchsorted(f, g), 0, len(f) - 1)] + 1e-12)
    ax.imshow(d, origin="lower", aspect="auto", cmap="magma", vmin=d.max() - 75, vmax=d.max(), extent=(0, len(m) / SR, 0, 160))
    k = [100, 1000, 10000]; ax.set_yticks([np.searchsorted(g, q) for q in k], ["100", "1k", "10k"]); ax.set_title(title, fontsize=8); ax.tick_params(labelsize=6)


def sfx(out):
    files = sorted(p for p in (ROOT / "SFX").iterdir() if p.suffix in (".wav", ".ogg")); bad = 0
    print(f"{'file':26}{'sec':>6}{'loud':>7}{'TP':>7}{'onset ms':>9}{'peak ms':>8}{'<120Hz':>8}")
    fig, ax = plt.subplots(7, 6, figsize=(20, 18)); ax = ax.ravel(); k = 0
    for p in files:
        x = read_audio(p); x = x if x.ndim > 1 else x[:, None]; e = np.abs(x).max(1); e10 = uniform_filter1d(e, 44)
        on = np.argmax(e > .1 * e.max()) / SR * 1000; pk = np.argmax(e10) / SR * 1000
        X = np.abs(np.fft.rfft(x.mean(1))) ** 2; f = np.fft.rfftfreq(len(x), 1 / SR); low = X[f < 120].sum() / X.sum(); tp = true_peak(x)
        hit = re.match(r"hit_|block|guard_break|land|ground|ko|step|ledge|grab|count|move|confirm|error|reel", p.name)
        flag = " <-- TP" if tp > -1 else ""; flag += " <-- LATE" if hit and on > 10 else ""; flag += " CLIP" if np.sum(e > .999) > 2 else ""; bad += bool(flag)
        print(f"{p.name:26}{len(x) / SR:6.2f}{burst_loud(x):7.1f}{tp:7.1f}{on:9.1f}{pk:8.1f}{low * 100:7.0f}%{flag}")
        if p.stem.endswith("_1") and k < len(ax): spec(ax[k], x, p.stem, 512, 60); k += 1
    fig.tight_layout(); fig.savefig(out / "sfx.png", dpi=62); print("files", len(files), "bad", bad)


def seam(x):
    """Largest sample step within 1 ms of the loop point, and the share of all other 2 ms windows with a smaller one.
    Every loop starts on a drum strike, so a high rank is normal. 100 % would mean a step found nowhere else."""
    w = ns(.001); st = np.abs(np.diff(np.concatenate([x[-w:], x[:w]]), axis=0)).max(); d = np.abs(np.diff(x, axis=0)).max(1); d = d[:len(d) // (2 * w) * 2 * w].reshape(-1, 2 * w).max(1)
    return np.abs(x[0] - x[-1]).max(), st, 100 * np.mean(d < st), d.max()


def one(n):
    d = ROOT / "Music"; b, i = d / f"{n}.ogg", d / f"{n}_intensity.ogg"; x = read_audio(b); out = []
    r = [("base", x, ["-i", str(b), "-filter_complex", "ebur128=peak=true"])]
    if i.exists():
        y = read_audio(i); assert len(y) == len(x), n
        r.append(("full", x + y, ["-i", str(b), "-i", str(i), "-filter_complex", "amix=2:normalize=0,ebur128=peak=true"]))
    for lab, z, arg in r:
        I, L, P = ebur(arg); j, st, rank, top = seam(z); w = np.std(z[:, 0] - z[:, 1]) / np.std(z[:, 0] + z[:, 1])
        f, Z = signal.welch(z.mean(1), SR, nperseg=8192); B = [10 * np.log10(Z[(f >= lo) & (f < hi)].sum() / Z.sum()) for lo, hi in ((20, 120), (120, 500), (500, 2000), (2000, 6000), (6000, 18000))]
        out.append(f"{n:9}{lab:5} {len(z) / SR:6.2f}s I {I:6.1f} LRA {L:4.1f} TP {P:5.1f} clip {int(np.sum(np.abs(z) > .999))} width {w:.2f} loop step {j:.3f}, within 1 ms {st:.3f} (rank {rank:.1f} %, track max {top:.2f})  bands " + " ".join(f"{q:.0f}" for q in B))
    fig, a = plt.subplots(figsize=(22, 3.4), dpi=60); spec(a, r[-1][1], n + " (full mix; cyan = 1 s level of the base stem)", 4096)
    lv = 20 * np.log10(np.sqrt(np.maximum(0, uniform_filter1d(np.mean(x ** 2, 1), ns(1))))[::ns(.25)] + 1e-6); b2 = a.twinx(); b2.plot(np.arange(len(lv)) * .25, lv, "c", lw=1); b2.set_ylim(-60, 0); b2.tick_params(labelsize=6)
    fig.tight_layout(); fig.canvas.draw(); return "\n".join(out), np.asarray(fig.canvas.buffer_rgba())[..., :3].copy()


def music(out):
    names = sorted(p.stem for p in (ROOT / "Music").glob("*.ogg") if not p.stem.endswith("_intensity"))
    with ProcessPoolExecutor(4) as ex: res = list(ex.map(one, names))
    print("\n".join(r[0] for r in res)); plt.imsave(out / "music.png", np.concatenate([r[1] for r in res]))
    print("total MB", round(sum(p.stat().st_size for q in ("SFX", "Music") for p in (ROOT / q).iterdir() if p.suffix in (".wav", ".ogg")) / 1e6, 2))


if __name__ == "__main__":
    o = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "."); o.mkdir(exist_ok=True, parents=True)
    {"sfx": sfx, "music": music}[sys.argv[1]](o)
