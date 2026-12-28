# Integrated costume source

`materials.png` and `anatomy.png` are original built-in imagegen paintings. Full
prompts are in `prompts.txt`; no photographic references or player data are used.
Only the compressed fitted atlases under `Source/Assets/Outfits` ship in the game.

`Tools/art/bake_outfits.py` reads the immutable source character atlases and their
frame/belt metadata. Every fitted pose has saved anatomical landmarks in `rigs`.
The fit follows shoulders, elbows, wrists, hips, knees and ankles through inverted
kicks, deep crouches and bows. It segments cloth, face/hair, hands, colored
insignia, the belt and painted weapon pixels. No pixel of the painted outline is
ever added or removed: every outfit has the alpha channel of its source atlas, and
`--check` fails if one differs. The tank, the sleeveless uniform and the T-shirt are
therefore worn over a long undersleeve in a second colour, on every fighter and in
every pose. Ink lines in the painting separate sleeve, body and leg. Kyle is painted
in a stand collar, so his uniforms get an open neck and a crossed lapel band, and his
tank and T-shirt a round neck. Torso-local UVs fit collars, hood cords, pockets,
zipper and trim.
The resulting full sprite is baked; the game never places a flat jacket over it.

The ten common outfits share these source paintings. Kyle's original quarter-zip
and the other fighters' classic uniforms are referenced without duplication.
Every output keeps source atlas dimensions, frame coordinates, pivots, text
patches, belt anchors and weapon sockets. Identical painted pose aliases share
one bake. Rarity is layered by the existing body/effect renderer after clothing.

Reproduce checked-in fits (Python 3.10+, NumPy, Pillow, OpenCV):

```
python Tools/art/bake_outfits.py --all --jobs 6 --preview
python Tools/art/bake_outfits.py --all --check
```

`--jobs` dresses several poses at the same time. After an override for a single
sheet, `--characters Owen --sheets atlas_2` bakes that sheet only; it refuses if
another sheet of the fighter is out of date.

For newly painted character/weapon poses, also install `mediapipe` and pass a
local `pose_landmarker_full.task` to `--model`. The official model is available at
https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_full/float16/latest/pose_landmarker_full.task
The model stays outside the repository and never ships. Landmarks are persisted,
so subsequent deterministic bakes do not need the model. Changed source crops
require refitting rather than silently reusing stale geometry. Run GEAR's
`Tools/art/bake_weapon_gear.py` before the costume bake after new weapon art so
the exact weapon mask is available. Painted `weapon_regions` are also honored.

Artist corrections can be placed in `overrides/<character>.json`: each key is
`atlas_0/idle/0` or `weapon/armed/0`, with `landmarks` (33 `[x,y,visibility]`
entries), `points` (single joints, `{"13": [x, y]}`) or `preserve` (frame-local
polygon arrays that keep the original paint). `belt_line` places a black belt that
the ink lines do not reveal (`{"half": 4.5, "points": [[x, y], ...]}`), and
`belt: false` says it is hidden in that pose. A belt that is neither found nor
placed is dyed with the cloth, so check the white uniform after new art. `needs_review: false` marks
an inspected contour fallback. The manifest lists every fallback explicitly.
Review contact sheets are written only to `build/outfit_preview`.

Runtime `Outfit.apply(character_id, gear, frame)` returns a shallow copy using a
replacement texture, leaving bank frames and caller gear immutable. Textures are
loaded on demand, with at most twelve strong atlas references in the shared LRU.
SceneTree teardown releases the cache. Body/weapon previews and match rendering
use the same function. No runtime image models, inference, source-image edits,
save access, animation timing changes or multiplayer gameplay changes are needed.
