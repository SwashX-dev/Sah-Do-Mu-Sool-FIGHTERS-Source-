"""Bake original, seamless non-musical ambiences. Run with numpy, scipy and soundfile.
Each scene uses independent noise bands and localized transients. No samples or stems.
"""
from pathlib import Path
import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

OUT = Path(__file__).resolve().parents[1] / 'Arenas'
RATE = 24000
LENGTH = 16
N = RATE * LENGTH
T = np.arange(N) / RATE
TAU = 2 * np.pi
# Band centers in Hz, bandwidth ratio, relative energy and number of swells per loop.
SCENES = {
    'crimson': [(220, 2, .8, 2), (2900, 2, .18, 5)],
    'bamboo': [(540, 2, .8, 3), (3400, 1.6, .35, 6), (160, 1.4, .35, 2)],
    'monastery': [(186, 2, 1, 2), (720, 1.1, .17, 4), (1900, 2, .08, 1)],
    'suspended': [(123, 2, .8, 3), (700, 2.5, .46, 1), (2600, 1.8, .19, 2)],
    'lotus': [(315, 2, .7, 4), (1200, 2.1, .21, 6), (4300, 1.06, .035, 8)],
    'thunder': [(114, 2.2, .8, 2), (485, 2, .42, 2), (3200, 2.5, .44, 5)],
    'seoul': [(135, 2.1, 1, 3), (610, 2, .24, 6), (3400, 2, .15, 3)],
    'garage': [(89, 1.2, 1, 2), (245, 1.5, .39, 1), (830, 2, .11, 7)],
    'subway': [(108, 2, .78, 3), (310, 1.6, .36, 2), (2100, 2, .07, 3)],
    'gym': [(285, 1.8, .85, 3), (670, 1.6, .32, 7), (1670, 2, .12, 3)],
    'construction': [(124, 1.65, .8, 3), (493, 1.9, .27, 4), (1310, 1.3, .11, 6)],
    'backstreet': [(202, 2, 1, 1), (1150, 2, .4, 4), (4060, 2.3, .52, 3)],
    'championship': [(167, 1.6, .85, 3), (475, 1.9, .81, 2), (1600, 2, .41, 5)],
    'forgotten': [(165, 1.9, .8, 2), (590, 1.15, .21, 3), (2100, 2.4, .09, 8)],
    'train': [(101, 1.85, 1, 2), (315, 2.2, .53, 3), (1670, 2.1, .24, 1)],
    'celestial': [(202, 1.85, .9, 2), (920, 1.65, .18, 4), (3000, 2, .09, 3)],
    'hall': [(120, 1.5, .82, 1), (320, 1.8, .26, 2), (1070, 2, .12, 6)],
    'original': [(145, 1.55, 1, 1), (330, 1.6, .2, 3), (2450, 1.8, .05, 4)],
}


def band(n, hz, ratio):
    filt = butter(3, [hz / ratio, hz * ratio], btype='bandpass', fs=RATE, output='sos')
    noise = rng.normal(size=n)
    stream = sosfilt(filt, np.r_[noise[-6000:], noise])[-n:]
    return stream / stream.std()


def burst(start, seconds, hz, volume, width=1.6, attack=.06, sweep=0):
    length = int(seconds * RATE)
    t = T[:length]
    envelope = (1 - np.exp(-t / attack)) * np.exp(-5 * t / seconds)
    if sweep:
        voice = np.sin(TAU * (hz * t + sweep * t * t / (2 * seconds)))
    else:
        voice = band(length, hz, width)
    signal[(int(start * RATE) + np.arange(length)) % N] += volume * envelope * voice


OUT.mkdir(exist_ok=True)
for index, (scene, layers) in enumerate(SCENES.items()):
    rng = np.random.default_rng(22000 + index)
    signal = np.zeros(N)
    for hz, ratio, gain, cycles in layers:
        swell = np.sin(TAU * cycles * T / LENGTH + rng.uniform(0, TAU))
        signal += gain * band(N, hz, ratio) * (.77 + .23 * swell)
    if scene in ('crimson', 'bamboo', 'lotus', 'celestial', 'original'):
        # Short, falling bird calls through the trees or open windows.
        for start in rng.uniform(0, LENGTH, 3):
            for rep in range(rng.integers(2, 5)):
                burst(start + rep * .16, .23, rng.uniform(2200, 2700),
                      .11 if scene == 'original' else .34, attack=.024, sweep=-1250)
    if scene in ('lotus', 'bamboo', 'backstreet', 'thunder'):
        for start in rng.uniform(0, LENGTH, 360):
            burst(start, .094, rng.uniform(900, 4900), rng.uniform(.07, .59), 1.2, .001)
    if scene in ('forgotten', 'suspended', 'construction', 'monastery', 'hall'):
        for start in rng.uniform(0, LENGTH, 6):
            burst(start, 1.2, rng.uniform(230, 445), .48, 1.045, .06)
            burst(start + .025, .48, 120, .76, 1.6, .012)
    if scene in ('gym', 'championship'):
        for start in rng.uniform(0, LENGTH, 270):
            burst(start, .92, rng.uniform(215, 890), .21, 1.08, .06)
            burst(start, .15, rng.uniform(900, 1700), .53, 1.75, .003)
    if scene in ('train', 'subway'):
        for start in np.arange(0, LENGTH, .5):
            vol = 1.1 if scene == 'train' else 2.3 * np.exp(-((start - 7) / 2.1)**2)
            for gap in (0, .114):
                burst(start + gap, .24, 159, vol, 2.2, .004)
                burst(start + gap, .18, 2100, vol * .28, 1.7, .004)
    if scene in ('garage', 'seoul', 'backstreet', 'subway'):
        for start in ([4.5] if scene == 'subway' else [2, 11]):
            burst(start, 7, 218, 2.7, 1.9, 1.2)
            burst(start + .75, 5, 1100, .67, 2.1, .62)
    if scene == 'thunder':
        for start in (3.95, 12.25):
            burst(start, 5.6, 69, 3.2, 1.85, .16)
            burst(start + .33, 3.7, 127, 1.55, 1.7, .08)
    signal = np.tanh(signal * (.12 / signal.std()))
    sf.write(OUT / (scene + '.ogg'), signal, RATE, format='OGG', subtype='VORBIS')
