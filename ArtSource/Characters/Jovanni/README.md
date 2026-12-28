# Jovanni

The 26 green-screen sheets contain 153 separately painted poses across the 42 base clips. Each sheet opens with a calibration stance. Its JSON sidecar assigns the remaining drawings in reading order. A dash skips an alternate take. The two transparent sword sheets supply ten more poses across `draw`, `armed` and `armed_run`. Three independent portraits supply the HUD head, conversation bust and character select illustration.

## Rebuild

Run from the repository root with Python 3.10 or later, Pillow, NumPy and OpenCV installed.

```sh
python -B ArtSource/Characters/Jovanni/pack.py
python -B ArtSource/Characters/Jovanni/pack.py --check --review
```

The first command runs the shared `Tools/art/build_sprites.py` and its lettering detector in a temporary folder under this directory. It adds the measured hand centres, packs the single-sword sheet, resamples the portraits with premultiplied alpha and validates the resulting WebP files before replacing Jovanni's runtime art. The runtime character definition supplies the expected height of 186 cm. All body and weapon data use 2.2 art pixels per game unit.

The second command checks the installed files and writes optional review sheets beside the packer. Gold marks the belt, green marks hands, cyan marks the pivot and white marks guard and tip. Omit `--review` for a read-only check.

## Registration

- `overrides.json` uses the builder's cell coordinates. Each belt entry gives the knot's x and y and the belt angle in clockwise degrees. Tucked and folded poses use the position of the waist behind the obscuring limb. The game draws the loose ends. A rear view sets `back`.
- `weapon_grips` gives the primary hand first, followed by the second hand when visible. The packer converts these to local pixels in the cropped frame. Airborne pivots can be below the visible feet. Patches use atlas coordinates so lettering can face the correct way after mirroring.
- Each entry in `weapon/anchors.json` stores the clip, uniform sampling scale, ground pivot, belt and five points along the sword. The points run from pommel to gripping fist, guard, blade midpoint and tip in the original sheet's coordinates. The exported line joins guard to tip. The curved region follows the painted steel and wrapped grip. The nominal blade length is 67 cm on a 92 cm Korean steel sword. Projected lengths vary by pose.
- `prompts.txt` records the built-in imagegen prompts. The private likeness reference is excluded. Rebuilding uses only the checked-in paintings and the project's own catalog, character definition and tools.
