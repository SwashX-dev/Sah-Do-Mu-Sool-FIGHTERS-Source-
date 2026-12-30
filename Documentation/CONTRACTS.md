# Engineering contracts

The fixed interfaces between systems. If a contract has to change, change it here first.

## 0. Working rules

- Engine: Godot 4.7.2 stable, GDScript, GL Compatibility renderer. The project is `Source/`. Design canvas 1920x1080, stretch `canvas_items`/`expand` (UI must survive 16:10, 16:9 and 21:9).
- Do **not** use `class_name`. Use `const X = preload("res://...")`. Static typing everywhere. No warnings, no errors in the log.
- Every folder has one owner (section 10). Do not edit files you do not own. Ask for a change in your final message instead.
- Do not run `git commit`, `git add`, `git push`, `git stash` or `git checkout`. The coordinator commits.
- Run Godot only through `Tools/gd.sh` (`import`, `test <script> [args]`, `run ...`). Tests are `extends SceneTree` scripts in `Source/Tests/<area>/test_*.gd` that print `PASS`/`FAIL` lines and `quit(1)` on failure. Never leave a Godot process running.
- Autoloads are reached from `SceneTree` test scripts through `root.get_node("/root/Name")` after one process frame.
- No reference photos, personal data or secrets in the repo. The repo is public.
- Player-facing text: short, plain, competitive tone. No jokes, lore, catchphrases or dialogue.

## 1. Simulation (`Scripts/sim/`)

Pure, deterministic, integer-only. No Nodes, floats, `randf`, dictionaries iterated in unspecified order, or wall-clock time inside `step()`. Constants and the state layout are in `Scripts/sim/sim_const.gd`.

- 1 world px = 256 sub-units, about 1 cm of character height. Kyle is 160 px tall, Noel 173, Kaden 186, Gavin 175, Isaiah 165, Logan 168, Nolan 152, Mason 150, Owen 175 and Jonathan 195. The Afro adds 5 px to the picture of Nolan, not to his hurtbox. +Y is down. Position is the feet centre.
- 60 ticks per second.

`Scripts/sim/match_sim.gd` (`extends RefCounted`):

```gdscript
func setup(cfg: Dictionary, loadouts: Array[Dictionary], arena: Dictionary) -> void
func step(inputs: PackedInt32Array) -> void        # one tick. Clears and refills `events`
var events: Array                                   # [type, fighter, x, y, a, b, c], see sim_const Ev
func save_state() -> PackedInt64Array               # a copy
func load_state(s: PackedInt64Array) -> void
func checksum() -> int                              # 32-bit, identical on every platform
var S: PackedInt64Array                             # live state, read-only for everyone else
var loadouts: Array[Dictionary]
func move_def(i: int) -> Dictionary                 # current move of fighter i, or {}
func debug_boxes(i: int) -> Dictionary              # {hurt:[[x,y,w,h]], hit:[[x,y,w,h]]} world px, for training mode and tests
```

`cfg` (the **match config**, the same dictionary everywhere, JSON-safe):

```
{ "seed": int, "arena": "dojo", "stocks": 3, "time": 420 (seconds, 0 = none), "balanced": false,
  "weapons": true, "weapon_interval": 20, "ultimates": true, "bonuses": true, "friendly_fire": false,
  "mode": "online|solo|local|training", "difficulty": "easy|normal|hard|expert|nightmare",
  "players": [ {"name": "..", "char": "kyle", "rarity": "standard", "kind": "human|cpu|remote", "local_slot": 0,
                 "team": 0, "difficulty": "normal", "gear": {}} ] }
```

- Two to six players (`C.MAX_FIGHTERS`). `team` 0 means everyone for themselves, equal numbers from 1 to 3 are allies. At least two sides are needed.
- `balanced` turns rarity off. `bonuses: false` turns off everything bought that changes a match, and keeps the looks.
- `difficulty` of a player applies to that computer opponent.
- `gear` maps `outfit weapon skin animation style attribute effect victory banner` to item ids from `Data/shop.json`. A missing key means the fighter's default.
- `sim.are_allies(a, b)`, `sim.can_damage(a, b)` and `sim.is_winner(i)` answer team questions. `H.WINNER` is one winning slot, `H.WINNER_TEAM` the winning team, 0 without teams and -1 for a draw.

`step()` must average under 0.25 ms with two fighters. A rollback of 8 ticks has to fit in one frame.

