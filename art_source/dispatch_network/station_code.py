# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow", "numpy"]
# ///
"""Paints the stencil alphabet that station codes on the shelters' outer walls are cut from.

uv run art_source/dispatch_network/station_code.py
Writes assets/materials/dispatch_network/station_stencil.png: 10 columns of 128 x 176 cells.
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
GLYPHS = "0123456789ABCDEFGHJKLMNPQRSTUVWXYZ"
CELL = (128, 176)
COLUMNS = 10
FONT = ROOT / "assets/fonts/NotoSansMono-Regular.ttf"


def noise(rng: np.random.Generator, size: tuple[int, int], step: int) -> np.ndarray:
    small = rng.random((size[1] // step + 2, size[0] // step + 2)) * 255
    image = Image.fromarray(small.astype(np.uint8)).resize(size, Image.Resampling.BICUBIC)
    return np.asarray(image, dtype=float) / 255


def glyph(letter: str, index: int) -> Image.Image:
    font = ImageFont.truetype(FONT, 400)
    box = font.getbbox(letter, stroke_width=20)
    big = Image.new("L", (box[2] - box[0], box[3] - box[1]), 0)
    ImageDraw.Draw(big).text((-box[0], -box[1]), letter, fill=255, font=font, stroke_width=20)
    face = Image.new("L", CELL, 0)
    face.paste(big.resize((CELL[0] - 28, CELL[1] - 16), Image.Resampling.LANCZOS), (14, 8))
    # The bridges that hold a stencil's islands in place.
    ImageDraw.Draw(face).rectangle((CELL[0] // 2 - 4, 0, CELL[0] // 2 + 3, CELL[1]), fill=0)
    ink = np.asarray(face.filter(ImageFilter.GaussianBlur(0.9)), dtype=float) / 255
    rng = np.random.default_rng(4812 + index)
    flakes = 0.6 * noise(rng, CELL, 11) + 0.4 * noise(rng, CELL, 4)
    streaks = noise(rng, (CELL[0], 64), 6)[:1].repeat(CELL[1], 0)
    ink *= np.clip((flakes - 0.24) * 9, 0.0, 1.0) * (0.72 + 0.28 * streaks)
    return Image.fromarray((ink * 255).astype(np.uint8))


sheet = Image.new("L", (CELL[0] * COLUMNS, CELL[1] * -(-len(GLYPHS) // COLUMNS)), 0)
for index, letter in enumerate(GLYPHS):
    sheet.paste(glyph(letter, index), (index % COLUMNS * CELL[0], index // COLUMNS * CELL[1]))
paint = Image.merge("LA", (Image.new("L", sheet.size, 255), sheet)).convert("RGBA")
paint.save(ROOT / "assets/materials/dispatch_network/station_stencil.png", optimize=True)
print(FONT.name, paint.size)
