# Anne Marie

The base bank contains 153 distinct full-body paintings across the 42 clips in the project catalog. The separate fan bank uses 52 additional full-body paintings. The fans, fingers and sleeves were painted together. The three transparent portraits are independent drawings.

## Rebuild

From the repository root, use Python 3.10 or newer with Pillow, NumPy and OpenCV.

```sh
python -B ArtSource/Characters/AnneMarie/pack.py
python -B ArtSource/Characters/AnneMarie/verify.py --proof
```

The first command builds and checks both banks and the portraits. The second adds optional local review pages in `proof/`. Each pink ring marks the belt, mint marks the leading hand, yellow marks the other hand and pale blue traces each fan's material region. No guides are baked into the sprites.

Use `--only base`, `--only weapon`, `--only portraits` or `--only check` with the first command for a partial pass. The wrapper uses `Tools/art/build_sprites.py` for the base atlas and adds both hand positions to every frame. Running the generic builder alone omits those extra sockets. It also uses a shared preview cache, so the wrapper stages the build locally here.

## Paint and registration

- The PNGs are the selected original sheets. Their prompts are in `prompts.txt`. Rebuilding does not require image generation or any photo.
- In each `poses.txt`, a sheet starts with `@name`. Rows are in reading order, four cells across. Measurements use whole-sheet pixels. The base packer writes cell-local overrides and converts the measured hands to packed-frame coordinates.
- The authored height is 165 cm at 2.2 art pixels per unit. Grounded keys use foot contact or explicit stride clearance. Airborne keys follow the belt and preserve room under the feet.
- Fan measurements give each hand, the tip of its central rib and the angle opened in degrees. The atlas stores grip, line and region metadata separately for each fan. Closed fans use narrow regions. The open and close sequences share the same paintings in reverse order.
- `draw` lifts the folded pair and opens the leading fan first. `armed` holds a low guard and `armed_run` has six carry frames. The fan bank also includes motion, attack, opening, closing and Twin Tempest sequences. Runtime selection belongs to the shared weapon renderer.