Weapon spawns use arena solids and platforms. There are four weapon classes: `staff`, `dual_swords`, `batons` and `sword`. Each class that a fighter in the match uses has its own location and clock, in the order of the players. `sim.pickup_kind(slot)` names the class of a site. Fighters can pick up only their own class. Each site grants one pickup to the nearest eligible claimant, breaking ties by slot. Combat inputs can interrupt the 14-tick pickup animation. All locations and timers, the weapon class offset and each draw origin travel with the rollback snapshot.

`F.DURABILITY` counts down while a weapon is in use, and `Ev.WEAPON_BREAK` marks its end. A dropped weapon keeps its remaining time. `sim.dropped_weapons()` lists what lies on the ground.

## 2. Character definition (`Characters/<Name>/character.json`)

One directory per character. `Content` discovers every directory at launch, so adding a character needs no code change. `id` is lowercase.

```
{ "schema": 1, "id": "kyle", "name": "Kyle", "order": 1, "starter": false,
  "height_cm": 160, "height_label": "5'3\" / 160 cm",
  "description": "..", "style": "..", "signature": {"name": "..", "text": ".."},
  "stats": {"speed":4,"power":3,"jump":4,"agility":5,"weight":2,"defense":3,"attack_speed":6,"recovery":4,"knockback":3,"stamina":4,"reach":2},
  "theme": {"primary":"#..","accent":"#.."},
  "hurtboxes": {"stand":[[x,y,w,h]..], "crouch":[..], "air":[..], "down":[..]},   # px, relative to the feet, facing right
  "movement": { optional per-character overrides },
  "moves": { "<move id>": MOVE },
  "combo": ["light1","light2","light3"],
  "ai": {"range": px, "aggression": 0..100, "air": 0..100, "prefer": ["special_s", ..]},
  "sfx": {optional overrides}, "vfx": {"trail": "#..", "hit": "hand|foot|heavy"},
  "belt": {"color": "#141414", "edge": "#3a3a3a", "length_px": 46, "width_px": 7},
  "ability_preview": ["special_n","special_s","special_u","special_d"] }
```

Move ids: `light1 light2 light3 light_side light_up light_down heavy_side heavy_up heavy_down air_n air_f air_b air_u air_d special_n special_s special_u special_d grab throw_f throw_b throw_u throw_d`.

MOVE:

```
{ "name": "Quick Backfist", "anim": "light1", "total": ticks, "iasa": ticks,
  "keys": [[tick, frame], ..],            # which drawn frame shows from which tick
  "hits": [ {"from":t,"to":t,"box":[x,y,w,h],"dmg":tenths,"angle":deg,"base_kb":n,"growth":n,"hitstun":n,"group":0,"kind":"hand|foot|heavy"} ],
  "motion": [ {"at":t,"vx":px_per_s,"vy":px_per_s,"set":true} ],
  "cancel": {"from":t,"into":["light2"]}, "charge": {"max": ticks, "dmg": pct, "kb": pct},
  "invuln": [from,to], "counter": [from,to], "land_cancel": bool, "landing_lag": ticks, "cooldown": ticks,
  "stamina": n, "trail": "hand|foot|none", "extra": {} }
```

Attack speed is already designed into each character's frames. The attack-speed star only scales the part of a move outside its key contact pose, so Kyle's strikes stay readable.

`Data/stat_curves.json` maps 1 to 6 stars to numbers. Power has a seventh value for Master George. `Scripts/sim/loadout.gd` compiles `character.json + rarity + balanced` into the integer dictionary the simulation reads. `Content.loadout()` is the only entry point. `Content.loadouts_for(cfg)` compiles all players of a match, with gear.

`Data/weapons.json` holds how long each weapon lasts, its damage, knockback and speed, and the weapon specialties. `Data/shop.json` holds every item and price, `Data/crates.json` the crates, tokens, guarantees and refunds, and `Data/rarities.json` the twelve rarities. [COSMETICS.md](COSMETICS.md) is written from these files.

## 3. Sprites (`Characters/<Name>/sprites/`)

