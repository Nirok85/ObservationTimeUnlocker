#!/usr/bin/env python3
"""Generate the 256x256 Thunderstore icon for ObservationTimeUnlocker.

Thunderstore requires a square PNG icon exactly 256x256. This script is the
source of truth for the committed packaging/thunderstore/icon.png, so the icon
can be regenerated instead of edited by hand.

    python tools/make_icon.py            # write the icon (needs Pillow)
    python tools/make_icon.py --check    # verify the committed icon (stdlib only)

--check never renders anything, so it is deterministic and independent of the
fonts installed on the machine: it validates the committed PNG itself (exact
size, a few geometry-only colour probes, and a pinned SHA-256 of its pixels).
That makes it safe to run in CI, which has neither the fonts below nor Pillow.
The fingerprint was produced by this generator with the first font in
FONT_CANDIDATES; when the design or the font changes on purpose, regenerate the
icon and update ICON_PIXEL_SHA256 in the same commit.

Design: a dark rounded tile, a hunter-green timer ring, and a bold zero - the
mod removes the wait. Pure geometry plus one glyph, no third-party artwork.
"""

from __future__ import annotations

import argparse
import hashlib
import struct
import sys
import zlib
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:  # Pillow is needed to regenerate the icon, never to check it.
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

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

# SHA-256 of the committed icon's raw RGBA pixels (256*256*4 bytes). Pinning the
# pixels instead of re-rendering the glyphs is what makes --check deterministic:
# the old check drew the icon with whatever font the machine happened to have, so
# it failed falsely on Linux/CI. This value is the output of this generator using
# Arial Bold (the first FONT_CANDIDATES entry, on Windows).
ICON_PIXEL_SHA256 = "92f4097af5dc5e51a5308b45f08535df1f9816ff10c927b091ef4878518f0399"

# Pixels painted by flat geometry only (gradient, rounded tile, timer ring) and
# never by a font: (x, y) -> expected RGBA. They catch a plainly wrong image even
# if the pinned fingerprint is ever updated by mistake.
SHAPE_PROBES = (
    ((0, 0), (0, 0, 0, 0)),                   # rounded corner, transparent
    ((255, 0), (0, 0, 0, 0)),
    ((0, 255), (0, 0, 0, 0)),
    ((255, 255), (0, 0, 0, 0)),
    ((128, 0), (*BACKGROUND_TOP, 255)),       # gradient, top edge
    ((128, 255), (*BACKGROUND_BOTTOM, 255)),  # gradient, bottom edge
    ((128, 34), (*RING, 255)),                # timer ring, top
    ((46, 116), (*RING, 255)),                # timer ring, left
)


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    from PIL import ImageFont

    for candidate in FONT_CANDIDATES:
        if Path(candidate).is_file():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def build_icon() -> Image.Image:
    from PIL import Image, ImageDraw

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


