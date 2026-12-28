"""Edit saved Sound WAVs into game loops; create Nolan's beep from existing SFX.

No composition, network requests, playback or engine invocation. Requires numpy,
scipy, soundfile and pyloudnorm. See README111.md for provenance and review limits.
Inputs: scratch manifest (id/files), analysis JSON (tracked beat times), work dir.
Only the four named new OGGs and nolan_censor_1.wav can be written to the game.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import subprocess
from pathlib import Path

os.environ['OPENBLAS_NUM_THREADS'] = '1'
os.environ['OMP_NUM_THREADS'] = '1'
import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy import signal
import imageio_ffmpeg

NAMES = ('ember_court', 'neon_current', 'cloud_temple', 'jade_wind')
RATE = 44100
TARGET_LUFS = -18.0
CEILING_DB = -3.7  # 1.5 dB intensity lift still leaves over 2 dB before clipping.


def db(value):
    return 10 ** (value / 20)


def true_peak(x):
    maximum = 0.0
    for start in range(0, len(x), RATE):
        chunk=x[max(0,start-32):min(len(x),start+RATE+32)]
        maximum=max(maximum,float(np.abs(signal.resample_poly(chunk,4,1,axis=0)).max()))
    return float(20 * np.log10(maximum + 1e-12))


def level(x, sr):
    return float(pyln.Meter(sr).integrated_loudness(x))


def boundary_feature(x, sr, at, duration):
    s = x[round(at*sr):round((at+duration)*sr)].mean(axis=1)
    f, power = signal.welch(s, sr, nperseg=2048)
    bands = np.geomspace(80, 12000, 18)
    energy = np.array([power[(f >= a) & (f < b)].sum() for a, b in zip(bands[:-1], bands[1:])])
    shape = np.log(energy + 1e-12)
    shape -= np.mean(shape)
    return shape, 20 * np.log10(np.sqrt(np.mean(s*s)) + 1e-12)


def loop_edit(x, sr, beats):
    """Find related bar phases, then wrap one beat of real tail onto the opening.

    Both the duration and beat grid are retained. The first output sample follows
    the final sample in the source; the blend changes arrangements over one beat.
    This checks numerical continuity, not musical/auditory approval.
    """
    candidates = []
    for first in range(4, min(20, len(beats))):
        for last in range(first+16, len(beats)-2, 16):
            start, end = beats[first], beats[last]
            length = end-start
            overlap = min(beats[first+1]-start, beats[last+1]-end)
            if not 68 <= length <= 86 or end+overlap > len(x)/sr-0.05:
                continue
            a, al = boundary_feature(x, sr, start, overlap)
            b, bl = boundary_feature(x, sr, end, overlap)
            score = float(np.mean((a-b)**2) + 0.12*(al-bl)**2 + 0.008*(86-length))
            candidates.append((score, start, end, overlap))
    if not candidates:
        raise ValueError('No supported beat-aligned loop region')
    score, start, end, overlap = min(candidates)
    a, b, n = round(start*sr), round(end*sr), round(overlap*sr)
    y = x[a:b].copy()
    u = np.linspace(0, 1, n)[:, None]
    # Raised-cosine equal-power crossfade; zero slope at both blend ends.
    progress = 0.5-0.5*np.cos(np.pi*u)
    y[:n] = x[b:b+n]*np.cos(progress*np.pi/2) + y[:n]*np.sin(progress*np.pi/2)
    return y, dict(source_start=start, source_end=end, wrap_seconds=overlap, spectral_match_score=score)


def circular_filter(x, sr):
    pad = min(sr*2, len(x))
    padded = np.concatenate([x[-pad:], x, x[:pad]])
    sos = signal.butter(2, 30, btype='highpass', fs=sr, output='sos')
    return signal.sosfiltfilt(sos, padded, axis=0)[pad:-pad]


def peak_control(x, sr):
    """Transparent attenuation only; no boost beyond the requested loudness.

    Dense tracks may reach the target directly; sparse tracks keep their natural
    transients and sit a little lower rather than be heavily compressed.
    """
    gain = min(TARGET_LUFS-level(x, sr), CEILING_DB-true_peak(x))
    return x*db(gain), gain


def metrics(x, sr):
    rms = np.sqrt(np.mean(x[:len(x)//sr*sr].reshape(-1,sr,x.shape[1])**2, axis=(1,2)))
    return dict(seconds=round(len(x)/sr, 6), sample_rate=sr, channels=x.shape[1],
                lufs=round(level(x,sr), 3), true_peak_db=round(true_peak(x), 3),
                max_boundary_step=float(np.abs(x[0]-x[-1]).max()),
                clipped_samples=int(np.sum(np.abs(x)>=1.0)),
                quietest_second_db=round(float(20*np.log10(rms.min()+1e-12)), 3))


def write_ogg(path, x):
    temporary=path.with_suffix('.encoding.ogg')
    result=subprocess.run([imageio_ffmpeg.get_ffmpeg_exe(), '-v','error','-y',
                           '-f','f32le','-ar',str(RATE),'-ac','2','-i','pipe:0',
                           '-map_metadata','-1','-c:a','libvorbis','-q:a','4',str(temporary)],
                          input=x.astype('<f4').tobytes(),capture_output=True,
                          creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
    if result.returncode:
        raise RuntimeError(result.stderr.decode('utf8',errors='replace'))
    temporary.replace(path)


def make_beep(audio_dir, work_dir):
    """Extract a single stable period from a filtered existing woodblock tick.

    Repeating that supplied waveform makes a neutral censorship bleep. There is
    no oscillator, recorded voice, word or speech source anywhere in this edit.
    """
    source = audio_dir/'SFX/reel_tick_1.wav'
    x, sr = sf.read(source, always_2d=True)
    mono = x.mean(1)
    f, p = signal.welch(mono, sr, nperseg=min(4096, len(mono)))
    band = (f>950)&(f<1400)
    frequency = f[band][np.argmax(p[band])]
    sos = signal.butter(4, [frequency-75,frequency+75], btype='bandpass',fs=sr,output='sos')
    tone = signal.sosfiltfilt(sos, mono)
    crossings = np.flatnonzero((tone[:-1]<=0)&(tone[1:]>0))
    pairs = [(int(a),int(b)) for a,b in zip(crossings[:-1],crossings[1:])
             if sr/1450 < b-a < sr/900 and a > sr*.015]
    a,b = max(pairs,key=lambda pair: np.mean(tone[pair[0]:pair[1]]**2))
    cycle = tone[a:b].copy()
    # Remove any tiny cycle endpoint bias before repetition, keeping its timbre.
    cycle -= np.linspace(cycle[0], cycle[-1], len(cycle))
    cycle /= np.abs(cycle).max()
    n = round(sr*.95)
    y = np.tile(cycle, math.ceil(n/len(cycle)))[:n]
    env = np.ones(n)
    edge = round(sr*.018)
    env[:edge] = np.sin(np.linspace(0,np.pi/2,edge))**2
    env[-edge:] = env[:edge][::-1]
    y = (y*env)[:, None]
    y *= db(-18.0-level(y,sr))
    y *= min(1.0,db(-10.0-true_peak(y)))
    path = audio_dir/'SFX/nolan_censor_1.wav'
    sf.write(path,y,sr,subtype='PCM_16')
    decoded, sr = sf.read(path,always_2d=True)
    result = metrics(decoded,sr)
    result.update(source='SFX/reel_tick_1.wav', operation='bandpass, extract/repeat one period, envelope, gain',
                  derived_frequency_hz=round(sr/len(cycle),3), bytes=path.stat().st_size)
    sf.write(work_dir/'nolan_censor-final.wav',decoded,sr,subtype='PCM_16')
    return result


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('manifest',type=Path)
    parser.add_argument('analysis',type=Path)
    parser.add_argument('work_dir',type=Path)
    args=parser.parse_args()
    audio_dir=Path(__file__).resolve().parents[1]
    args.work_dir.mkdir(parents=True,exist_ok=True)
    manifests=json.loads(args.manifest.read_text())
    analysis=json.loads(args.analysis.read_text())
    report={}
    for name in NAMES:
        print('Mastering',name,flush=True)
        t=next(v for v in manifests if v['id']==name)
        x,sr=sf.read(next(f['path'] for f in t['files'] if f['kind']=='audio/wav'),always_2d=True)
        y,edit=loop_edit(x,sr,analysis[name]['beats'])
        y=circular_filter(y,sr)
        divisor=math.gcd(sr,RATE)
        # Extend periodically before resampling to keep the loop edge intact.
        pad=sr
        y=signal.resample_poly(np.concatenate([y[-pad:],y,y[:pad]]),RATE//divisor,sr//divisor,axis=0)[RATE:-RATE]
        y,gain=peak_control(y,RATE)
        path=audio_dir/'Music'/f'{name}.ogg'
        write_ogg(path,y)
        decoded,rate=sf.read(path,always_2d=True)
        # Lossy encoding can add peaks. Correct conservatively from the master.
        overshoot=true_peak(decoded)-CEILING_DB
        if overshoot>0:
            gain-=overshoot+.05
            y*=db(-overshoot-.05)
            write_ogg(path,y)
            decoded,rate=sf.read(path,always_2d=True)
        report[name]=dict(**metrics(decoded,rate),**edit,gain_db=round(gain,3),bytes=path.stat().st_size)
        sf.write(args.work_dir/f'{name}-final.wav',decoded,rate,subtype='PCM_16')
        sf.write(args.work_dir/f'{name}-join.wav',np.concatenate([decoded[-rate*3:],decoded[:rate*3]]),rate,subtype='PCM_16')
        print(name,json.dumps(report[name]),flush=True)
        # Import settings only. The centralized Godot import creates cache/UIDs.
        imp=Path(str(path)+'.import')
        if not imp.exists():
            imp.write_text('[remap]\n\nimporter="oggvorbisstr"\ntype="AudioStreamOggVorbis"\n\n[deps]\n\n[params]\n\nloop=true\nloop_offset=0\nbpm=0\nbeat_count=0\nbar_beats=4\n')
    report['nolan_censor']=make_beep(audio_dir,args.work_dir)
    print('nolan_censor',json.dumps(report['nolan_censor']),flush=True)
    (args.work_dir/'mastering-report.json').write_text(json.dumps(report,indent=2))


if __name__=='__main__':
    main()
