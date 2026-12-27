# Adding a character

The game discovers each fighter’s folder in `Source/Characters/` at launch. The folder supplies the base moves and art. A unique weapon or ultimate also needs combat logic and tests. See [Contracts](CONTRACTS.md), sections 2 and 3.

## 1. Copy an existing fighter

Copy `Source/Characters/Noel/` to `Source/Characters/<Name>/` and change these fields in `character.json` first:

- `id`: lowercase and unique. Saves and online play use it, so never change it after a release.
- `name`: the same as the folder name.
- `order`: position on the selection screen.
- `height_cm`, `height_label`, `description`, `style`, `signature`, `theme`.
- `stats`: whole stars from 1 to 6. `Source/Data/stat_curves.json` turns them into numbers.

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

It removes the background, finds the feet and the belt knot, scales every pose to `height_cm` and packs the atlases. The file formats are described at the top of the script. The six existing fighters in `ArtSource/Characters/` are complete examples. Contact sheets for checking appear in `build/art_preview/<Name>/`.

With `"lettering": true` in `art.json`, `Tools/art/find_patches.py` also marks the red name patches and the back print, so the lettering stays readable when the fighter faces left.

Do not draw the hanging ends of the belt. The game simulates them from the knot position.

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

## 4. Check it

```
python Tools/build/run_tests.py --godot <godot> --import
```

Then open training mode and turn on the hitbox display. In a finished build, the self-check (see [Building](BUILDING.md)) loads every fighter in every rarity.

Online play compares the content of both games, so both players need the version that contains the new fighter.
