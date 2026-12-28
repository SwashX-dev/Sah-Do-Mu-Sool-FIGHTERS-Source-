"""Bake weapon-only masks and measured hand sockets without modifying sprites.

Run with Python, Pillow, NumPy and OpenCV. Explicit artist metadata wins. The
legacy sheets use long straight weapon segments; component/line fitting finds
those segments and excludes broad skin regions, clothes and lettering. Output
is reproducible and independent of Godot, imports, profiles or game processes.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "Source"
OUT = SOURCE / "Assets/Gear"


def flesh(rgba):
    r, g, b, a = [rgba[:, :, i].astype(float) for i in range(4)]
    return (a > 100) & (r > 78) & (g > 40) & (r > g * 1.12) & (g > b * 1.12) & (b > g * .43) & (r - b > 24)


def known_grips():
    code = (SOURCE / "Scripts/match/equipped_weapon.gd").read_text(encoding="utf-8")
    result = {}
    for name, block in re.findall(r"const (KYLE|NOEL|ISAIAH|LOGAN|GAVIN|KADEN) := \{(.*?)\n\}", code, re.S):
        poses = {}
        for anim, values in re.findall(r'"([a-z_0-9]+)": \[([^\]]+)\]', block):
            poses[anim] = [[float(v) for v in args.split(",")] for args in re.findall(r"Vector[24]\(([^)]+)\)", values)]
        result[name.lower()] = poses
    return result


def hands(rgba, f, ppu, primary=None):
    if f.get("weapon_grips"):
        return [[round((p[i] - f["pivot"][i]) / ppu, 2) for i in range(2)] for p in f["weapon_grips"]]
    pix = flesh(rgba).astype(np.uint8)
    pix = cv2.morphologyEx(pix, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    count, labels, stats, _ = cv2.connectedComponentsWithStats(pix)
    pivot = np.array(f["pivot"])
    belt = np.array(f.get("belt", [*pivot, 0])[:2])
    shoulder = belt + np.array([0, -ppu * 53])
    candidates = []
    face = -1
    face_score = 0
    for c in range(1, count):
        x, y, w, h, area = stats[c]
        if area < 15:
            continue
        if y + h < belt[1] - 24 * ppu and abs(x + w * .5 - belt[0]) < 28 * ppu:
            score = area * max(1, belt[1] - y)
            if score > face_score:
                face, face_score = c, score
    for c in range(1, count):
        x, y, w, h, area = stats[c]
        if c == face or area < 15 or y > pivot[1] - ppu * 17:
            continue
        yy, xx = np.where(labels == c)
        points = np.column_stack([xx, yy])
        # The distal end of each exposed forearm is the closed hand.
        distances = np.linalg.norm(points - shoulder, axis=1)
        far = points[distances >= np.percentile(distances, 80)].mean(axis=0)
        if far[1] < belt[1] - ppu * 120:
            continue
        candidates.append((far - pivot) / ppu)
    if primary is not None:
        lead = np.array(primary[:2])
        if len(primary) == 4:
            return [primary[:2], primary[2:]]
    elif candidates:
        lead = max(candidates, key=lambda p: p[0])
    else:
        # Socket remains inside this pose's own body. Renderer stows during
        # unsupported moves; never substitute another character's hand table.
        lead = (belt - pivot) / ppu + [10, -28]
    others = [p for p in candidates if np.linalg.norm(p - lead) > 16]
    rear = min(others, key=lambda p: p[0]) if others else lead + [-14, 6]
    return [[round(float(v), 2) for v in p] for p in [lead, rear]]


def line_candidates(seed, ppu, sword):
    minimum = round(ppu * (20 if sword else 52))
    found = cv2.HoughLinesP(seed.astype(np.uint8) * 255, 1, np.pi / 720, max(18, minimum // 2), minLineLength=minimum, maxLineGap=round(ppu * 28))
    if found is None:
        return []
    options = sorted((x.astype(float) for x in found.reshape(-1, 4)), key=lambda a: -np.linalg.norm(a[2:] - a[:2]))
    chosen = []
    for row in options:
        a, b = row[:2], row[2:]
        axis = (b - a) / np.linalg.norm(b - a)
        cross = lambda u, v: u[0] * v[1] - u[1] * v[0]
        if any(abs(cross(axis, (d - c) / np.linalg.norm(d - c))) < .13 and abs(cross(axis, (c + d - a - b) * .5)) < ppu * 7 for c, d in chosen):
            continue
        chosen.append((a, b))
        if len(chosen) == (2 if sword else 1):
            break
    return chosen


def signature_mask(frame, pixels, ppu):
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
    material = (mask != 0) & (protected == 0) & (alpha > 0) & (r + g + b > 110)
    if frame.get("weapon_style") in ("fans", "batons"):
        # Require both pieces even when one fan is folded against the wrist.
        regions = frame.get("weapon_regions", ())
        if len(regions) != 2:
            raise ValueError(f"{frame.get('source_pose')}: expected two weapon regions")
        for i, poly in enumerate(regions):
            mask.fill(0)
            cv2.fillPoly(mask, [np.rint(poly).astype(np.int32)], 1)
            if not (mask & material).any():
                raise ValueError(f"{frame.get('source_pose')}: missing material on weapon {i + 1}")
    return material


def weapon_mask(rgba, frame, ppu, sword):
    if frame.get("weapon_style") in ("fans", "steel_sword", "spear", "cane", "training_cane", "batons"):
        return signature_mask(frame, rgba, ppu)
    h, w = rgba.shape[:2]
    r, g, b, alpha = [rgba[:, :, i].astype(float) for i in range(4)]
    warm = (r > 65) & (g > 36) & (r > b * 1.35) & (g > b * 1.17) & (r > g * 1.02) & (g > r * .42)
    cool = (b > r + 6) & (b > g + 2) & (b > 70)
    seed = (cool if sword else warm) & (alpha > 100)
    regions = frame.get("weapon_regions", [])
    band = np.zeros((h, w), np.uint8)
    if regions:
        for poly in regions:
            cv2.fillPoly(band, [np.round(poly).astype(np.int32)], 1)
    else:
        lines = frame.get("weapon_lines", [])
        if not lines:
            lines = line_candidates(seed, ppu, sword)
        yy, xx = np.indices((h, w))
        for first, last in lines:
            first, last = np.array(first), np.array(last)
            axis = last - first
            length = np.linalg.norm(axis)
            if length < 2:
                continue
            axis = axis / length
            along = (xx - first[0]) * axis[0] + (yy - first[1]) * axis[1]
            across = abs((xx - first[0]) * axis[1] - (yy - first[1]) * axis[0])
            # Extend along the measured axis to include exposed portions split
            # by the closed fingers. Restrict ends to painted material pixels.
            near = seed & (across < ppu * (3.0 if sword else 2.6))
            if not near.any():
                continue
            lo, hi = np.percentile(along[near], [0.3, 99.7])
            band |= ((across < ppu * (3.6 if sword else 2.9)) & (along > lo - 3) & (along < hi + 3)).astype(np.uint8)
    if sword:
        material = (cool | ((abs(r - b) < 34) & (abs(g - b) < 26) & (b > 105)))
        # Gold fittings and red cords may be included by explicit artist polygons.
        if regions:
            material |= warm & (g > b * 1.7)
    else:
        material = warm
    material &= band.astype(bool) & (alpha > 0)
    # Broad flesh regions are fingers/forearms/face, not the slender shaft.
    skin = flesh(rgba).astype(np.uint8)
    size = max(7, round(ppu * 4.2) | 1)
    skin = cv2.morphologyEx(skin, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (size, size)))
    skin = cv2.dilate(skin, np.ones((3, 3), np.uint8))
    if sword:
        skin |= flesh(rgba).astype(np.uint8)
    result = material & ~skin.astype(bool)
    # Include antialiased weapon contours, but never bridge into flesh/clothes.
    result = cv2.dilate(result.astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool) & band.astype(bool) & ~skin.astype(bool) & (alpha > 0)
    result &= (r + g + b > 120)
    return result


def runs(mask):
    result = []
    for y, row in enumerate(mask):
        edges = np.diff(np.r_[False, row, False].astype(np.int8))
        for left, right in zip(np.flatnonzero(edges == 1), np.flatnonzero(edges == -1)):
            result.append([y, int(left), int(right - left)])
    return result


def bake(characters, report=None):
    OUT.mkdir(parents=True, exist_ok=True)
    masks_path, grips_path = OUT / "weapon_masks.json", OUT / "weapon_grips.json"
    masks = json.loads(masks_path.read_text()) if masks_path.exists() else {"schema": 1, "atlases": {}}
    grips = json.loads(grips_path.read_text()) if grips_path.exists() else {"schema": 1, "characters": {}}
    grips.setdefault("measured", {})
    known = known_grips()
    overrides_path = Path(__file__).with_name("weapon_grip_overrides.json")
    overrides = json.loads(overrides_path.read_text()) if overrides_path.exists() else {}
    # Corrections for painted frames whose artist metadata misses the weapon.
    painted_fixes = overrides.get("_painted", {})
    previews = []
    summaries = []
    for directory in sorted((SOURCE / "Characters").iterdir()):
        char = directory.name.lower()
        if characters and char not in characters:
            continue
        base = directory / "sprites"
        if not (base / "sprites.json").exists():
            continue
        sockets = {}
        all_masks = {}
        atlases = {}
        for manifest in [base / "sprites.json", base / "weapon.json"]:
            if not manifest.exists():
                continue
            data = json.loads(manifest.read_text(encoding="utf-8"))
            ppu = float(data["px_per_unit"])
            for anim, frames in data["anims"].items():
                sockets[anim] = []
                for n, f in enumerate(frames):
                    f = {**f, **painted_fixes.get(char, {}).get(f.get("source_pose", ""), {})}
                    atlas = base / ("weapon.webp" if manifest.stem == "weapon" else f"atlas_{f.get('atlas', 0)}.webp")
                    if atlas not in atlases:
                        atlases[atlas] = np.asarray(Image.open(atlas).convert("RGBA"))
                    x, y, w, h = f["rect"]
                    crop = atlases[atlas][y:y+h, x:x+w]
                    legacy = known.get(char, {}).get(anim, []) if manifest.stem != "weapon" else []
                    primary = legacy[n % len(legacy)] if legacy else None
                    sockets[anim].append(hands(crop, f, ppu, primary))
                    if manifest.stem == "weapon" or f.get("baked_weapon") or f.get("weapon_regions"):
                        mask = weapon_mask(crop, f, ppu, char == "kaden")
                        all_masks.setdefault(atlas, np.zeros(atlases[atlas].shape[:2], dtype=bool))[y:y+h, x:x+w] |= mask
                        summaries.append({"character": char, "pose": anim, "index": n, "pixels": int(mask.sum())})
                        if report:
                            painted = crop.copy()
                            painted[mask, :3] = [35, 202, 187]
                            preview = Image.fromarray(painted)
                            preview.thumbnail((245, 220), Image.Resampling.LANCZOS)
                            tile = Image.new("RGBA", (260, 250), "#242c3b")
                            tile.alpha_composite(preview, ((260-preview.width)//2, 24))
                            ImageDraw.Draw(tile).text((6, 5), f"{char} {anim}/{n} ({mask.sum()})", fill="white")
                            previews.append(tile)
        verified = []
        for anim, pairs in overrides.get(char, {}).items():
            if anim in sockets and len(pairs) == len(sockets[anim]):
                sockets[anim] = pairs
                verified.append(anim)
        grips["characters"][char] = sockets
        grips["measured"][char] = verified
        for atlas, mask in all_masks.items():
            key = "res://" + atlas.relative_to(SOURCE).as_posix()
            masks["atlases"][key] = {"width": mask.shape[1], "height": mask.shape[0], "source": hashlib.sha256(atlas.read_bytes()).hexdigest(), "runs": runs(mask)}
            Image.fromarray(mask.astype(np.uint8) * 255).save(OUT / f"{char}_{atlas.stem}_mask.png")
    for path, data in [(masks_path, masks), (grips_path, grips)]:
        path.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
    if report and previews:
        report.mkdir(parents=True, exist_ok=True)
        for start in range(0, len(previews), 24):
            batch = previews[start:start+24]
            sheet = Image.new("RGBA", (6*260, ((len(batch)+5)//6)*250), "#242c3b")
            for i, tile in enumerate(batch):
                sheet.alpha_composite(tile, ((i%6)*260, (i//6)*250))
            sheet.convert("RGB").save(report / f"weapon_masks_{start//24}.jpg", quality=94)
        (report / "coverage.json").write_text(json.dumps(summaries, indent=2))
    print(json.dumps({"atlases": len(masks["atlases"]), "fighters": len(grips["characters"]), "painted_frames": len(summaries), "empty_masks": [s for s in summaries if s["pixels"] < 20]}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--characters", nargs="*", default=[])
    parser.add_argument("--report", type=Path)
    args = parser.parse_args()
    bake(args.characters, args.report)
