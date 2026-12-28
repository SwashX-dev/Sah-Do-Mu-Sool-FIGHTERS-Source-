"""Contact sheets of the shipped arm cuts, including the actual ultimate poses.
Reads final compressed files from disk. No game launch or access to saves.
"""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from bake_outfits import ROOT, OUT, source_sets
from bare_arms import CUTS

# One key pose from each UltimateTimeline / FighterView sequence.
ULTIMATE = {
    "annemarie": ("twin_tempest", 7), "gavin": ("block", 0),
    "isaiah": ("heavy_side", 2), "jonathan": ("air_d", 2),
    "jovanni": ("light3", 2), "kaden": ("special_d", 2),
    "kyle": ("light3", 2), "logan": ("procrastinate", 2),
    "mason": ("block", 1), "mastergeorge": ("special_n", 2),
    "natalie": ("special_n", 2), "noel": ("heavy_side", 2),
    "nolan": ("special_n", 2), "owen": ("throw_f", 2),
    "younggeorge": ("special_d", 3),
}
POSES = [("idle", 0), ("run", 2), ("jump", 1), ("light1", 1), ("block", 1), ("armed", 0)]
PAPER = "#242f40"
GOLD = "#f7cf8d"


def label(draw, pos, text, size=16, color=GOLD):
    try:
        font = ImageFont.truetype("DejaVuSans.ttf", size)
    except OSError:
        font = ImageFont.load_default(size)
    draw.text(pos, text, font=font, fill=color)


def place(canvas, image, box):
    x, y, w, h = box
    copy = image.copy()
    copy.thumbnail((w, h), Image.Resampling.LANCZOS)
    canvas.paste(copy, (x + (w-copy.width)//2, y + h-copy.height), copy)


def review(dest, folder):
    name = folder.name.lower()
    poses = POSES + [ULTIMATE[name]]
    result = Image.new("RGB", (7*300, 892), PAPER)
    draw = ImageDraw.Draw(result)
    label(draw, (17, 10), folder.name + "   /   Studio fittings", 25)
    thumbs = {}
    for row, cut in enumerate(CUTS):
        frames = {}
        for file, entries, _ in source_sets(folder/"sprites"):
            matching = [(a, i, f) for a, i, f in entries if (a, i) in poses]
            if not matching:
                continue
            atlas = Image.open(OUT/name/cut/file.name).convert("RGBA")
            for anim, i, frame in matching:
                x, y, w, h = frame["rect"]
                frames[anim, i] = atlas.crop((x, y, x+w, y+h))
        for col, key in enumerate(poses):
            left, top = 300*col, 48 + 417*row
            draw.rectangle((left+3, top, left+297, top+410), fill="#394960" if row else "#324056")
            pose = "ultimate" if col == 6 else key[0]
            label(draw, (left+12, top+9), f"{cut.capitalize()}   /   {pose}", 17)
            place(result, frames[key], (left+5, top+35, 290, 368))
        thumbs[cut] = frames["idle", 0]
    result.save(dest/f"{name}.png")
    return thumbs


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT/"build/outfit_preview/arms")
    args = parser.parse_args()
    dest = args.output
    dest.mkdir(exist_ok=True, parents=True)
    roster = sorted(p for p in (ROOT/"Source/Characters").iterdir() if p.name.lower() in ULTIMATE)
    sheets = {cut: Image.new("RGB", (5*278, 3*426), PAPER) for cut in CUTS}
    for i, folder in enumerate(roster):
        for cut, idle in review(dest, folder).items():
            x, y = (i % 5)*278, (i // 5)*426
            sheet = sheets[cut]
            draw = ImageDraw.Draw(sheet)
            draw.rectangle((x+3, y+3, x+275, y+423), fill="#34455b")
            label(draw, (x+13, y+11), folder.name + "   /   " + cut, 17)
            place(sheet, idle, (x+4, y+33, 270, 380))
        print(folder.name, flush=True)
    for cut, image in sheets.items():
        image.save(dest/f"_all_{cut}.png")


if __name__ == "__main__":
    main()
