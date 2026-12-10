#!/usr/bin/env python3
"""Generate the 256x256 Thunderstore icon for ObservationTimeUnlocker.

Thunderstore requires a square PNG icon exactly 256x256. This script is the
source of truth for the committed packaging/thunderstore/icon.png, so the icon
can be regenerated instead of edited by hand.

    python tools/make_icon.py            # write the icon
    python tools/make_icon.py --check    # verify the committed icon matches

Design: a dark rounded tile, a hunter-green timer ring, and a bold zero - the
mod removes the wait. Pure geometry plus one glyph, no third-party artwork.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

REPO_ROOT = Path(__file__).resolve().parent.parent
ICON_PATH = REPO_ROOT / "packaging" / "thunderstore" / "icon.png"
SIZE = 256

BACKGROUND_TOP = (16, 24, 34)
BACKGROUND_BOTTOM = (30, 46, 62)
RING = (67, 192, 122)
RING_SHADOW = (28, 92, 62)
GLYPH = (236, 245, 240)
CAPTION = (150, 172, 186)

FONT_CANDIDATES = (
    "C:/Windows/Fonts/arialbd.ttf",
    "C:/Windows/Fonts/segoeuib.ttf",
    "C:/Windows/Fonts/calibrib.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
)


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for candidate in FONT_CANDIDATES:
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def build_icon() -> Image.Image:
    image = Image.new("RGB", (SIZE, SIZE), BACKGROUND_TOP)
    draw = ImageDraw.Draw(image)

    # Vertical gradient background.
    for y in range(SIZE):
        blend = y / (SIZE - 1)
        color = tuple(
            round(BACKGROUND_TOP[i] + (BACKGROUND_BOTTOM[i] - BACKGROUND_TOP[i]) * blend)
            for i in range(3)
        )
        draw.line([(0, y), (SIZE, y)], fill=color)

    # Rounded tile mask, so corners are transparent instead of painted.
    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, SIZE - 1, SIZE - 1], radius=48, fill=255)
    tile = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    tile.paste(image, (0, 0), mask)

    overlay = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    odraw = ImageDraw.Draw(overlay)

    # Timer ring.
    ring_box = [46, 34, 210, 198]
    odraw.ellipse([ring_box[0] - 6, ring_box[1] - 6, ring_box[2] + 6, ring_box[3] + 6],
                  outline=(*RING_SHADOW, 160), width=10)
    odraw.ellipse(ring_box, outline=(*RING, 255), width=11)

    # Zero inside the ring.
    font_zero = load_font(112)
    text = "0"
    left, top, right, bottom = odraw.textbbox((0, 0), text, font=font_zero)
    odraw.text(
        ((SIZE - (right - left)) / 2 - left, (34 + 198) / 2 - (bottom - top) / 2 - top - 4),
        text,
        font=font_zero,
        fill=(*GLYPH, 255),
    )

    # Caption.
    font_caption = load_font(30)
    caption = "OTU"
    left, top, right, bottom = odraw.textbbox((0, 0), caption, font=font_caption)
    odraw.text(((SIZE - (right - left)) / 2 - left, 206),
               caption, font=font_caption, fill=(*CAPTION, 235))

    tile = Image.alpha_composite(tile, overlay)
    return tile


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Generate or verify the Thunderstore icon.")
    parser.add_argument("--check", action="store_true", help="compare with the committed icon")
    args = parser.parse_args(argv)

    icon = build_icon()
    if args.check:
        if not ICON_PATH.is_file():
            print(f"FAIL missing {ICON_PATH.relative_to(REPO_ROOT)}")
            return 1
        existing = Image.open(ICON_PATH).convert("RGBA")
        if existing.size != icon.size:
            print(f"FAIL icon is {existing.size}, expected {icon.size}")
            return 1
        if existing.tobytes() != icon.tobytes():
            print("FAIL committed icon.png differs from tools/make_icon.py output")
            return 1
        print("OK   icon matches the generator")
        return 0

    ICON_PATH.parent.mkdir(parents=True, exist_ok=True)
    icon.save(ICON_PATH, format="PNG", optimize=True)
    print(f"wrote {ICON_PATH.relative_to(REPO_ROOT)} ({ICON_PATH.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
