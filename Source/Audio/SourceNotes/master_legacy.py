"""Make the Legacy loops from saved Sound takes. No network, playback or game launch.

Run with the scratch directory containing sources.json (id -> basename) and raw/.
Dependencies: librosa and the packages used by master_expansion.py.
"""
import argparse
import hashlib
import json
import math
import os
import subprocess
from pathlib import Path

for key in ('OPENBLAS_NUM_THREADS', 'OMP_NUM_THREADS', 'NUMBA_NUM_THREADS', 'MKL_NUM_THREADS'):
    os.environ[key] = '1'

import imageio_ffmpeg
import librosa
import numpy as np
import soundfile as sf
from scipy import signal
from master_expansion import RATE, circular_filter, db, level, metrics, true_peak

HERE = Path(__file__).resolve().parent
MUSIC = HERE.parent / 'Music'
NAMES = json.loads((HERE / 'prompts200.json').read_text()).keys()
CEILING = -3.7
IMPORT = """[remap]

importer="oggvorbisstr"
type="AudioStreamOggVorbis"

[deps]

[params]

loop=true
loop_offset=0
bpm=0
beat_count=0
bar_beats=4
"""


def edit(x, rate):
    """Compare local timbre, harmonic content and beat envelope at matching bar offsets."""
    mono = signal.resample_poly(x.mean(axis=1), 12000, rate)
    hop = 120
    mel = librosa.feature.melspectrogram(y=mono, sr=12000, n_fft=1024, hop_length=hop, n_mels=48)
    power = librosa.power_to_db(mel)
    flux = librosa.onset.onset_strength(S=power, sr=12000, hop_length=hop, n_fft=1024)
    bpm, frames = librosa.beat.beat_track(onset_envelope=flux, sr=12000, hop_length=hop, trim=False)
    bpm = float(np.atleast_1d(bpm)[0])
    duration = len(x) / rate
    span = int(round(6000 / bpm))
    # Each feature is centred on the join. Measure two beats in either direction.
    def extract(f):
        region = mel[:, f-2*span:f+2*span]
        spectrum = 10*np.log10(region.mean(axis=1) + 1.e-8)
        pulse = np.log1p(flux[f-2*span:f+2*span])
        rhythm = np.convolve(pulse, np.ones(5)/5, mode='same')
        amp = 10*np.log10(region.mean(axis=0).reshape(4, span).mean(axis=1) + 1.e-8)
        return spectrum, rhythm, amp

    edges = {i:extract(f) for i,f in enumerate(frames)
             if 2*span < f < len(flux)-2*span and (f < 1450 or f >= 100*duration-1450)}
    options = []
    for i,(sa,ra,aa) in edges.items():
        for j,(sb,rb,ab) in edges.items():
            a, b = int(frames[i]), int(frames[j])
            seconds = (b-a)*.01
            if (j-i)%4 or seconds < max(62, duration*.72):
                continue
            err = (np.mean((sa-sb)**2) + .6*np.mean((aa-ab)**2) + 38*np.mean((ra-rb)**2)
                   + .32*(duration-seconds) + (4 if (j-i)%8 else 0) + (2 if (j-i)%16 else 0))
            options.append((float(err), a, b, j-i))
    score, a, b, count = min(options)
    # At the seam the sample after the last frame is its real neighbour from
    # the take. Over the following beat, ease back to the head of the loop.
    i, j = round(a*rate/100), round(b*rate/100)
    n = round(rate*span/100)
    wave = x[i:j].copy()
    tail = x[j:j+n]
    theta = (.5-.5*np.cos(np.linspace(0, np.pi, n)))[:,None] * (np.pi/2)
    ca, cb = np.cos(theta), np.sin(theta)
    corr = max(0., np.sum(tail * wave[:n])/np.sqrt(np.sum(tail**2)*np.sum(wave[:n]**2)))
    wave[:n] = (ca*tail + cb*wave[:n]) / np.sqrt(1.+2*corr*ca*cb)
    return wave, dict(bpm=round(bpm,2), start=a/100, end=b/100, beats=count, wrap=span/100, cost=round(score,2))