- A separate `weapon.webp` and `weapon.json` hold the painted `draw`, `armed` and `armed_run` poses at the same scale. See [weapon poses](ADDING_A_CHARACTER.md#weapon-poses). Kaden's also holds his painted sword attacks. Frames with `baked_weapon` already contain the weapon, so nothing is drawn over them.
- `Assets/Outfits/<id>/<outfit>/` holds a repainted copy of each atlas with the same layout, so all rectangles, pivots and knots stay valid. `Scripts/match/outfit.gd` swaps the texture.
- `atlas_0.webp`, `atlas_1.webp`.. plus `sprites.json`. Animation names and frame counts are in `Animations/catalog.json`.
- `sprites.json`:

```
{ "schema": 1, "px_per_unit": 2.4,                 # art pixels per world px
  "anims": { "idle": [ {"atlas":0,"rect":[x,y,w,h],"pivot":[px,py],"belt":[bx,by,deg],"back":false} , .. ] } }
```

  `pivot` is the feet-centre point inside `rect` (art px). For airborne frames it is where the feet centre would be if the body stood at its hip height. `belt` is the knot position inside `rect` and its rotation. `back: true` means the knot faces away from the camera, so the belt tails draw behind the body.
- Art never contains hanging belt tails. `Scripts/match/belt.gd` simulates and draws them.
- `portraits/select.webp` (tall key art, transparent, about 900x1200), `portraits/bust.webp` (512x512, transparent), `portraits/icon.webp` (256x256, transparent, head only).

## 4. Arena definition (`Arenas/<Name>/arena.json`)

```
{ "schema":1, "id":"dojo", "name":"Sah Do Mu Sul • O'Fallon", "order":0, "description":"..",
  "solids": [[x,y,w,h]], "platforms": [[x,y,w]], "ledges": [[x,y,dir]],   # world px, stage centre at x=0, main floor top at y=0
  "blast": [left,top,right,bottom], "camera": [left,top,right,bottom], "spawns": [[x,y],..], "respawn": [x,y],
  "music": "dojo",
  "layers": [ {"file":"sky.webp","parallax":0.05,"offset":[x,y],"scale":1.0,"z":-100,"drift":[vx,0],"blend":"mix|add"} ],
  "stage_art": [ {"file":"floor.webp","offset":[x,y],"scale":1.0,"z":0} ],
  "ambient": [ {"kind":"petals|snow|fireflies|embers|mist|rain|leaves","rate":n,"color":"#.."} ],
  "light": {"tint":"#..","key":[x,y],"shadow":0..1} }
```

## 5. Match presentation (`Scripts/match/`)

- `match_view.tscn` / `match_view.gd` runs a match. `App.start_match(cfg, session)` instances it. It emits `finished(result: Dictionary)` and `quit_requested()`.
- `result`: `{"mode","winner": slot or -1,"winner_team","local_slot","duration_ticks","reason":"stocks|time|disconnect|forfeit|no_contest","difficulty","players":[{"name","char","rarity","kos","falls","damage","hits","max_combo","stocks"}]}`. `damage` is whole percent. A `no_contest` (the two games stopped matching) has no winner, pays nothing and is not counted.
- The view reads `sim.S` and `session.poll_events()`. It never writes to the simulation. It interpolates between ticks for high refresh rates.
- `Scripts/match/fighter_view.gd` can also be used by the UI for live previews: `setup(char_id, rarity_id)`, `play(anim, loop)`, `play_move(move_id)`, `set_player_color(c)`.

**Session** interface (local and rollback sessions are interchangeable):

```gdscript
func start(sim: RefCounted, cfg: Dictionary) -> void
func advance(local_inputs: PackedInt32Array) -> int   # call once per physics tick, returns ticks simulated (0 = waiting for the peer)
func poll_events() -> Array                            # each event once, even if the ticks were re-simulated
func status() -> Dictionary                            # {"ping","rollback","stalled","quality","desync"}
func finish() -> void
```

`Scripts/match/local_session.gd` handles solo, local and training. `Networking/rollback_session.gd` handles online matches of two players. `Networking/multi_session.gd` handles online matches with more players or with computer opponents, which the host controls.

## 6. AI (`Scripts/ai/ai_brain.gd`)

`func setup(slot: int, difficulty: String, seed: int)` and `func think(sim: RefCounted) -> int` (input bits for this tick). It reads only `sim.S`, the loadouts and the arena. It must not cheat: reaction delay comes from reading a delayed copy of the opponent.

## 7. Online

Room code: 6 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`. WebRTC data channels, peer to peer. Signaling needs no server of ours: encrypted messages over public MQTT brokers, with a self-hosted WebSocket server (`Multiplayer Server/`) as an option. TURN credentials are optional configuration in `Networking/network_config.json`. Handshake checks game version, protocol version and `Content.content_hash()`.

A room holds up to six slots, with the host in slot 0. Every guest has one connection to the host, and the host passes messages on with the true sender. The host adds and changes computer opponents and teams with `Net.add_cpu`, `Net.set_cpu`, `Net.remove_cpu` and `Net.set_team`. A lounge room is created with `Net.create_room({"lounge": true})` and uses `Net.send_lounge` and `Net.lounge_message` instead of matches.

`Net.lobby`: `{"code","host_slot":0,"settings":{"stocks","time","arena","balanced","weapons","weapon_interval"},"players":[{"slot","name","char","rarity","ready","connected"}]}`.

Arena choice: `settings.arena_mode` is `host`, `vote` or `random`. `arena_pool` (`all`, `favorites`, `custom`, `competitive`), `arena_list`, `arena_fresh`, `arena_count` (0 or 3) and `vote_time` decide what a vote offers and a draw can pick. When everybody is ready, `Net.arena_vote_opened` fires, players call `Net.cast_arena_vote(id, done)`, and `Net.arena_vote_closed(id)` names the winner, or "" when the vote was stopped. Every player checks the winner against the votes and a number the host committed to beforehand.

Co-op: `Net.host_coop(options)` opens a room for two, `Net.set_coop(options)` changes what is played next, `Net.send_coop(message)` reaches the partner. Options are checked by `Scripts/coop/coop_rules.gd`, which also builds the match on both sides. A lost partner has 45 seconds to come back. After that `Net.coop_partner_lost` fires, the match stands still, and `Net.continue_coop_alone(difficulty)` or `Net.leave_room()` decides.

## 8. UI (`UI/`)

- `UI/Main.tscn` is the boot scene. Screen ids: `boot title menu online lobby select battle results collection crates shop lounge tutorial training stats settings credits`. Each is `UI/Screens/<id>.tscn` whose root script has `func enter(args: Dictionary)` and `func leave()`.
- Shared look: `UI/theme/` (`ui_theme.gd` palette, fonts, styles and helpers). Full keyboard, mouse and gamepad navigation on every screen.
- Selection flow: `select` receives `{"mode","slots"}` and builds a match config.

## 9. Profile (`Scripts/meta/`)

- Services that spend or pay coins copy `Save.profile`, change it, and put the copy back when `Save.commit()` fails. The result is saved before any animation shows it.
- `Economy` owns match rewards and crates, `shop_service.gd` the shop, `Scripts/lounge/` the tables, and `Scripts/tutorial/progress.gd` the tutorial reward. The interface never changes coins itself.
- Purchases, crates and bets have ids, so repeating a request never pays or charges twice.
- Before a profile from an older version is changed, a copy is kept as `profile.sav.pre-1.1.1`.
- The Velvet Lounge draws cards and numbers on the host. Each player's own game books only results it can check. No real money is involved.

## 10. Ownership

| Owner | Files |
| --- | --- |
| SIM | `Scripts/sim/`, `Scripts/core/content.gd`, `Characters/*/character.json`, `Arenas/*/arena.json` collision fields, `Data/stat_curves.json`, `Data/rarities.json`, `Tests/sim/` |
| NET | `Networking/`, `Multiplayer Server/`, `Tests/net/` |
| META | `Scripts/meta/`, `Scripts/lounge/`, `Scripts/tutorial/`, `Scripts/core/settings.gd`, `Scripts/core/controls.gd`, `Data/economy.json`, `Data/crates.json`, `Data/shop.json`, `Tests/meta/`, `Tests/shop/`, `Tests/lounge/`, `Tests/tutorial/` |
| AI | `Scripts/ai/`, `Tests/ai/` |
| VIEW | `Scripts/match/`, `Assets/VFX/`, arena rendering, `Tests/match/` |
| UI-SHELL | `UI/` except the files listed for UI-SELECT |
| UI-SELECT | `UI/Screens/select*`, `UI/Screens/crates*`, `UI/Screens/collection*`, `UI/Screens/results*`, `UI/hud/`, `UI/widgets/stars*`, `UI/widgets/rarity*` |
| AUDIO | `Audio/`, `Tools/audio/` |
| PLATFORM | `.github/`, `Tools/build/`, `Source/export_presets.cfg`, `Scripts/update/`, `README.md`, `CHANGELOG.md`, `Documentation/` except this file |
| ART | `Characters/*/sprites/`, `Characters/*/portraits/`, `Arenas/*/*.webp`, `Assets/UI/`, `Assets/Branding/` |
