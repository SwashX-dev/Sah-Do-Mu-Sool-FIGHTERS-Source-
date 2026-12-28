# Master George

Run the following from the repository root with Python 3.10+, Pillow, NumPy and OpenCV.

```sh
python -B ArtSource/Characters/MasterGeorge/pack.py
```

The packer reads the roster height from the existing character definition and uses the shared animation catalog and `Tools/art/build_sprites.py`. It stages the build in a temporary folder here. It validates the decoded WebP frames before copying the sprite banks and portraits into `Source/Characters/MasterGeorge`. Regenerate both banks through this entry point to include the hand sockets and narrow chest patches.

## Source measurements

- Each body PNG has a JSON grid. Cells are in reading order. A dash leaves a drawing unused. The first cell sets the scale unless the sheet provides a standing reference height in `calibration_px`.
- Each `anchors` row gives the belt knot X and Y, clockwise belt angle in degrees, primary grip X and Y, and second grip X and Y. Optional entries give pivot X, pivot Y, scale multiplier and a flag for drawing the simulated belt behind the body. Coordinates are in original sheet pixels from the upper left. Zero pivot values let the packer calculate them.
- `overrides.json` is the generated translation into the shared builder's cell coordinates. The compiled hand sockets, pivots, and belt positions use frame pixels at 2.2 pixels per unit. The rank tab uses atlas pixels. `tabs.json` supplies center, width, height and clockwise angle for narrow or tilted tabs.
- `weapon/cane.json` records the two hands, shaft endpoints, crook outline, belt and floor for each cane drawing. The shaft and crook each have a separate mask polygon. The character and the cane are packed as one silhouette.
- The primary grip follows the low fist through the opening idle and Still Hand frames. The other hand performs the palm strike. For a hand obscured by a turn or folded limb, the coordinates estimate its location behind the body. The game draws the belt ends and aura separately.
- `prompts.txt` records the built-in imagegen prompts. Repacking uses only the original paintings and measurements in this directory. It needs no private references or image generation service.

## Visual review

```sh
python -B ArtSource/Characters/MasterGeorge/review.py
```

This writes contact sheets to `review/`. Gold marks the belt knot, cyan the primary grip and pink the second hand. Green outlines show the region corrected when the sprite faces left. These markings only appear on the review sheets.
