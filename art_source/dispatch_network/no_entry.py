# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Engrave the sealed door's plate: colour and normal map, drawn as pantograph strokes on the network's steel."""

import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
FOLDER = ROOT / "assets/materials/dispatch_network"
WIDTH, HEIGHT, OVER = 1024, 512, 2


def arc(cx, cy, rx, ry, start, end):
    return [(cx + rx * math.cos(math.radians(a)), cy + ry * math.sin(math.radians(a)))
            for a in np.linspace(start, end, 24)]


# Strokes in a cell 0.6 wide and 1 high, Y down.
LETTERS = {
    "N": [[(0, 1), (0, 0), (0.6, 1), (0.6, 0)]],
    "O": [arc(0.3, 0.3, 0.3, 0.3, 180, 360) + arc(0.3, 0.7, 0.3, 0.3, 0, 180) + [(0, 0.3)]],
    "E": [[(0.56, 0), (0, 0), (0, 1), (0.56, 1)], [(0, 0.48), (0.46, 0.48)]],
    "T": [[(0, 0), (0.6, 0)], [(0.3, 0), (0.3, 1)]],
    "R": [[(0, 1), (0, 0), (0.32, 0)] + arc(0.32, 0.26, 0.26, 0.26, -90, 90) + [(0, 0.52)], [(0.3, 0.52), (0.6, 1)]],
    "Y": [[(0, 0), (0.3, 0.5), (0.6, 0)], [(0.3, 0.5), (0.3, 1)]],
}

mask = Image.new("L", (WIDTH * OVER, HEIGHT * OVER))
draw = ImageDraw.Draw(mask)


def stroke(points, width):
    points = [(x * OVER, y * OVER) for x, y in points]
    draw.line(points, 255, int(width * OVER), "curve")
    for x, y in (points[0], points[-1]):
        r = width * OVER / 2
        draw.ellipse((x - r, y - r, x + r, y + r), 255)


def line(text, top, size, gap):
    span = len(text) * 0.6 * size + (len(text) - 1) * gap
    x = (WIDTH - span) / 2
    for letter in text:
        for points in LETTERS[letter]:
            stroke([(x + px * size, top + py * size) for px, py in points], 27)
        x += 0.6 * size + gap


line("NO", 76, 158, 62)
line("ENTRY", 282, 158, 62)
draw.rounded_rectangle([v * OVER for v in (34, 34, WIDTH - 34, HEIGHT - 34)], 20 * OVER, outline=255, width=6 * OVER)
cut = np.asarray(mask.resize((WIDTH, HEIGHT), Image.LANCZOS), dtype=np.float64) / 255

steel = np.asarray(Image.open(FOLDER / "steel.jpg").convert("RGB").crop((0, 256, WIDTH, 256 + HEIGHT)), dtype=np.float64)
rng = np.random.default_rng(1951)


def noise(blur):
    fy, fx = np.fft.fftfreq(HEIGHT)[:, None], np.fft.fftfreq(WIDTH)[None, :]
    keep = np.exp(-2 * (math.pi * blur) ** 2 * (fx ** 2 + fy ** 2))
    field = np.fft.ifft2(np.fft.fft2(rng.standard_normal((HEIGHT, WIDTH))) * keep).real
    return field / field.std()


# Old cream paint holds in the grooves, except where it has flaked to dark metal.
kept = np.clip((1.45 - 0.8 * noise(9) - 0.55 * noise(2)) / 0.5, 0, 1)
paint = np.array([176, 166, 140]) * (1 + 0.05 * noise(3))[..., None]
groove = paint * kept[..., None] + np.array([26, 23, 20]) * (1 - kept[..., None])
soft = np.asarray(Image.fromarray((cut * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(5)), dtype=np.float64) / 255
color = steel * 0.82 * (1 - 0.35 * soft * (1 - cut))[..., None]
color = color * (1 - cut[..., None]) + groove * cut[..., None]
Image.fromarray(np.clip(color, 0, 255).astype(np.uint8)).save(FOLDER / "no_entry.png")

height = -3.0 * np.asarray(Image.fromarray((cut * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.6)), dtype=np.float64) / 255
dy, dx = np.gradient(height)
normal = np.dstack((-dx, dy, np.ones_like(dx)))
normal /= np.linalg.norm(normal, axis=2, keepdims=True)
Image.fromarray(((normal * 0.5 + 0.5) * 255).round().astype(np.uint8)).save(FOLDER / "no_entry_normal.png")
print("WROTE", FOLDER / "no_entry.png")
