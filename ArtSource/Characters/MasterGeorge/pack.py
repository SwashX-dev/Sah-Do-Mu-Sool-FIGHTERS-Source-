"""Build Master George with the game's standard sprite pipeline.

Run python -B ArtSource/Characters/MasterGeorge/pack.py from the repo.
Requires the same Pillow, OpenCV and NumPy versions as build_sprites.py.
"""
from __future__ import annotations

import json
import shutil
import sys
import tempfile
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
NAME = HERE.name
CHAR = ROOT / "Source" / "Characters" / NAME
CATALOG = ROOT / "Source/Animations/catalog.json"
ART = ROOT / "Tools/art"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ART))
import build_sprites as sprites

PPU = sprites.PPU
HEIGHT = json.loads((CHAR / "character.json").read_text(encoding="utf-8"))["height_cm"]
STANCE_PX = HEIGHT * sprites.STANCE * PPU
CAT = json.loads(CATALOG.read_text(encoding="utf-8"))
CAT.pop("_doc")
TABS = json.loads((HERE / "tabs.json").read_text(encoding="utf-8"))


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def save(path, data, indent=None):
    path.write_text(json.dumps(data, indent=indent, separators=(",", ": ") if indent
                               else (",", ":")) + "\n", encoding="utf-8")


def calibrate():
    """Convert measurements in original sheet pixels to the builder's cell space.

    anchors = knot x,y, clockwise angle, front hand x,y, other hand x,y,
    optional pivot x,y (0 uses the floor or air root), size factor, back view.
    """
    overrides, hands, tabs = {}, {}, {}
    for path in sorted(HERE.glob("*.png")):
        meta = path.with_suffix(".json")
        if not meta.exists():
            continue
        spec = read(meta)
        with Image.open(path) as src:
            rgba = sprites.key(src, "green")
        cells = sprites.split(rgba, spec["cols"], spec["rows"])
        ref = cells[0][1]
        if ref is None:
            raise ValueError(f"{path.name} missing calibration")
        ref_h = int(ref[3] - ref[1])
        base = ref_h / spec.get("calibration_px", ref_h)
        for nm, data, (img, box, origin, _) in zip(spec["cells"], spec["anchors"], cells, strict=True):
            if nm in ("calib", "-"):
                continue
            if box is None or nm in hands:
                raise ValueError(f"{path.name} missing or duplicate {nm}")
            bx, by, angle, ax, ay, cx, cy, *extra = data
            x, y, right, floor = (int(v) for v in box)
            px, py, factor, back = (extra + [0] * 4)[:4]
            factor = base * (factor or 1.0)
            scale = STANCE_PX / ref_h * factor
            if not py:
                py = max(floor, by + HEIGHT * .47 * PPU / scale) if sprites.is_air(nm) else floor - 2
            ox, oy = origin
            overrides[nm] = dict(belt=[bx-ox, by-oy, angle],
                                 pivot=[(px or bx)-ox, round(py-oy, 3)],
                                 scale=round(factor, 7), back=bool(back))
            # Derive sockets from the same crop origin and scale as build_sprites.
            hands[nm] = [[round((u-max(0, x-2))*scale, 1), round((v-max(0, y-2))*scale, 1)]
                         for u, v in ((ax, ay), (cx, cy))]
            if nm in TABS:
                tabs[nm] = tab_box(nm, (max(0, x-2), max(0, y-2)), scale)
        del cells
    expected = {f"{name}/{i}" for name, clip in CAT.items() for i in range(clip["frames"])}
    if set(hands) != expected:
        raise ValueError(f"Check frame assignments: {sorted(expected ^ set(hands))}")
    save(HERE / "overrides.json", overrides, 2)
    return hands, tabs


def tab_box(name, offset, scale):
    """Foreshortened tabs are measured on the originals, before WebP compression."""
    x, y, w, h, degrees = TABS[name]
    angle = np.deg2rad(degrees)
    c, s = np.cos(angle), np.sin(angle)
    return np.round(np.array([x-offset[0], y-offset[1], w*c, w*s, -h*s, h*c])*scale, 1)


