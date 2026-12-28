"""Refresh only the 2.0 signature finish masks, without changing grip tables.

Invoke after a character's weapon.json / weapon.webp pair changes. Source
paintings, other gear and all imported assets stay read-only.
"""
from pathlib import Path
import hashlib
import json

import cv2
import numpy as np
from PIL import Image

from bake_weapon_gear import SOURCE, OUT, flesh, runs

SHEETS = ("AnneMarie", "Jovanni", "Natalie", "YoungGeorge", "MasterGeorge", "Jonathan")


def mask_for(frame, pixels, ppu):
    # The new artist polygons trace all the material, including the cane
    # crook, blue silk and silver fan trim. Use them instead of a brown or
    # silver pixel classifier, and leave the painted hands above the finish.
    mask = np.zeros(pixels.shape[:2], np.uint8)
    for poly in frame.get("weapon_regions", ()):
        cv2.fillPoly(mask, [np.rint(poly).astype(np.int32)], 1)
    if not mask.any():
        for start, end in frame.get("weapon_lines", ()):
            cv2.line(mask, np.rint(start).astype(int), np.rint(end).astype(int), 1, round(5 * ppu))
    protected = np.zeros_like(mask)
    for grip in frame.get("weapon_grips", ()):
        cv2.circle(protected, np.rint(grip).astype(int), round(ppu * 5.2), 1, -1)
    skin = flesh(pixels).astype(np.uint8)
    wide = cv2.morphologyEx(skin, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)))
    protected |= cv2.dilate(wide, np.ones((3, 3), np.uint8))
    # Keep the black ink contour, transparent texels and the lining of the gi.
    r, g, b, alpha = pixels.astype(np.int16).transpose(2, 0, 1)
    return (mask != 0) & (protected == 0) & (alpha > 0) & (r + g + b > 110)


def bake():
    path = OUT / "weapon_masks.json"
    data = json.loads(path.read_text(encoding="utf-8"))
    for name in SHEETS:
        base = SOURCE / "Characters" / name / "sprites"
        info = json.loads((base / "weapon.json").read_text(encoding="utf-8"))
        if name == "Jonathan" and info["anims"]["armed"][0].get("weapon_style") != "batons":
            continue  # Retain his old bamboo mask until the replacement sheet lands.
        atlas = base / "weapon.webp"
        pixels = np.asarray(Image.open(atlas).convert("RGBA"))
        mask = np.zeros(pixels.shape[:2], bool)
        for anim, frames in info["anims"].items():
            for i, frame in enumerate(frames):
                x, y, w, h = frame["rect"]
                region = mask_for(frame, pixels[y:y+h, x:x+w], info["px_per_unit"])
                if not region.any() and anim in ("armed", "armed_run"):
                    raise ValueError(f"{name}: no weapon material in {anim}/{i}")
                mask[y:y+h, x:x+w] |= region
        key = "res://" + atlas.relative_to(SOURCE).as_posix()
        data["atlases"][key] = {"width": mask.shape[1], "height": mask.shape[0],
                               "source": hashlib.sha256(atlas.read_bytes()).hexdigest(),
                               "runs": runs(mask)}
        print(name, int(mask.sum()), "weapon texels")
    path.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")


if __name__ == "__main__":
    bake()

