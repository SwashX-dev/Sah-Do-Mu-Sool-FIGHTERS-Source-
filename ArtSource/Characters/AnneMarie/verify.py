"""Verify geometry and generate optional contact sheets for art review.

Use python -B verify.py --proof to make temporary review pages here in proof/.
The positioning marks only appear on inspection pages, never in the game.
"""
from __future__ import annotations

import sys
from itertools import chain

import numpy as np
from PIL import Image, ImageDraw

from pack import HERE, ART, DEST, PPU, PORTRAITS, catalog, read


def sample(arr, xy, radius=4):
    x, y = [round(v) for v in xy[:2]]
    return arr[max(0, y-radius):y+radius+1, max(0, x-radius):x+radius+1]


def proofs(name, frames):
    folder = HERE / "proof"
    folder.mkdir(exist_ok=True)
    for page, offset in enumerate(range(0, len(frames), 30)):
        rows = (min(30, len(frames) - offset) + 4) // 5
        sheet = Image.new("RGB", (1500, rows * 283), "#414c61")
        draw = ImageDraw.Draw(sheet)
        for index, (label, im, frame) in enumerate(frames[offset:offset+30]):
            x, y = index % 5 * 300, index // 5 * 283
            draw.rectangle((x, y, x + 299, y + 282), fill="#4e5c76" if index % 2 else "#57647a")
            draw.text((x+6, y+3), label, fill="#ffffff")
            scale = min(.705, 290/im.width, 257/im.height)
            w, h = round(im.width * scale), round(im.height * scale)
            x += (300 - w) // 2
            y += 279 - h
            img = im.resize((w,h), Image.Resampling.LANCZOS)
            sheet.paste(img, (x,y), img)

            def point(xy):
                return tuple(round(q*scale)+v for q,v in zip(xy, (x, y)))

            for region in frame.get("weapon_regions", []):
                points = list(map(point, region))
                draw.line(points + [points[0]], fill="#8ad9ff", width=1)
            for pt, color in zip([frame["belt"], *frame["weapon_grips"]], ["#ff517f", "#25ffba", "#f6fa1a"]):
                u, v = point(pt)
                draw.ellipse((u-5, v-5, u+5, v+5), outline=color, width=2)
        sheet.save(folder / f"{name}_{page}.jpg", quality=92, subsampling=0)


def verify(proof=False):
    expected = catalog()
    assert len(expected) == 42 and sum(expected.values()) == 153
    for name, size in PORTRAITS.items():
        with Image.open(DEST / "portraits" / (name + ".webp")) as img:
            assert img.size == size and img.mode == "RGBA"
            assert img.getchannel("A").getextrema() == (0,255)
    for stem in ("sprites", "weapon"):
        armed = stem == "weapon"
        data = read(ART / (stem + ".json"))
        assert data["schema"] == 1 and data["px_per_unit"] == PPU == 2.2
        clips = data["anims"]
        if armed:
            assert data["authored_cm"] == 165 and data["unique_frames"] == 52
            assert all(a in clips and len(clips[a]) > 1 for a in ("draw", "armed", "armed_run"))
            assert len(clips["armed_run"]) == 6
            assert clips["fan_open"] == clips["fan_close"][::-1]
        else:
            assert {a:len(v) for a,v in clips.items()} == expected
        atlas, seen, rendered = {}, {}, []
        order = clips if armed else expected
        issues = []
        for name in order:
            for i, f in enumerate(clips[name]):
                label = f.get("source_pose", f"{name}/{i}")
                k = f["atlas"]
                if k not in atlas:
                    file = "weapon.webp" if armed else f"atlas_{k}.webp"
                    atlas[k] = Image.open(ART / file).convert("RGBA")
                page = atlas[k]
                x, y, w, h = f["rect"]
                assert min(x,y,w,h)>0 and x+w<=page.width and y+h<=page.height
                ident = k,x,y,w,h
                if ident in seen:
                    assert armed and seen[ident] == f
                    continue
                seen[ident] = f
                assert len(f["belt"]) == 3 and len(f["pivot"]) == 2
                assert len(f["weapon_grips"]) == 2
                if armed:
                    assert f["baked_weapon"] and f["weapon_style"] == "fans"
                    assert len(f["weapon_lines"]) == len(f["weapon_regions"]) == len(f["fan_open_degrees"]) == 2
                    assert all(0 <= v <= 180 for v in f["fan_open_degrees"])
                    assert f["weapon_grips"] == [line[0] for line in f["weapon_lines"]]
                    for u,v in chain.from_iterable(f["weapon_regions"]):
                        assert 0 <= u < w and 0 <= v < h
                im = page.crop((x, y, x+w, y+h))
                rendered.append((label, im, f))
                rgba = np.asarray(im)
                a = rgba[:,:,3]
                assert a.max() == 255 and np.count_nonzero(a>100) > 6000, label
                edge = max(a[0].max(), a[-1].max(), a[:,0].max(), a[:,-1].max())
                if edge > 128:
                    issues.append((label, "edge", int(edge)))
                r,g,b = [rgba[:,:,c].astype(int) for c in range(3)]
                skin = (r > 117) & (r>g+10) & (r>b+25) & (g>70) & (g>b+5) & (a>130)
                assert np.count_nonzero((g > np.maximum(r,b)+65) & (a>145)) < 5, (label, "chroma spill")
                for j, p in enumerate([f["belt"], *f["weapon_grips"]]):
                    assert 0 <= p[0] < w and 0 <= p[1] < h, (label, j, p)
                    if not sample(a,p,2).max() > 128:
                        issues.append((label, "empty", j))
                    if j and not sample(skin,p,5).any():
                        issues.append((label, "occluded", j))
                for j, line in enumerate(f.get("weapon_lines", [])):
                    if not sample(a, line[1],4).max()>100:
                        issues.append((label, "tip", j))
                for patch in f.get("patches", []):
                    assert x <= patch[0] < x+w and y <= patch[1] < y+h
        assert len(seen) == (data["unique_frames"] if armed else 153)
        print(f"{stem}: {len(clips)} clips, {len(seen)} unique rectangles, {len(atlas)} atlas pages")
        if proof:
            proofs(stem, rendered)
        print("Review:", issues)
        assert not issues, issues


if __name__ == "__main__":
    verify("--proof" in sys.argv)
