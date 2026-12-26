# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=11"]
# ///
"""Packs printable ASCII from the Spleen BDF files into the title screen's glyph sheets.

    uv run art_source/title_screen/make_font.py <unpacked spleen release>
"""
import sys
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "assets/fonts/spleen"
FIRST, LAST, PER_ROW = 32, 126, 16


def glyphs(path):
    """Character code to its rows of bits; every Spleen glyph fills its whole cell."""
    found, code, rows = {}, None, None
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("ENCODING "):
            code = int(line.split()[1])
        elif line == "BITMAP":
            rows = []
        elif line == "ENDCHAR":
            found[code], rows = rows, None
        elif rows is not None:
            rows.append((int(line, 16), len(line) * 4))
    return found


def sheet(release, width, height):
    font = glyphs(release / f"spleen-{width}x{height}.bdf")
    lines = (LAST - FIRST) // PER_ROW + 1
    image = Image.new("RGBA", (width * PER_ROW, height * lines), (255, 255, 255, 0))
    for code in range(FIRST, LAST + 1):
        left = (code - FIRST) % PER_ROW * width
        top = (code - FIRST) // PER_ROW * height
        for y, (bits, length) in enumerate(font[code]):
            for x in range(width):
                if bits >> (length - 1 - x) & 1:
                    image.putpixel((left + x, top + y), (255, 255, 255, 255))
    image.save(OUT / f"spleen_{width}x{height}.png", optimize=True)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for size in ((8, 16), (5, 8)):
        sheet(Path(sys.argv[1]), *size)
