# Adding a character

A fighter is one folder. The game finds every folder in `Source/Characters/` when it starts, so no code changes are needed. The exact format is in [Contracts](CONTRACTS.md), sections 2 and 3. This page is the order of work.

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

It removes the background, finds the feet and the belt knot, scales every pose to `height_cm` and packs the atlases. The file formats are described at the top of the script. The three existing fighters in `ArtSource/Characters/` are complete examples. Contact sheets for checking appear in `build/art_preview/<Name>/`.

With `"lettering": true` in `art.json`, `Tools/art/find_patches.py` also marks the red name patches and the back print, so the lettering stays readable when the fighter faces left.

Do not draw the hanging ends of the belt. The game simulates them from the knot position.

In `character.json`, set the optional `presentation` fields to match your finished sprites. For example, Kaden uses this block.

```json
"presentation": {"ledge_grip_px": [78, 14], "high_hurt_frame": 0}
```

Measure `ledge_grip_px` from the top left of the packed `ledge` frame to the hand that grips the platform, in sprite pixels. The game mirrors the grip when the fighter turns. Without this field, the normal feet pivot applies. Set `high_hurt_frame` to the index of the upper-body recoil pose in the two `hurt` frames (default 0). The other frame plays for lower hits. These settings only affect drawing.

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
