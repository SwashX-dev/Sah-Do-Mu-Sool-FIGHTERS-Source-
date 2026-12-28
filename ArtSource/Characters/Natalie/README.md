# Natalie

Natalie is a 186 cm High Honor SWAT Instructor. Her black uniform has purple trim, a circular chest badge and a red shin patch. Her signature spear measures 214 cm from cap to tip.

## Rebuilding

Run these commands from the repository root with Python 3.10 or newer and the art tools' Pillow, NumPy and OpenCV dependencies.

```console
python -B ArtSource/Characters/Natalie/pack.py
python -B ArtSource/Characters/Natalie/pack.py --check
```

The first command runs the project's `Tools/art/build_sprites.py` in a temporary directory, adds the measured hand positions, packs the spear poses and portraits, then installs verified assets in `Source/Characters/Natalie`. It reads the roster catalog and Natalie’s height from the game. Running the shared body builder alone will omit the hand positions and the separate weapon and portrait passes.

The second command checks the installed assets without rebuilding them. It detects repeated images, chroma residue, out-of-bounds crops, misplaced sockets and incorrect spear lengths. It also checks 19 measured strike and grab points against the visible art and the first active hitbox in each move. This last check runs separately from packing so a balance change cannot prevent rebuilding the art.

## Artwork and coordinates

- Each of the 24 body sheets has a matching JSON grid. Cells are read left to right, then top to bottom. A `calib` cell is a scale reference. The 42 clips have 153 individual paintings. No frame reuse map is needed.
- `overrides.json` gives each pose’s pivot, belt knot with angle in degrees, and lead and support hand centers in source pixels relative to the grid cell. An `occluded_grips` entry marks a hand hidden by another body part. A `contact` point marks the attacking hand or foot and may extend past the grid line. The packer converts positions to cropped frame coordinates at 2.2 pixels per centimeter. The red lettering regions use atlas coordinates. The tucked flip has a hand-measured region for the exposed part of the patch. Gold hair highlights are excluded from the optional back print detector.
- `weapon/draw_guard.png` holds two draw poses and two guard poses. `weapon/armed_run.png` holds six strides. The measurements in `weapon/pack.py` use full sheet pixels. The painted body and spear scale together. The exported metadata includes both grip centers, shaft endpoints and the weapon outline.
- The three transparent UI paintings produce a 1086 × 1448 selection portrait, a 512 × 512 bust and a 256 × 256 icon.
- `prompts.txt` records the built-in ImageGen painting prompts. All rebuild inputs are local. The private reference photograph is excluded.