def insignia(rgba, origin):
    """Locate the small white-on-red rank tab without joining the red lapel."""
    r, g, b, a = np.moveaxis(rgba.astype(np.int16), 2, 0)
    red = ((r > 105) & (r-g > 64) & (r-b > 55) & (g < 125) & (a > 180)).astype(np.uint8)
    white = (np.minimum(np.minimum(r, g), b) > 130) & (a > 185) & (r-b < 80)
    best, score = None, 0
    for width in (3, 5):
        closed = cv2.morphologyEx(red, cv2.MORPH_CLOSE, np.ones((width, width), np.uint8))
        cnt, ids, stats, _ = cv2.connectedComponentsWithStats(closed)
        for i in range(1, cnt):
            x, y, w, h, area = stats[i]
            if not 110 < area < 1050:
                continue
            local = np.s_[y:y+h, x:x+w]
            mask = (ids[local] == i).astype(np.uint8)
            pts = cv2.findNonZero(mask)
            center, (sw, sh), theta = cv2.minAreaRect(pts)
            if sw > sh:
                sw, sh, theta = sh, sw, theta + 90
            if not (5 <= sw <= 21 and 16 <= sh <= 52 and 1.55 < sh/sw < 5.1):
                continue
            if area < sw*sh*.68:
                continue
            inside = cv2.fillConvexPoly(np.zeros_like(mask), cv2.convexHull(pts), 1) > 0
            letters = white[local] & inside
            n = int(letters.sum())
            if n < 9 or n < .035*area or n <= score:
                continue
            angle = np.deg2rad(theta)
            across = np.array([np.cos(angle), np.sin(angle)])
            along = np.array([-across[1], across[0]])
            projection = np.argwhere(letters)[:, ::-1] @ along
            if np.ptp(projection) < .38*sh:
                continue
            xy = np.array(center)+[x, y]+origin
            best = [round(float(v), 1) for v in (*xy, *(across*(sw+1)), *(along*(sh+1)))]
            score = n
    return [best] if best is not None else []


def build_body(work):
    """Keep the stock builder's intermediate key cache and guides local."""
    hands, tabs = calibrate()
    art = work / "ArtSource/Characters" / NAME
    char = work / "Source/Characters" / NAME
    catalog = work / "Source/Animations/catalog.json"
    for path in (art, char, catalog.parent):
        path.mkdir(parents=True)
    for pattern in ("*.png", "*.json"):
        for src in HERE.glob(pattern):
            if src.name in ("overrides.json", "art.json") or src.with_suffix(".png").exists():
                shutil.copyfile(src, art / src.name)
    shutil.copyfile(CATALOG, catalog)
    shutil.copyfile(CHAR / "character.json", char / "character.json")
    # The narrower lapel detector below runs once the WebP files are ready.
    save(art / "art.json", dict(read(HERE / "art.json"), lettering=False))
    old = sprites.ROOT, sys.argv
    try:
        sprites.ROOT = work.as_posix()
        sys.argv = ["build_sprites.py", NAME]
        sprites.main()
    finally:
        sprites.ROOT, sys.argv = old
    result = char / "sprites"
    data = read(result / "sprites.json")
    images = {}
    for anim, poses in data["anims"].items():
        for i, frame in enumerate(poses):
            name = f"{anim}/{i}"
            frame["weapon_grips"] = hands[name]
            atlas = frame["atlas"]
            if atlas not in images:
                with Image.open(result / f"atlas_{atlas}.webp") as img:
                    images[atlas] = np.array(img.convert("RGBA"))
            x, y, w, h = frame["rect"]
            if name in tabs:
                frame["patches"] = [(tabs[name] + [x, y, 0, 0, 0, 0]).tolist()]
            else:
                frame["patches"] = insignia(images[atlas][y:y+h, x:x+w], (x, y))
    print("Measured chest patches:", sum(bool(f["patches"]) for clip in data["anims"].values()
                                           for f in clip))
    save(result / "sprites.json", data)
    return result


