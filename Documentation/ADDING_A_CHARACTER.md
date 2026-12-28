# Adding a character

The game discovers each fighter’s folder in `Source/Characters/` at launch. The folder supplies the base moves and art. A unique weapon or ultimate also needs combat logic and tests. See [Contracts](CONTRACTS.md), sections 2 and 3.

## 1. Copy an existing fighter

Copy `Source/Characters/Noel/` to `Source/Characters/<Name>/` and change these fields in `character.json` first:

- `id`: lowercase and unique. Saves and online play use it, so never change it after a release.
- `name`: the same as the folder name.
- `order`: position on the selection screen.
- `height_cm`, `height_label`, `description`, `style`, `signature`, `theme`.
- `stats`: whole stars from 1 to 6. Only Master George has seven, in power. `Source/Data/stat_curves.json` turns them into numbers.

## 2. Draw the sprites

Animation names and frame counts are in `Source/Animations/catalog.json`. Put these files in the fighter's folder:

| File | Contents |
| --- | --- |
| `sprites/atlas_0.webp`, `atlas_1.webp`, ... | The frames, facing right, transparent |
| `sprites/sprites.json` | For each frame: atlas, rectangle, pivot (centre of the feet) and belt knot |
| `portraits/select.webp` | About 900 x 1200, transparent |
| `portraits/bust.webp` | 512 x 512, transparent |
| `portraits/icon.webp` | 256 x 256, head only, transparent |

The first two rows can be built from drawn sheets. Put grids of poses on a flat green or magenta background in `ArtSource/Characters/<Name>/`, each with a small JSON file that names its cells, then run:

```
python Tools/art/build_sprites.py <Name>
```

It removes the background, finds the feet and the belt knot, scales every pose to `height_cm` and packs the atlases. The file formats are described at the top of the script. The ten existing fighters in `ArtSource/Characters/` are examples. Contact sheets for checking appear in `build/art_preview/<Name>/`.

With `"lettering": true` in `art.json`, `Tools/art/find_patches.py` also marks the red name patches and the back print, so the lettering stays readable when the fighter faces left.

Never commit reference photos of a real person, or prompts that describe such photos. `.gitignore` leaves out the usual names.

### Belt knots

Do not draw the hanging ends of the belt. The game simulates them from the knot position, so the knot has to be right in every frame. `build_sprites.py` guesses it. To find it reliably, measure the knot once in the neutral stance and let the tool look for the same piece of cloth in every pose:

1. Add `"knot": [x, y]` to `art.json`, as a share of the neutral figure's width and height, for example `[0.484, 0.459]`.
2. Run `python Tools/art/find_belts.py <Name>`. It writes `overrides_belt.json` next to the sheets.
3. Look at `build/art_preview/<Name>/_belts.jpg`. Every pose shows the point that was chosen.
4. Correct a wrong one in `overrides_belt.json` under `"_fixed"`, for example `"roll/2": [x, y, degrees]`. A fourth value of `1` means the knot is out of sight, so the belt ends are drawn behind the body. Fixed entries survive the next run.
5. Run `build_sprites.py` again.

### Poses that are not painted yet

A fighter can be playable before every pose is painted. The `"reuse"` map in `art.json` makes a missing frame from painted frames of the same fighter:

```json
"reuse": {
  "light3/5": "idle/0",
  "roll/1": {"pose": "djump/0", "turn": 90},
  "air_b/1": {"pose": "light3/2", "mirror": true, "turn": -10},
  "air_f/1": {"top": "light2/1", "legs": "jump/3"}
}
```

| Key | Meaning |
| --- | --- |
| `"pose"`, or just the name | The painted frame to use |
| `mirror` | Turn the figure to face the other way. This happens before `turn` |
| `turn` | Degrees, clockwise |
| `top` and `legs` | The upper body of one frame on the legs of another, joined at the belt. `at` moves the upper body. `edge` is the distance of the cut below the knot. Both in sprite pixels |
| `shift` | Moves the finished picture, in sprite pixels. Down is positive |

A painted frame always wins, so an entry stops counting once its pose is painted. Remove it then. Every entry left in the map is a pose still to be painted. A frame that is neither painted nor listed shows the nearest frame of the same animation, and the builder prints it as missing.

### Outfits and weapon skins

Shop outfits are painted over the finished atlases, so make them last. `python Tools/art/bake_outfits.py --characters <Name>` writes `Source/Assets/Outfits/`, and `python Tools/art/bake_weapon_gear.py` writes the masks for weapon skins to `Source/Assets/Gear/`. Run both again after changing a fighter's sprites. `bake_outfits.py --all --check` reports outfits that are out of date.

In `character.json`, set the optional `presentation` fields to match your finished sprites. For example, Kaden uses this block.

```json
"presentation": {"ledge_grip_px": [78, 14], "high_hurt_frame": 0}
```

Measure `ledge_grip_px` from the top left of the packed `ledge` frame to the hand that grips the platform, in sprite pixels. The game mirrors the grip when the fighter turns. Without this field, the normal feet pivot applies. Set `high_hurt_frame` to the index of the upper-body recoil pose in the two `hurt` frames (default 0). The other frame plays for lower hits. These settings only affect drawing.

### Weapon poses

Use the base atlas scale for a separate transparent `sprites/weapon.webp` and `sprites/weapon.json`. Use the same frame format as `sprites.json`, with atlas index zero. Paint the hands and weapon together and leave the belt tails out.

- `draw` covers the crouched pickup and lift. Players can attack immediately.
- `armed` loops forward and backward as a breathing guard.
- `armed_run` loops with distance traveled. The current fighters have six drawings each.

Rebuild these poses with `python ArtSource/Characters/<Name>/weapon/pack.py` after adjusting the measurements in the packer. Rebuilding the regular atlases leaves weapon poses intact. Additional clips such as Logan’s `procrastinate` belong in the optional `animations` mapping in `art.json`.

Set the weapon and ultimate descriptions in `character.json`. Define armed attack windows in `Scripts/sim/weapon_moves.gd` and measure striking hand positions in `Scripts/match/equipped_weapon.gd` from the feet, facing right. Unique ultimate behavior belongs in `Scripts/sim/match_sim.gd`, with presentation driven by the same ticks in `Scripts/match/ultimate_fx.gd`. Test the poses with `Tests/match/test_flow.gd` and `Tests/match/test_frames.gd`.

## 3. Set the boxes and moves

All boxes are `[x, y, width, height]` in world pixels, measured from the centre of the feet, facing right. Up is negative. One world pixel is about 1 cm of body height.

- `hurtboxes`: `stand`, `crouch`, `air` and `down`.
- `moves`: every move id listed in the contracts. Times are in ticks, 60 per second. `total` is the length, `hits` says when and where it connects, `keys` says which drawn frame shows from which tick. The contact frame should show on the first tick of the hit.
- `extra.branch` in a move: a follow-up that plays after a landing or a successful counter. Its keyframes come after the move's `total`. Kaden's diving kick and Kyle's counter are examples.
- `combo`: the order of the light attack chain.
- `ai`: preferred distance and moves, used by computer opponents.

A fighter also needs an entry in `characters` in `Source/Data/crates.json`, or no crate will contain them. Run `python Tools/build/make_cosmetics.py` afterwards. The self-check in `Source/Scripts/update/smoke_test.gd` lists every fighter of the release, so add the new one there too.

## 4. Check it

```
python Tools/build/run_tests.py --godot <godot> --import
```

Then open training mode and turn on the hitbox display. In a finished build, the self-check (see [Building](BUILDING.md)) loads every fighter in every rarity.

Online play compares the content of both games, so both players need the version that contains the new fighter.
