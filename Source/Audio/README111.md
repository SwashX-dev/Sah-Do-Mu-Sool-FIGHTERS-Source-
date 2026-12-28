# Audio additions for 1.1.1

Four original instrumental cues were generated with the Sound plugin on 2026-12-27. Their prompts are preserved in `SourceNotes/prompts111.json`. They use the existing soundtrack's Korean percussion, plucked strings and flute palette, with light electronic support where appropriate.

| Arena music family | Existing cue | New cue |
| --- | --- | --- |
| dojo | dojo | Ember Court (`ember_court`) |
| rooftop | rooftop | Neon Current (`neon_current`) |
| temple | temple | Cloud Temple (`cloud_temple`) |
| forest | forest | Jade Wind (`jade_wind`) |

The saved 90-second Sound WAV originals and their matching continuation files stay outside the game project. No protected recording, external music download or speech source was used. All pre-existing audio assets are preserved byte-for-byte. Only the new loop masters are included in the game.

## Runtime integration

Call `AudioDirector.play_arena_music(arena_id, arena.music)` once per match build. Each existing `music` field selects a pair in `ARENA_PLAYLISTS`. Successive matches in the same family alternate the old and new cue, including when the arena ID changes. This works across the 22-arena expansion without a separate arena-ID mapping. The first cue varies by arena ID; selection uses no simulation RNG and writes no profile data. A valid custom track is preserved; missing custom music falls back to the dojo family.

Direct `play_music()` remains idempotent, so menus and results behave as before. Existing Music/SFX sliders, positional SFX buses, ducking and crossfades apply. Original stage tracks retain synchronized intensity stems. New cues use a single mix with a gradual 1.5 dB last-stock lift.

## Nolan's censorship effect

At the confirmed shout/shockwave presentation event, call:

```gdscript
AudioDirector.play_sfx(&"nolan_censor", {"x": world_x})
```

`SFX/nolan_censor_1.wav` is a 0.95-second neutral bleep edited entirely from the existing `reel_tick_1.wav`: narrow bandpass, extract one period, repeat, round off the attack/release and reduce level. There is no recorded speech, voice, hidden word or uncensored audio layer. No new oscillator or speech generator is involved. One simultaneous voice and a 700 ms cooldown avoid stacked tones; pitch jitter is disabled. The cue briefly lowers music by 5 dB rather than relying on excessive beep volume. Route it through confirmed presentation events so rollback does not retrigger the effect.

## Mastering and validation

`SourceNotes/master_expansion.py` edits the saved Sound recordings. It chooses matching bar phases from detected beats, folds one beat of continuing tail across the opening using a smooth crossfade, removes subsonic energy, resamples periodically to 44.1 kHz stereo and encodes Vorbis quality 4. The target is -18 LUFS with a conservative -3.7 dBTP ceiling; transient-rich cues may sit lower to preserve their attacks. The 1.5 dB intensity lift retains headroom. Godot `.import` metadata enables looping from zero. SourceNotes is excluded from game imports with `.gdignore`.

Run the game's audio suite through the project's isolated `qa111.py` wrapper, using its headless Dummy audio driver. It covers imported loops, original intensity stems, the new intensity lift, crossfades, all current arena metadata, a 22-selection rotation, missing/custom music, single-voice beep routing/cooldown and duck recovery. The expanded total compressed audio budget is 30 MB.

Listening limitation: the internal audio-input channel in the implementation session reports that audio input is unsupported. No audio was played on the machine, and no auditory review is claimed. Decoding, levels, silence, loop-boundary continuity and runtime behavior are tested numerically; instrument/melody quality, absence of unintended vocalization and musical seam quality still need an internal or human listening pass.