def encode(x, path):
    subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), '-v','error','-y',
                    '-f','f32le','-ar',str(RATE),'-ac','2','-i','pipe:0',
                    '-map_metadata','-1','-c:a','libvorbis','-q:a','5.5', str(path)],
                   input=x.astype('<f4').tobytes(), check=True,
                   creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    return sf.read(path, always_2d=True)[0]


def bridge(name, wave, rate, start):
    """Carry the last beat into the breakdown with a filtered, decaying stereo echo."""
    transition = {
        'final_stock': (60.0, 4*60/168, .98, .62),
        'victory_ceremony': (60.04, 1., .75, .47),
        'rising_master': (60.0, 2*60/156, .58, .38),
    }.get(name)
    if transition is None:
        return
    point, delay, length, mix = transition
    i = round((point-start)*rate)
    n, m, d = round(length*rate), round(.24*rate), round(delay*rate)
    source = wave[i-m-d:i+n-d]
    tone = signal.butter(2, [140,5200], btype='bandpass', fs=rate, output='sos')
    echo = signal.sosfilt(tone, source, axis=0)
    env = np.r_[np.sin(np.linspace(0,np.pi/2,m))**2, np.cos(np.linspace(0,np.pi/2,n))**2]
    wave[i-m:i+n] += echo * (env*mix)[:,None]


def master(name, source, work):
    x, rate = sf.read(source, always_2d=True, dtype='float32')
    assert x.shape[1] == 2 and rate == 48000
    wave, edit_info = edit(x, rate)
    bridge(name, wave, rate, edit_info['start'])
    wave = circular_filter(wave, rate)
    # Extend both ends periodically before resampling to 44.1 kHz stereo.
    g = math.gcd(RATE, rate)
    padded = np.concatenate([wave[-rate:], wave, wave[:rate]])
    y = signal.resample_poly(padded, RATE//g, rate//g, axis=0)[RATE:-RATE]
    del x, padded, wave
    # Keep the codec seam away from transients. Choose a quiet zero crossing
    # near the start of the existing blend by a circular sample rotation.
    sub = y[:int(.05*RATE)]
    steps = np.abs(np.diff(sub,axis=0)).max(1)
    offset = int(np.argmin(np.abs(sub[:-1]).max(1) + 2*steps))
    y = np.roll(y,-offset,axis=0)
    gain = min(-18.0-level(y,RATE), CEILING-true_peak(y))
    y *= db(gain)
    target = MUSIC / (name+'.ogg')
    out = work / target.name
    decoded = encode(y, out)
    over = true_peak(decoded)-CEILING
    if over > 0:
        gain -= over+.15
        y *= db(-over-.15)
        decoded = encode(y,out)
    result = dict(**metrics(decoded,RATE), **edit_info, gain_db=round(gain,3),
                  rotate_samples=offset, bytes=out.stat().st_size,
                  sha256=hashlib.sha256(out.read_bytes()).hexdigest())
    assert len(y)==len(decoded) and result['clipped_samples']==0
    assert result['true_peak_db'] < -3 and result['quietest_second_db'] > -60
    assert result['max_boundary_step'] < .05
    metadata = Path(str(target)+'.import')
    if not metadata.exists():
        metadata.write_text(IMPORT)
    out.replace(target)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('work',type=Path)
    parser.add_argument('ids',nargs='*')
    args = parser.parse_args()
    files = json.loads((args.work/'sources.json').read_text())
    failures = []
    for name in args.ids or NAMES:
        assert name in NAMES
        print('Editing', name, flush=True)
        try:
            report = master(name,args.work/'raw'/files[name],args.work)
            print(name, json.dumps(report),flush=True)
            (args.work/(name+'.json')).write_text(json.dumps(report,indent=2))
        except Exception:
            import traceback
            traceback.print_exc()
            failures.append(name)
    if failures:
        raise SystemExit('Failed to master: ' + ', '.join(failures))
