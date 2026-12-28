"""Compact the existing outfit rigs into per-frame face and torso sockets.

Run after sprite bakes. Pass --model PATH/pose_landmarker_full.task for poses
without a fitted outfit rig. No runtime model or image readback is necessary.
"""
import argparse
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image

from bake_outfits import PoseFitter, source_sets, digest

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "Source/Data/custom_sockets.json"
# Tucked poses that defeat the landmark detector. Noel's sockets use the
# painter's anchors in ArtSource/Outfits/overrides, Logan is inverted between
# his planted hands. Suppress fine eye details when the face is obscured.
OCCLUDED = {
    ("noel", "roll", 3): [95, 52, -27, 25, 83, 88, 0],
    ("noel", "spotdodge", 1): [228, 48, 72, 26, 140, 63, 0],
    ("logan", "special_s", 2): [166, 251, 180, 26, 164, 211, 0],
}


def unit(v):
    return v / max(0.001, np.linalg.norm(v))


def measure(rig, crop, size, shadow):
    p = np.array(rig["landmarks"])[:, :2]
    shoulders = (p[11] + p[12]) * .5
    ears = (p[7] + p[8]) * .5
    eyes = (p[2] + p[5]) * .5
    mouth = (p[9] + p[10]) * .5
    if rig.get("needs_review") or np.linalg.norm(mouth - eyes) < 2:
        # Keep the outfit axes when the head is entirely obscured.
        return [0, 0, 0, 0, *np.rint(shoulders).astype(int).tolist()]
    # The head can be turned independently of both the spine and belt.
    down = unit(mouth - eyes)
    right = np.array([down[1], -down[0]])
    side = 1 if np.dot(p[0] - ears, right) >= 0 else -1
    right *= side
    near = p[5] if np.dot(p[5] - p[2], right) < 0 else p[2]
    # A small highlight surrounded by ink very close to the predicted eye
    # is more precise than the landmark, especially on a profile drawing.
    anchor = near.copy()
    y, x = np.rint(near[::-1]).astype(int)
    if 10 <= x < crop.shape[1] - 10 and 10 <= y < crop.shape[0] - 10:
        box = crop[y-10:y+11, x-10:x+11].astype(float)
        yy, xx = np.mgrid[-10:11, -10:11]
        dist = xx * xx + yy * yy
        light = box[:, :, :3].min(axis=2)
        shadowed = np.minimum(np.roll(light, -2, axis=0), np.roll(light, 2, axis=0))
        candidates = (light > 160) & (shadowed < 70) & (box[:, :, 3] > 224) & (dist < 43)
        if candidates.any():
            w = candidates / (1 + dist * .09)
            anchor = np.array([x + (w*xx).sum()/w.sum(), y + (w*yy).sum()/w.sum()])
    # Keep face ornaments off the back of the head.
    radius = int(np.clip(.057 * size + .16 * np.linalg.norm(ears - shoulders), 19, 37))
    face = crop[max(y-8, 0):max(y+13, 0), max(x-10, 0):max(x+11, 0)].astype(float)
    r, g, b, a = face.transpose(2, 0, 1)
    visible = ((r > 115) & (g > b*1.09) & (g > 62) & (a > 150)).sum() > 20
    if shadow:
        visible = ((b > 125) & (a > 220)).sum() > 3
    angle = round(math.degrees(math.atan2(-down[0], down[1])))
    return [*np.rint(anchor).astype(int).tolist(), angle, radius * side,
            *np.rint(shoulders).astype(int).tolist(), int(visible)]


def bake(model, names, missing):
    output = json.loads(OUT.read_text()) if OUT.exists() else {}
    fitter = None
    for folder in sorted((ROOT/"Source/Characters").iterdir()):
        name = folder.name.lower()
        if names and name not in names:
            continue
        if not (folder/"sprites/sprites.json").exists() or not (folder/"character.json").exists():
            continue
        ch = json.loads((folder/"character.json").read_text(encoding="utf8"))
        rigfile = ROOT/f"ArtSource/Outfits/rigs/{name}.json"
        rigs = json.loads(rigfile.read_text())["poses"] if rigfile.exists() else {}
        rows = {}
        cache = {}
        for sheet, frames, ppu in source_sets(folder/"sprites"):
            atlas = np.array(Image.open(sheet).convert("RGBA"))
            for anim, i, f in frames:
                if (name, anim, i) in OCCLUDED:
                    rows.setdefault(anim, {})[i] = OCCLUDED[name, anim, i]
                    continue
                previous = output.get(name, {}).get(anim, [])
                if missing and i < len(previous):
                    rows.setdefault(anim, {})[i] = previous[i]
                    continue
                x, y, w, h = f["rect"]
                crop = atlas[y:y+h, x:x+w]
                stamp = digest(crop.tobytes())[:16]
                if stamp not in cache:
                    rig = rigs.get(f"{sheet.stem}/{anim}/{i}", {})
                    if rig.get("source") != stamp:
                        if not model:
                            raise ValueError(f"{folder.name} {anim}/{i} requires --model")
                        if fitter is None:
                            fitter = PoseFitter(model)
                        rig = fitter.fit(crop, f, ch["height_cm"], ppu)
                    cache[stamp] = measure(rig, crop, ch["height_cm"]*ppu, name == "noel")
                rows.setdefault(anim, {})[i] = cache[stamp]
        output[name] = {k:[r[i] for i in range(len(r))] for k,r in sorted(rows.items())}
        print(name, len(cache), "poses,", sum(v[3] == 0 for v in cache.values()), "obscured")
    staging = OUT.with_suffix(".tmp")
    staging.write_text("{\n" + ",\n".join(json.dumps(k) + ":" + json.dumps(v, separators=(",", ":"))
        for k,v in sorted(output.items())) + "\n}\n", encoding="utf8")
    staging.replace(OUT)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path)
    parser.add_argument("--missing", action="store_true", help="Only fit newly added poses")
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    bake(args.model, args.names, args.missing)
