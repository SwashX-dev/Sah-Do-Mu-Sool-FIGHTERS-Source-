# Audio generation

Every sound and track in `Source/Audio` is synthesised by these scripts. No samples. Needs Python 3 with numpy, scipy, soundfile, matplotlib, and ffmpeg.

```
python Tools/audio/make_sfx.py [name ...]      # Source/Audio/SFX
python Tools/audio/make_music.py [track ...]   # Source/Audio/Music, base stem plus <track>_intensity
python Tools/audio/set_loops.py                # loop=true in the .import files
Tools/gd.sh import
python Tools/audio/analyze.py sfx|music <dir>  # loudness, peaks, onsets, loop points, spectrograms
Tools/gd.sh test res://Tests/audio/test_audio.gd
```

`dsp.py` holds filters, reverb, dynamics and metering. `instruments.py` holds the drums, gongs, strings and winds. Output is repeatable: all noise is seeded.
Loudness targets per sound are in `SPEC` (`make_sfx.py`). Mix levels are in `BUS`, section levels in `DYN` (`make_music.py`).
