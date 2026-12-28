# Legacy soundtrack

The soundtrack contains 23 selectable pieces. The twelve new instrumental cues occupy 19,490,654 bytes and run for 16 minutes 32.86 seconds per cycle. The eleven earlier tracks keep their original mixes. The four adaptive arrangements still include their synchronized intensity layers.

| Title | Automatic use | Duration | ID |
| --- | --- | ---: | --- |
| Legacy | Main menu | 1:28 | legacy |
| First Steps | Chapter 1 | 1:23 | first_steps |
| Friendly Rivalry | Chapter 2 | 1:21 | friendly_rivalry |
| The Championship | Chapter 3 | 1:27 | the_championship |
| Evening Practice | Dojo hub | 1:30 | evening_practice |
| Instructor's Trial | Boss encounter | 1:26 | instructors_trial |
| Crimson Authority | Master George | 1:30 | crimson_authority |
| Rising Master | Young George | 1:12 | rising_master |
| High Honor | Natalie | 1:19 | high_honor |
| Final Stock | Last life in ordinary combat | 1:14 | final_stock |
| Victory Ceremony | Results | 1:12 | victory_ceremony |
| Midnight Training | Training | 1:31 | midnight_training |

## In the game

Open **Settings → Audio**. The music slider applies independently of effects. The soundtrack rows also work from the pause menu.

- **Automatic** follows screens and encounters. Master George keeps his theme through the last life. Standalone training and story fights retain their own scores. The original arena pairs still alternate across ordinary matches.
- **Now playing** shows the title. Choose a track to play it. A manual choice in Automatic enters **Repeat track**.
- **Play in order** and **Shuffle** crossfade near the end of each piece. Shuffle plays each cue once per cycle. Previous goes back through listening history and Next retraces those steps.
- **Playback** pauses or resumes only the music. Choosing another track resumes the music. The music volume persists in Settings. Playback choices last until you change them or close the game. Returning to Automatic restores the appropriate screen or encounter.

## Implementation and sources

The Sound plugin generated the twelve original stereo recordings for this game. The prompts are in [prompts200.json](SourceNotes/prompts200.json). No third-party songs, recordings or speech were used as inputs. Source WAVs and private continuation data remain outside the game project.

[master_legacy.py](SourceNotes/master_legacy.py) edits the saved WAVs. It scores possible loop points by timbre, level and rhythmic similarity at corresponding beat positions. A one-beat crossfade folds the real tail into the head. Short filtered echoes connect three breakdowns. Filtering and resampling use periodic padding. The compressed mixes are 44.1 kHz stereo Vorbis with loop offset zero. Gain targets −18 LUFS where peak headroom allows. [masters200.json](SourceNotes/masters200.json) records timings, loudness, decoded peaks, sample counts for clipping, and checksums. Beat estimates are for editing and can reflect a subdivision of the musical pulse.

The catalog defines the playable order and encounter rules. The director uses two music players, threaded loading and equal-power fades. The old scene's score keeps playing while a new one loads. Rapid track requests supersede pending requests. A dedicated random generator keeps shuffling independent of the simulation.

[The audio suite](../Tests/audio/test_audio.gd) checks all original sounds and mixer behavior, imported cues, game routes, crossfading, shuffle, playback controls, and separate size limits for the original and additional assets. [The source check](../Tests/audio/test_sources.gd) decodes every Ogg directly, verifies loop metadata and uniqueness, and checks independent volume and UI actions. Both can run headlessly with the Dummy audio driver.
