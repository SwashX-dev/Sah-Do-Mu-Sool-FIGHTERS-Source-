"""Bake Jovanni's painted sheets with the shared sprite builder.

From the repo root: python -B ArtSource/Characters/Jovanni/pack.py
See README.md for registration and review. Requires Pillow, NumPy and OpenCV.
"""
import argparse
import filecmp
import hashlib
import json
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory

import cv2
import numpy as np
from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GAME = ROOT / "Source"
DEST = GAME / "Characters" / HERE.name
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "Tools" / "art"))
import build_sprites as builder
import find_patches

PPU = 2.2
HEIGHT = 186
PORTRAITS = {"icon": (256, 256), "bust": (512, 512), "select": (1086, 1448)}
ARMED = {"draw": 2, "armed": 2, "armed_run": 6}


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path, obj):
    path.write_text(json.dumps(obj, separators=(",", ":")) + "\n", encoding="utf-8")


def catalog():
    return {k: v["frames"] for k, v in read(GAME / "Animations/catalog.json").items()
            if k != "_doc"}


def sheet_names():
    return sorted({pose["sheet"] for pose in read(HERE / "overrides.json").values()})


def registrations():
    """Read the native per-cell overrides and the scale of each painted calibration pose."""
    overrides = read(HERE / "overrides.json")
    by_pose = {}
    for name in sheet_names():
        path = HERE / (name + ".png")
        sheet = read(path.with_suffix(".json"))
        assert sheet["cells"][0] == "calib"
        assert len(sheet["cells"]) == sheet["cols"] * sheet["rows"]
        with Image.open(path) as img:
            # The first tile is always isolated on these sheets.
            tile = img.crop((0, 0, img.width // sheet["cols"], img.height // sheet["rows"]))
        _, top, _, bottom = builder.bbox(builder.key(tile, "green"))
        scale = HEIGHT * builder.STANCE * PPU / float(bottom - top) * sheet.get("scale", 1)
        for name in sheet["cells"][1:]:
            if name == "-":
                continue
            reg = overrides[name]
            assert name not in by_pose and reg["sheet"] == path.stem, name
            by_pose[name] = (reg, scale * reg.get("scale", 1))
    assert by_pose.keys() == overrides.keys() == {
        f"{clip}/{i}" for clip, count in catalog().items() for i in range(count)
    }
    return by_pose


def build_body(work, out):
    """Keep the builder's previews, cache and initial atlases isolated until validated."""
    inputs = work / "ArtSource/Characters" / HERE.name
    inputs.mkdir(parents=True)
    sources = ["art.json", "overrides.json"]
    sources += [name + ext for name in sheet_names() for ext in (".json", ".png")]
    for name in sources:
        shutil.copyfile(HERE / name, inputs / name)
    (work / "Source/Animations").mkdir(parents=True)
    shutil.copyfile(GAME / "Animations/catalog.json", work / "Source/Animations/catalog.json")
    shutil.copyfile(DEST / "character.json", out / "character.json")
    original = builder.ROOT, find_patches.ROOT, sys.argv
    try:
        builder.ROOT = find_patches.ROOT = work.as_posix()
        sys.argv = ["build_sprites.py", HERE.name]
        builder.main()
    finally:
        builder.ROOT, find_patches.ROOT, sys.argv = original

    # The stock builder stores body and lettering data. Convert each hand centre
    # from the same cell as its knot to the cropped sprite's local coordinates.
    body_file = out / "sprites/sprites.json"
    data = read(body_file)
    data["authored_cm"] = HEIGHT
    marks = registrations()
    for clip, sequence in data["anims"].items():
        for i, frame in enumerate(sequence):
            reg, scale = marks[f"{clip}/{i}"]
            grips = np.array(reg["weapon_grips"]) - np.array(reg["belt"][:2])
            frame["weapon_grips"] = (grips * scale + frame["belt"][:2]).round(1).tolist()
    write(body_file, data)


def sample(image, size):
    """Downsample premultiplied alpha so fine dark contours stay clean."""
    if image.size == size:
        return image
    return image.convert("RGBa").resize(size, Image.Resampling.LANCZOS).convert("RGBA")


def portraits(out):
    for name, size in PORTRAITS.items():
        with Image.open(HERE / "portraits" / (name + ".png")) as src:
            assert src.mode == "RGBA" and src.width * size[1] == src.height * size[0]
            image = sample(src, size)
            image.save(out / "portraits" / (name + ".webp"), lossless=True, method=4)


def figures(path, count):
    """Isolate pieces by connected opaque ink, allowing tips across grid boundaries."""
    with Image.open(path) as source:
        rgba = np.array(source.convert("RGBA"))
    h, w = rgba.shape[:2]
    _, labels, stats, centers = cv2.connectedComponentsWithStats((rgba[:, :, 3] > 95).astype(np.uint8))
    ids = [k for k in range(1, len(stats)) if stats[k, 4] > 20000]
    assert len(ids) == count, (path, len(ids))
    for k in sorted(ids, key=lambda j: (centers[j, 1] > h / 2, centers[j, 0])):
        x, y, width, height, _ = stats[k].tolist()
        assert min(x, y, w - x - width, h - y - height) > 1, (path, k, "clipped")
        left, top = max(0, x - 4), max(0, y - 4)
        roi = np.s_[top:y + height + 4, left:x + width + 4]
        crop = rgba[roi].copy()
        ink = cv2.dilate((labels[roi] == k).astype(np.uint8), np.ones((5, 5), np.uint8))
        crop[:, :, 3] *= ink
        crop[crop[:, :, 3] < 6] = 0
        yield Image.fromarray(crop), np.array([left, top])


def sword_region(points):
    """Outline the gently curved material path for weapon skins, in frame pixels."""
    pommel, grip, guard, mid, tip = points
    # Stations along the painting from pommel to point, including its little guard.
    stations = np.array([pommel, grip, guard, mid, tip])
    tangents = np.gradient(stations, axis=0)
    normals = np.column_stack((-tangents[:, 1], tangents[:, 0]))
    widths = np.array([8, 8, 14, 8, 2])[:, None]
    offset = widths * normals / np.linalg.norm(normals, axis=1, keepdims=True)
    return np.vstack((stations + offset, (stations - offset)[::-1])).round(1).tolist()


def weapon(out):
    atlas = Image.new("RGBA", (2048, 2048))
    clips = {name: [] for name in ARMED}
    x = y = 5
    row = used = 0
    for source, poses in read(HERE / "weapon/anchors.json").items():
        parts = figures(HERE / "weapon" / source, len(poses))
        for (raw, origin), mark in zip(parts, poses, strict=True):
            clip, scale, floor, knot, steel = mark
            img = sample(raw, tuple(round(n * scale) for n in raw.size))
            factor = np.array(img.size) / raw.size
            def local(coords):
                return ((np.array(coords) - origin) * factor).round(1)

            if x + img.width + 5 > atlas.width:
                x, y, row = 5, y + row + 10, 0
            assert y + img.height + 5 <= atlas.height
            atlas.paste(img, (x, y))
            used = max(used, x + img.width + 5)
            path = local(steel)
            region = sword_region(path)
            cloth = np.array(img)
            cv2.fillPoly(cloth, [np.rint(region).astype(np.int32)], (0, 0, 0, 0))
            patches = [[round(float(a) + b, 1) for a, b in zip(p, (x, y, 0, 0, 0, 0))]
                       for p in find_patches.find(cloth)]
            clips[clip].append(dict(
                atlas=0, rect=[x, y, *img.size], pivot=local(floor).tolist(),
                belt=local(knot[:2]).tolist() + [knot[2]], back=False, patches=patches,
                weapon_style="steel_sword", baked_weapon=True,
                weapon_grips=[path[1].tolist()], weapon_lines=[path[[2, 4]].tolist()],
                weapon_regions=[region], blade_cm=67,
            ))
            x += img.width + 10
            row = max(row, img.height)
    atlas = atlas.crop((0, 0, used, y + row + 5))
    atlas.save(out / "sprites/weapon.webp", lossless=True, method=4)
    write(out / "sprites/weapon.json", dict(schema=1, px_per_unit=PPU, authored_cm=HEIGHT,
          blade_cm=67, unique_frames=sum(map(len, clips.values())), anims=clips))

def verify(folder, review=False):
    """Check the serialized atlases and optional visual registration sheets."""
    for name, size in PORTRAITS.items():
        with Image.open(folder / "portraits" / (name + ".webp")) as im:
            assert im.size == size and im.getchannel("A").getextrema() == (0, 255), name
    for stem, counts in (("sprites", catalog()), ("weapon", ARMED)):
        data = read(folder / "sprites" / (stem + ".json"))
        assert data["schema"] == 1 and data["px_per_unit"] == PPU
        assert {key: len(v) for key, v in data["anims"].items()} == counts
        textures, paintings = {}, set()
        seen = 0
        for clip, count in counts.items():
            for i in range(count):
                name = f"{clip}/{i}"
                f = data["anims"][clip][i]
                idx = f["atlas"]
                if idx not in textures:
                    path = "weapon.webp" if stem == "weapon" else f"atlas_{idx}.webp"
                    with Image.open(folder / "sprites" / path) as im:
                        textures[idx] = im.convert("RGBA")
                img = textures[idx]
                x, y, w, h = f["rect"]
                assert x >= 2 and y >= 2 and x + w <= img.width and y + h <= img.height, name
                part = img.crop((x, y, x + w, y + h))
                pixels = np.asarray(part)
                signature = hashlib.sha256(pixels).digest()
                assert signature not in paintings, (name, "duplicate painting")
                paintings.add(signature)
                alpha = pixels[..., 3] > 120
                assert alpha.sum() > 8000, (name, "empty")
                assert not (alpha[[0, -1]].any() or alpha[:, [0, -1]].any()), (name, "clipped")
                assert all(np.isfinite(f["pivot"] + f["belt"]))
                assert len(f["belt"]) == 3 and 1 <= len(f["weapon_grips"]) <= 2
                if stem == "weapon":
                    assert f["baked_weapon"] and len(f["weapon_grips"]) == 1
                    assert len(f["weapon_lines"]) == len(f["weapon_regions"]) == 1
                marks = [f["belt"][:2], *f["weapon_grips"]]
                for line in f.get("weapon_lines", []):
                    marks.extend(line)
                for u, v in marks:
                    a, b = round(u), round(v)
                    assert 0 <= a < w and 0 <= b < h, (name, "outside", u, v)
                    assert alpha[max(0, b-5):b+6, max(0, a-5):a+6].any(), (name, "detached", u, v)
                # A marker on the black sleeve can still pass an alpha check.
                # Sample a small neighbourhood so a knuckle outline is harmless.
                for u, v in f["weapon_grips"]:
                    a, b = round(u), round(v)
                    patch = pixels[max(0, b-6):b+7, max(0, a-6):a+7].astype(np.int16)
                    r, g, blue, opacity = patch.transpose(2, 0, 1)
                    skin = (r > 100) & (r - g > 15) & (g - blue > 3) & (g > 50) & (opacity > 120)
                    assert skin.mean() > .3, (name, "check hand", u, v)
                for patch in f.get("patches", []):
                    assert x <= patch[0] < x + w and y <= patch[1] < y + h, (name, patch)
                if review:
                    if seen % 48 == 0:
                        board = Image.new("RGB", (6 * 250, 8 * 230), "#253349")
                    draw_frame(board, part, f, name, seen % 48)
                    if seen % 48 == 47 or seen + 1 == sum(counts.values()):
                        rows = (seen % 48) // 6 + 1
                        board.crop((0, 0, board.width, 230 * rows)).save(
                            HERE / f"{stem}-review-{seen // 48}.webp", quality=94)
                seen += 1
        print(f"{stem}: {len(counts)} clips, {seen} separate frames, "
              f"{len(textures)} atlas files, {PPU} px/unit")


def draw_frame(board, part, frame, name, cell):
    """Display the stored pivot (cyan), belt knot (gold), hands (green) and sword (white)."""
    draw = ImageDraw.Draw(board)
    x, y = cell % 6 * 250, cell // 6 * 230
    px, py = frame["pivot"]
    scale = min(.47, 240 / part.width, 205 / max(py, part.height))
    dx = x + max(4, min(246 - part.width * scale, 125 - px * scale))
    dy = y + 223 - max(py, part.height) * scale
    draw.text((x + 6, y + 3), name, fill="white")
    draw.line((x, y + 223, x + 249, y + 223), fill="#486079")
    small = sample(part, tuple(round(d * scale) for d in part.size))
    board.paste(small, (round(dx), round(dy)), small)
    for color, coords in (("#ffbd45", [frame["belt"]]), ("#37f381", frame["weapon_grips"]),
                          ("#00e6ff", [frame["pivot"]]), ("white", frame.get("weapon_lines", [[]])[0])):
        for u, v, *_ in coords:
            a, b = dx + scale * u, dy + scale * v
            draw.ellipse((a - 4, b - 4, a + 4, b + 4), outline=color, width=2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="inspect packaged files without rebuilding")
    parser.add_argument("--review", action="store_true", help="also write marked contact sheets beside this script")
    args = parser.parse_args()
    cv2.setNumThreads(1)
    assert builder.PPU == PPU and read(DEST / "character.json")["height_cm"] == HEIGHT
    if args.check:
        verify(DEST, args.review)
        return
    with TemporaryDirectory(prefix="bake-", dir=HERE) as tmp:
        work = Path(tmp)
        out = work / "Source/Characters" / HERE.name
        (out / "sprites").mkdir(parents=True)
        (out / "portraits").mkdir()
        portraits(out)
        weapon(out)
        build_body(work, out)
        verify(out, args.review)
        for sub in ("portraits", "sprites"):
            to = DEST / sub
            to.mkdir(exist_ok=True)
            for path in sorted((out / sub).iterdir(), key=lambda p: p.suffix == ".json"):
                target = to / path.name
                if not target.exists() or not filecmp.cmp(path, target, shallow=False):
                    path.replace(target)


if __name__ == "__main__":
    main()