def read_png_rgba(path: Path) -> tuple[int, int, bytes]:
    """Decode an 8-bit RGBA, non-interlaced PNG into raw RGBA pixels.

    Standard library only, on purpose: --check must run where Pillow is not
    installed and no font rasterizer is involved.
    """
    data = path.read_bytes()
    if not data.startswith(PNG_SIGNATURE):
        raise ValueError("not a PNG file")

    width = height = 0
    compressed = bytearray()
    offset = len(PNG_SIGNATURE)
    while offset + 8 <= len(data):
        length, kind = struct.unpack(">I4s", data[offset:offset + 8])
        chunk = data[offset + 8:offset + 8 + length]
        offset += 12 + length
        if kind == b"IHDR":
            if length != 13:
                raise ValueError("broken IHDR chunk")
            width, height, depth, colour, compression, filtering, interlace = struct.unpack(
                ">IIBBBBB", chunk)
            if (depth, colour, compression, filtering, interlace) != (8, 6, 0, 0, 0):
                raise ValueError("expected an 8-bit RGBA, non-interlaced PNG")
        elif kind == b"IDAT":
            compressed.extend(chunk)
        elif kind == b"IEND":
            break
    if not width or not height:
        raise ValueError("missing IHDR chunk")

    stride = width * 4
    try:
        raw = zlib.decompress(bytes(compressed))
    except zlib.error as exc:
        raise ValueError(f"cannot inflate the image data: {exc}") from exc
    if len(raw) != height * (stride + 1):
        raise ValueError("unexpected image data size")

    pixels = bytearray(height * stride)
    previous = bytearray(stride)
    position = 0
    for row in range(height):
        filter_type = raw[position]
        line = bytearray(raw[position + 1:position + 1 + stride])
        position += stride + 1
        if filter_type == 1:  # Sub
            for i in range(4, stride):
                line[i] = (line[i] + line[i - 4]) & 0xFF
        elif filter_type == 2:  # Up
            for i in range(stride):
                line[i] = (line[i] + previous[i]) & 0xFF
        elif filter_type == 3:  # Average
            for i in range(stride):
                left = line[i - 4] if i >= 4 else 0
                line[i] = (line[i] + ((left + previous[i]) >> 1)) & 0xFF
        elif filter_type == 4:  # Paeth
            for i in range(stride):
                left = line[i - 4] if i >= 4 else 0
                up = previous[i]
                up_left = previous[i - 4] if i >= 4 else 0
                estimate = left + up - up_left
                distance_left = abs(estimate - left)
                distance_up = abs(estimate - up)
                distance_up_left = abs(estimate - up_left)
                if distance_left <= distance_up and distance_left <= distance_up_left:
                    predictor = left
                elif distance_up <= distance_up_left:
                    predictor = up
                else:
                    predictor = up_left
                line[i] = (line[i] + predictor) & 0xFF
        elif filter_type != 0:
            raise ValueError(f"unsupported PNG filter {filter_type} on row {row}")
        pixels[row * stride:(row + 1) * stride] = line
        previous = line
    return width, height, bytes(pixels)


def check_icon() -> int:
    """Verify the committed icon without rendering it (deterministic, no Pillow)."""
    if not ICON_PATH.is_file():
        print(f"FAIL missing {ICON_PATH.relative_to(REPO_ROOT)}")
        return 1
    try:
        width, height, pixels = read_png_rgba(ICON_PATH)
    except (OSError, ValueError) as exc:
        print(f"FAIL {ICON_PATH.relative_to(REPO_ROOT)}: {exc}")
        return 1
    if (width, height) != (SIZE, SIZE):
        print(f"FAIL icon is {width}x{height}, expected {SIZE}x{SIZE}")
        return 1
    for (x, y), expected in SHAPE_PROBES:
        start = (y * width + x) * 4
        actual = tuple(pixels[start:start + 4])
        if actual != expected:
            print(f"FAIL icon pixel ({x}, {y}) is {actual}, expected {expected}")
            return 1
    digest = hashlib.sha256(pixels).hexdigest()
    if digest != ICON_PIXEL_SHA256:
        print("FAIL committed icon.png differs from the pinned icon "
              f"(pixel sha256 {digest}); regenerate it with tools/make_icon.py and "
              "update ICON_PIXEL_SHA256 in the same commit")
        return 1
    print(f"OK   icon is {SIZE}x{SIZE} and matches the pinned fingerprint")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Generate or verify the Thunderstore icon.")
    parser.add_argument("--check", action="store_true",
                        help="verify the committed icon (deterministic; no fonts, no Pillow)")
    args = parser.parse_args(argv)

    if args.check:
        return check_icon()

    icon = build_icon()
    ICON_PATH.parent.mkdir(parents=True, exist_ok=True)
    icon.save(ICON_PATH, format="PNG", optimize=True)
    print(f"wrote {ICON_PATH.relative_to(REPO_ROOT)} ({ICON_PATH.stat().st_size} bytes)")
    digest = hashlib.sha256(icon.tobytes()).hexdigest()
    if digest != ICON_PIXEL_SHA256:
        print(f"NOTE update ICON_PIXEL_SHA256 in {Path(__file__).name} to {digest}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