def build_portraits(dest):
    dest.mkdir(exist_ok=True)
    for name, size in (("icon", (256, 256)), ("bust", (512, 512)), ("select", (1086, 1448))):
        with Image.open(HERE / "portraits" / f"{name}.png") as src:
            if "A" not in src.getbands() or src.getchannel("A").getextrema() != (0, 255):
                raise ValueError(f"Portrait lacks transparency: {name}")
            image = src.convert("RGBa")
        image.thumbnail(size, Image.Resampling.LANCZOS)
        out = Image.new("RGBA", size)
        out.paste(image.convert("RGBA"), ((size[0]-image.width)//2, size[1]-image.height))
        out.save(dest / f"{name}.webp", lossless=True, method=5)


def weapon_cells(name):
    """Extract painted characters and canes as single connected silhouettes."""
    with Image.open(HERE / "weapon" / f"{name}.png") as image:
        rgba = np.asarray(image.convert("RGBA"))
    _, labels, stats, centers = cv2.connectedComponentsWithStats(
        (rgba[:, :, 3] > 90).astype(np.uint8))
    ids = [i for i, s in enumerate(stats) if i and s[4] > 30000]
    ids.sort(key=lambda i: (centers[i, 1] >= len(rgba)/2, centers[i, 0]))
    assert len(ids) == (4 if name == "draw_guard" else 6)
    crops = []
    for i in ids:
        x, y, w, h, _ = stats[i].tolist()
        assert min(x, y, rgba.shape[1]-x-w, len(rgba)-y-h) > 4
        box = np.s_[y-4:y+h+4, x-4:x+w+4]
        pixels = rgba[box].copy()
        mask = cv2.dilate((labels[box] == i).astype(np.uint8), np.ones((5, 5), np.uint8))
        pixels[:, :, 3] *= mask
        pixels[pixels[:, :, 3] < 8] = 0
        crops.append((Image.fromarray(pixels), np.array([x-4, y-4])))
    return crops


def build_weapon(dest):
    annotations = read(HERE / "weapon/cane.json")
    sources = {name: weapon_cells(name) for name in {p["sheet"] for p in annotations}}
    atlas = Image.new("RGBA", (2048, 2048))
    clips = {}
    x = y = 4
    row = 0
    for pose in annotations:
        sheet, cell = pose["sheet"], pose["cell"]
        src, offset = sources[sheet][cell]
        size = np.rint(np.array(src.size) * STANCE_PX / pose["stance_px"]).astype(int)
        scale = size / src.size
        img = src.convert("RGBa").resize(tuple(size), Image.Resampling.LANCZOS).convert("RGBA")
        if x + img.width + 4 > atlas.width:
            x, y, row = 4, y + row + 8, 0
        assert y + img.height + 4 <= atlas.height
        atlas.paste(img, (x, y))

        def local(point):
            return np.round((point-offset)*scale, 1).tolist()

        def polygon(vertices):
            return [np.clip(local(v), 0, size-1).tolist() for v in vertices]

        a, b = np.array(pose["shaft"], dtype=float)
        along = (b-a) / np.linalg.norm(b-a)
        side = np.array([-along[1], along[0]]) * pose["radius"]
        end = b + along*pose["radius"]
        regions = [polygon([a-side, end-side, end+side, a+side]), polygon(pose["hook"])]
        # The mahogany handle and brass hardware must not be treated as insignia.
        clothing = np.array(img)
        mask = np.zeros(clothing.shape[:2], np.uint8)
        for region in regions:
            cv2.fillPoly(mask, [np.rint(region).astype(np.int32)], 1)
        clothing[mask > 0, 3] = 0
        nm = f"{pose['clip']}/{len(clips.get(pose['clip'], []))}"
        if nm in TABS:
            tab = tab_box(nm, offset, scale.mean())
            patches = [(tab + [x, y, 0, 0, 0, 0]).tolist()]
        else:
            patches = insignia(clothing, (x, y))
        frame = dict(atlas=0, rect=[x, y, *img.size], pivot=local(pose["pivot"]),
                     belt=local(pose["belt"][:2]) + pose["belt"][2:],
                     back=pose.get("back", False), patches=patches,
                     weapon_grips=[local(p) for p in pose["hands"]],
                     weapon_lines=[[local(a), local(b)]], weapon_regions=regions,
                     baked_weapon=True, weapon_style="cane", source_pose=f"{sheet}/{cell}")
        clips.setdefault(pose["clip"], []).append(frame)
        row = max(row, img.height)
        x += img.width + 8
    atlas = atlas.crop((0, 0, max(f["rect"][0]+f["rect"][2]+4 for poses in clips.values()
                                  for f in poses), y+row+4))
    atlas.save(dest / "weapon.webp", lossless=True, method=5)
    save(dest / "weapon.json", dict(schema=1, px_per_unit=PPU, authored_cm=HEIGHT,
                                     unique_frames=len(annotations), anims=clips))


def validate(dest):
    """Test the files Godot actually decodes, including sockets and cane shafts."""
    for kind in ("sprites", "weapon"):
        bank = read(dest / f"{kind}.json")
        assert bank["schema"] == 1 and bank["px_per_unit"] == PPU == 2.2
        armed = kind == "weapon"
        counts = {a: len(seq) for a, seq in bank["anims"].items()}
        expected = ({"draw": 2, "armed": 2, "armed_run": 6} if armed else
                    {name: item["frames"] for name, item in CAT.items()})
        assert counts == expected and (armed or (len(counts), sum(counts.values())) == (42, 153))
        atlases, seen = {}, set()
        for anim, poses in bank["anims"].items():
            for i, f in enumerate(poses):
                key = f"{anim}/{i}"
                index = f["atlas"]
                if index not in atlases:
                    path = dest / ("weapon.webp" if armed else f"atlas_{index}.webp")
                    with Image.open(path) as src:
                        atlases[index] = np.array(src.convert("RGBA"))
                rgba = atlases[index]
                x, y, w, h = f["rect"]
                assert (index, x, y) not in seen, f"Duplicate source for {key}"
                seen.add((index, x, y))
                assert x > 0 and y > 0 and x+w < rgba.shape[1] and y+h < len(rgba), key
                alpha = rgba[y:y+h, x:x+w, 3]
                assert np.count_nonzero(alpha > 150) > 7000, key
                assert len(f["weapon_grips"]) == 2 and len(f["belt"]) == 3
                for point in [f["belt"][:2], *f["weapon_grips"]]:
                    u, v = map(round, point)
                    assert 0 <= u < w and 0 <= v < h and alpha[v, u] > 96, (key, point)
                if armed:
                    assert f["baked_weapon"] and f["weapon_style"] == "cane"
                    line = np.linspace(*f["weapon_lines"][0], num=32).round().astype(int)
                    assert np.all(alpha[line[:, 1], line[:, 0]] > 96), key
                    if anim == "armed":
                        assert abs(f["weapon_lines"][0][1][1] - f["pivot"][1]) < 5, key
        print(f"Validated {kind}: {len(counts)} clips, {len(seen)} distinct poses, "
              f"{len(atlases)} atlas file(s), {PPU} px/unit")


def main():
    cv2.setNumThreads(1)
    # Stage all outputs and check the decoded WebP files before publishing them.
    with tempfile.TemporaryDirectory(prefix=".pack-", dir=HERE) as temp:
        work = Path(temp)
        out = build_body(work)
        build_weapon(out)
        build_portraits(out.parent / "portraits")
        validate(out)
        for folder in ("sprites", "portraits"):
            target = CHAR / folder
            target.mkdir(exist_ok=True)
            for item in sorted((out.parent / folder).iterdir()):
                shutil.copyfile(item, target / item.name)
        for stale in (CHAR / "sprites").glob("atlas_*.webp"):
            if not (out / stale.name).exists():
                stale.unlink()


if __name__ == "__main__":
    main()
