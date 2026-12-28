"""Read the shipped atlases and draw socket proof sheets under review/."""
import numpy as np
from PIL import Image, ImageDraw

from pack import HERE, CHAR, CAT, read


def frames(bank):
    base = CHAR / "sprites"
    clips = read(base / (bank + ".json"))["anims"]
    images = {}
    for name in CAT if bank == "sprites" else clips:
        for num, f in enumerate(clips[name]):
            atlas = f["atlas"]
            if atlas not in images:
                filename = "weapon.webp" if bank == "weapon" else f"atlas_{atlas}.webp"
                with Image.open(base / filename) as src:
                    images[atlas] = src.convert("RGBA")
            x, y, w, h = f["rect"]
            yield f"{name}/{num}", images[atlas].crop((x, y, x+w, y+h)), f


def main():
    dest = HERE / "review"
    dest.mkdir(exist_ok=True)
    count = 0
    for bank in ("sprites", "weapon"):
        for key, image, f in frames(bank):
            if count % 42 == 0:
                page = Image.new("RGB", (1540, 1344), "#353e4b")
                draw = ImageDraw.Draw(page)
            x, y = (count % 7)*220, ((count // 7) % 6)*224
            draw.rectangle([x, y, x+218, y+222], fill="#586677")
            draw.text((x+4, y+2), key, fill="white")
            scale = min(206 / image.width, 201 / image.height, .48)
            size = tuple(round(v*scale) for v in image.size)
            img = image.resize(size, Image.Resampling.LANCZOS)
            off = np.array([x+(220-img.width)//2, y+219-img.height])
            page.paste(img, tuple(off), img)
            for p, color in zip([f["belt"][:2], *f["weapon_grips"]], ["#ffcb40", "#00ffff", "#fc74cd"]):
                a, b = np.round(off + np.array(p)*scale).astype(int)
                draw.ellipse((a-3,b-3,a+3,b+3),outline=color, width=2)
            for patch in f.get("patches", []):
                c = np.array(patch[:2])-f["rect"][:2]
                u, v = np.array(patch[2:]).reshape(2,2)/2
                outline = (off+(c + np.array([-u-v, u-v, u+v, v-u]))*scale).round().astype(int)
                draw.polygon([tuple(p) for p in outline], outline="#95fe8e")
            if count % 42 == 41:
                page.save(dest/f"sheet_{count//42}.png")
            count += 1
    if count % 42:
        page.save(dest/f"sheet_{count//42}.png")


if __name__ == "__main__":
    main()
