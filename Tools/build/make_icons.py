#!/usr/bin/env python3
"""Builds app_icon.ico and app_icon.icns from the official logo. The logo is only resized, never redrawn.

Needs Pillow. Run it again only when logo_official.png changes, and commit the result.
"""
from pathlib import Path

from PIL import Image

BRANDING = Path(__file__).resolve().parents[2] / "Source" / "Assets" / "Branding"
ICO_SIZES = [16, 20, 24, 32, 40, 48, 64, 128, 256]


def main() -> None:
    logo = Image.open(BRANDING / "logo_official.png").convert("RGBA")
    side = max(logo.size)
    square = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    square.paste(logo, ((side - logo.width) // 2, (side - logo.height) // 2))

    def at(size: int) -> Image.Image:
        return square.resize((size, size), Image.Resampling.LANCZOS)

    ico = [at(s) for s in ICO_SIZES]
    ico[-1].save(BRANDING / "app_icon.ico", sizes=[(s, s) for s in ICO_SIZES], append_images=ico[:-1])
    icns = [at(s) for s in (32, 64, 128, 256, 512)]
    at(1024).save(BRANDING / "app_icon.icns", append_images=icns)
    for name in ("app_icon.ico", "app_icon.icns"):
        print(name, (BRANDING / name).stat().st_size, "bytes")


if __name__ == "__main__":
    main()
