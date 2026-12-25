# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Paint the hand marks the Overprint leaves beside a doorway: uv run art_source/overprint/door_trace.py

Hands planted on the wall and dragged down it, over the scratches of many fingers, in dried printing stock.
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H, S = 512, 896, 2  # Drawn at S times the size.
COLOUR = np.array([46, 27, 22], float)
rng = np.random.default_rng(11)


def hand(x, y, size, lean, mirrored, drag):
    """One print as an ink mask: palm, thumb and fingers, then the smear its slide leaves below."""
    layer = Image.new("L", (W * S, H * S), 0)
    draw = ImageDraw.Draw(layer)
    c, s = np.cos(lean), np.sin(lean)

    def at(u, v):
        u = -u if mirrored else u
        return (x + (u * c - v * s) * size) * S, (y + (u * s + v * c) * size) * S

    def stroke(a, b, width):
        a, b, r = at(*a), at(*b), width * size * S / 2
        draw.line([a, b], fill=255, width=max(int(r * 2), 1))
        for p in (a, b): draw.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=255)

    for u, length in ((-0.30, 0.62), (-0.10, 0.76), (0.10, 0.72), (0.29, 0.55)):
        spread = u * 1.25 + rng.uniform(-0.05, 0.05)
        for near, far in ((0.42, 0.62), (0.70, 1.0)):  # The joints press less than the pads.
            stroke((u + (spread - u) * near, -0.30 - length * near), (u + (spread - u) * far, -0.30 - length * far), 0.15)
    stroke((0.42, 0.02), (0.68, -0.28), 0.17)
    draw.polygon([at(u, v) for u, v in ((-0.38, -0.30), (-0.12, -0.38), (0.14, -0.38), (0.37, -0.28), (0.46, 0.04), (0.30, 0.40), (0.02, 0.50), (-0.26, 0.42), (-0.40, 0.08))], fill=255)
    # Blurring and cutting back rounds the palm and lets the fingers run into it.
    soft = np.asarray(layer.filter(ImageFilter.GaussianBlur(size * S * 0.045)), float) / 255
    ink = np.clip((soft - 0.38) / 0.24, 0, 1)
    hollow = Image.new("L", layer.size, 0)  # The middle of the palm hardly touches the wall.
    a, r = at(0.0, 0.08), size * S * 0.17
    ImageDraw.Draw(hollow).ellipse([a[0] - r, a[1] - r * 1.3, a[0] + r, a[1] + r * 1.3], fill=255)
    ink *= 1 - 0.65 * np.asarray(hollow.filter(ImageFilter.GaussianBlur(size * S * 0.07)), float) / 255
    smear = np.zeros_like(ink)
    trail = ink * rng.uniform(0.35, 1.0, ink.shape[1])[None, :]
    steps = int(drag * S / 4)
    for i in range(steps):
        smear = np.maximum(smear, np.roll(np.roll(trail, i * 4, 0), int(i * 4 * np.sin(lean) * 0.4), 1) * (1 - i / steps) ** 1.4 * 0.62)
    return np.maximum(ink, smear)


mask = np.zeros((H * S, W * S))
scratches = Image.new("L", (W * S, H * S), 0)
pen = ImageDraw.Draw(scratches)
for _ in range(16):  # Rakes of four nails across the frame and down.
    x, y, slope, length = rng.uniform(60, 440), rng.uniform(60, 560), rng.uniform(-0.45, 0.45), rng.uniform(90, 300)
    for k in range(4):
        points = [((x + k * 15 + slope * t * length + rng.normal(0, 1.2)) * S, (y + k * 5 + t * length) * S) for t in np.linspace(0, 1, 9)]
        pen.line(points, fill=int(rng.uniform(90, 215)), width=int(rng.uniform(1.5, 4) * S / 1.4))
mask = np.maximum(mask, np.asarray(scratches.filter(ImageFilter.GaussianBlur(S * 0.7)), float) / 255 * 0.8)
for x, y, size, lean, mirrored, drag in ((165, 215, 118, -0.25, False, 330), (345, 330, 124, 0.20, True, 280), (215, 470, 112, 0.10, True, 230),
                                         (370, 565, 116, -0.35, False, 200), (120, 640, 120, 0.30, False, 130), (290, 150, 108, 0.45, True, 160)):
    mask = np.maximum(mask, hand(x, y, size, lean, mirrored, drag) * rng.uniform(0.7, 1.0))

grain = np.zeros_like(mask)
for cells, weight in ((9, 0.35), (34, 0.35), (150, 0.30)):
    noise = Image.fromarray((rng.random((cells * H // W, cells)) * 255).astype("uint8")).resize((W * S, H * S), Image.BICUBIC)
    grain += np.asarray(noise, float) / 255 * weight
layers = 0.88 + 0.12 * np.sin(np.arange(H * S) / S * 1.9)[:, None]  # The print's own layer lines.
alpha = np.clip(mask * (0.35 + 1.15 * grain) * layers, 0, 1)
edge = np.minimum.outer(np.minimum(np.arange(H * S), np.arange(H * S)[::-1]), np.full(W * S, 1e9))
edge = np.minimum(edge, np.minimum(np.arange(W * S), np.arange(W * S)[::-1])[None, :])
alpha *= np.clip(edge / (28 * S), 0, 1)
rgba = np.empty((H * S, W * S, 4))
rgba[..., :3] = COLOUR * (0.75 + 0.6 * grain[..., None])
rgba[..., 3] = alpha * 235
out = Path(__file__).resolve().parents[2] / "assets/models/overprint/door_trace.png"
Image.fromarray(rgba.clip(0, 255).astype("uint8"), "RGBA").resize((W, H), Image.LANCZOS).save(out, optimize=True)
back = Image.new("RGBA", (W, H), (128, 130, 118, 255))
preview = out.parents[3] / ".godot/art-work/overprint/door_trace_preview.png"
preview.parent.mkdir(parents=True, exist_ok=True)
Image.alpha_composite(back, Image.open(out)).save(preview)
