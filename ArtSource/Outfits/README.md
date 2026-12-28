# Integrated costume source

The built-in image generator produced the original `materials.png`, `anatomy.png`,
`arms210.png` and `jersey210.png` paintings. The prompts in `prompts.txt` and
`prompts210.txt` describe the art and the reference poses. The game ships only
the fitted atlases, coverage maps and manifests under `Source/Assets/Outfits`.

`Tools/art/bake_outfits.py` reads the immutable source character atlases and their
frame/belt metadata. Every fitted pose has saved anatomical landmarks in `rigs`.
The fit follows shoulders, elbows, wrists, hips, knees and ankles through inverted
kicks, deep crouches and bows. It segments cloth, face/hair, hands, colored
insignia, the belt and painted weapon pixels. The long-sleeve cuts retain their
source alpha exactly. Version 8 recuts the tank and sleeveless silhouettes for
all fifteen fighters. `Tools/art/bare_arms.py` parameterizes the painted arm studies
by their contours, aligns the shoulder, elbow and wrist to each pose and lights
the skin for each body type. It preserves the foreground hand, weapon and
belt. The athletic jersey follows each torso with a bound scoop and armholes.
The sleeveless dobok keeps the original wrap and trim. Kyle gets a crossed
lapel over his quarter zip and a relocated gold crest in his armed stance.

Both cuts share quarter-resolution coverage maps under `tank/*_skin.png`.
Red marks exposed arms so custom skin dye and badge occlusion follow the arm.
Noel's additional green channel isolates his hands on long sleeves. His black
skin has the same hue as the fabric, so colour alone cannot mark the boundary.

AnneMarie, Jovanni, MasterGeorge, Natalie and YoungGeorge have two fitted cuts.
Their other outfits use the original painted atlas and live fabric shading.
Kyle's original quarter zip and the other classic uniforms are referenced directly.
Every output keeps source atlas dimensions, frame coordinates, pivots, text
patches, belt anchors and weapon sockets. Identical painted pose aliases share
one bake. Rarity is layered by the existing body/effect renderer after clothing.

Reproduce checked-in fits (Python 3.10+, NumPy, Pillow, OpenCV):

```
python Tools/art/bake_outfits.py --arms-only --all --jobs 3
python Tools/art/bake_outfits.py --all --check
python Tools/art/review_outfits.py --output build/outfit_preview/arms
```

Omit `--arms-only` to rebuild every garment. `--masks-only` refreshes just
the skin coverage from existing fitted sheets. For a local adjustment,
`--characters Owen --sheets atlas_2` limits the work to one sheet. If another
source sheet has changed, refresh it too. The check verifies source hashes,
atlas layout, coverage dimensions and per-pose silhouette area for recut arms.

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
For the two open cuts, `arms/<character>.json` provides additional frame-local
joint overrides. Keys 11 and 12 are shoulders, 13 and 14 elbows and 15 and 16
wrists. A `reach` polygon follows the jaw between overhead arms. `keep` protects
a foreground detail, `cover` continues the paint at a fold and `edge` removes a
sleeve remnant. `rear` and `trouser` record the torso and hip boundaries when
both arms swing behind the body during takeoff.

The review tool reads the compressed atlases back from disk. Inspect both roster
overviews and both rows of every fighter page for shoulder contact, elbows,
logos, hands, weapon grips and necklines. The optional output directory on
`Tests/costumes/test_arms210.gd` captures the live material in an isolated
graphical QA clone, including a mirrored custom look with a contrasting dye.
Without an output folder the same test checks atlas and material bindings.

Runtime `Outfit.apply(character_id, gear, frame)` returns a shallow copy using a
replacement texture, leaving bank frames and caller gear immutable. Textures are
loaded on demand, with at most sixteen strong atlas references in the shared LRU.
SceneTree teardown releases the cache. Body/weapon previews and match rendering
use the same function. No runtime image models, inference, source-image edits,
save access, animation timing changes or multiplayer gameplay changes are needed.
