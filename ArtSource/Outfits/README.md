# Integrated costume source

`materials.png` and `anatomy.png` are original built-in imagegen paintings. Full
prompts are in `prompts.txt`; no photographic references or player data are used.
Only the compressed fitted atlases under `Source/Assets/Outfits` ship in the game.

`Tools/art/bake_outfits.py` reads the immutable source character atlases and their
frame/belt metadata. Every fitted pose has saved anatomical landmarks in `rigs`.
The fit follows shoulders, elbows, wrists, hips, knees and ankles through inverted
kicks, deep crouches and bows. It segments cloth, face/hair, hands, colored
insignia, the belt and painted weapon pixels. Sleeveless cuts remove the original
sleeve silhouette and fit the painted anatomy to that fighter's own arm bones.
T-shirt cuts retain the upper sleeve. Torso-local UVs fit fabrics, lapels, hood
folds, pockets, zipper, neck openings, armholes, raglan panels and stitched trim.
The resulting full sprite is baked; the game never places a flat jacket over it.

The ten common outfits share these source paintings. Kyle's original quarter-zip
and the other fighters' classic uniforms are referenced without duplication.
Every output keeps source atlas dimensions, frame coordinates, pivots, text
patches, belt anchors and weapon sockets. Identical painted pose aliases share
one bake. Rarity is layered by the existing body/effect renderer after clothing.

Reproduce checked-in fits (Python 3.10+, NumPy, Pillow, OpenCV):

```
python Tools/art/bake_outfits.py --all --preview
python Tools/art/bake_outfits.py --all --check
```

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
entries) or `preserve` (frame-local polygon arrays). `needs_review: false` marks
an inspected contour fallback. The manifest lists every fallback explicitly.
Review contact sheets are written only to `build/outfit_preview`.

Runtime `Outfit.apply(character_id, gear, frame)` returns a shallow copy using a
replacement texture, leaving bank frames and caller gear immutable. Textures are
loaded on demand, with at most twelve strong atlas references in the shared LRU.
SceneTree teardown releases the cache. Body/weapon previews and match rendering
use the same function. No runtime image models, inference, source-image edits,
save access, animation timing changes or multiplayer gameplay changes are needed.
