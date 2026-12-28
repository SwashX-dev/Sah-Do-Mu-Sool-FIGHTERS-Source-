# Young George

Young George is a 196 cm SWAT Instructor. His black dobok has red crossover lapels and cuffs, a round chest badge and a red instructor patch. The victory drawings progress through a salute, a bow and a smile. The defeat drawings carry his weight from a standing position to a kneel. His training cane is painted in the hands, including the bent handle.

## Rebuild

From the repository root, use Python 3.10 or later with Pillow, NumPy and OpenCV.

```sh
python -B ArtSource/Characters/YoungGeorge/pack.py
python -B ArtSource/Characters/YoungGeorge/pack.py --only verify
```

The first command runs the repository sprite builder in a temporary directory, checks the catalog, registers the hands and publishes the completed atlases. It also packs the cane clips and exports the transparent portraits. Use `--only body`, `--only weapon` or `--only portraits` to rebuild just one part. Running the generic builder directly omits the final hand registration pass.

The 24 body sheets supply a separate painted cell for each of the 153 frames in the 42 standard clips. Two cane sheets add two draw frames, two guard frames and six running frames. The packed art uses 2.2 pixels per world unit. The three portraits have the same sizes as Kaden’s. The game controls the temporary red aura, animated belt ends and equipment overlays.

## Registration

The JSON file beside each body sheet lists its cells in reading order. `calib` sets the scale and a dash skips an unused study. On a sheet that uses all eight drawings, the first pose and the sheet scale together set the reference height. Coordinates start at the upper left of the original painting. Each anchor row follows this order.

```text
belt_x, belt_y, belt_degrees, lead_x, lead_y, rear_x, rear_y, pivot_x,
optional_pivot_y, optional_scale, optional_belt_behind_body
```

An omitted vertical pivot uses the floor or an airborne reference height. When the second hand is fully concealed behind the first, both sockets can occupy the same spot. The body packer writes the cell-relative belt and floor overrides, then converts the hand coordinates to local pixels in each final frame. The first socket holds the active hand. The ledge pose uses the raised fists for its hand positions.

Each row of `weapon/anchors.json` contains the floor, belt, lead hand, rear hand and a path following the cane from its foot cap around the crook. The path produces narrow regions for the equipment mask. Keep these regions off the surrounding cloth and between the two sides of the hook.

For optional alignment proofs, run `python -B ArtSource/Characters/YoungGeorge/review.py OUTPUT_DIRECTORY`. Cyan marks the pivot, pink the belt, green the lead hand and yellow the second hand. This reads the packaged art without starting Godot.

All paintings were made with built-in imagegen. The prompt set is in `prompts.txt`. The build is offline and uses only the painted PNGs, metadata, character definition and the project’s existing art tools and catalog.
