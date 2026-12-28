"""Refresh only the 2.0 signature finish masks, without changing grip tables.

Invoke after a character's weapon.json / weapon.webp pair changes. Source
paintings, other gear and all imported assets stay read-only.
"""
import hashlib
import json

import numpy as np
from PIL import Image

from bake_weapon_gear import SOURCE, OUT, runs, signature_mask

SHEETS = ("AnneMarie", "Jovanni", "Natalie", "YoungGeorge", "MasterGeorge", "Jonathan")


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
                region = signature_mask(frame, pixels[y:y+h, x:x+w], info["px_per_unit"])
                requires_material = anim in ("armed", "armed_run", "twin_tempest") or anim.startswith("weapon_")
                if requires_material and not region.any():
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
