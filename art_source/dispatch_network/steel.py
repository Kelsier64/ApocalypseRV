# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""Grow a seamless steel sheet with the stains of the cab dispatch speaker's housing."""

from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets/models/dispatch_speaker/dispatch_speaker_metal.jpg"
TARGET = ROOT / "assets/materials/dispatch_network/steel.jpg"
SIZE = 1024
PATCH = (100, 82, 1050, 262)  # Plain housing metal, clear of screws and folded edges.

pixels = np.asarray(Image.open(SOURCE).convert("RGB").crop(PATCH), dtype=np.float64)
mean = pixels.mean(axis=(0, 1))
centered = pixels - mean
# Colour axes ordered by variance: stain brightness, then rust against gray.
_, axes = np.linalg.eigh(np.cov(centered.reshape(-1, 3).T))
channels = centered @ axes
height, width = channels.shape[:2]
window = np.outer(np.hanning(height), np.hanning(width))
fy = np.fft.fftfreq(SIZE)[:, None] * height
fx = np.fft.fftfreq(SIZE)[None, :] * width
rng = np.random.default_rng(1947)
sheet = np.zeros((SIZE, SIZE, 3))


def tiled_noise(low, high):
    """Seamless noise limited to a band of cycles per sheet, scaled to unit deviation."""
    cycles = np.hypot(np.fft.fftfreq(SIZE)[:, None], np.fft.fftfreq(SIZE)[None, :]) * SIZE
    band = (cycles >= low) & (cycles <= high)
    noise = np.fft.ifft2(np.fft.fft2(rng.standard_normal((SIZE, SIZE))) * band / np.maximum(cycles, 1)).real
    return noise / noise.std()


def sample(power, rows, columns):
    """Read the photographed spectrum between its bins; nearest bins would weave a cloth pattern."""
    top, left = np.floor(rows).astype(int), np.floor(columns).astype(int)
    down, right = rows - top, columns - left
    at = lambda r, c: power[r % height, c % width]
    return (at(top, left) * (1 - down) * (1 - right) + at(top + 1, left) * down * (1 - right)
            + at(top, left + 1) * (1 - down) * right + at(top + 1, left + 1) * down * right)


for index in range(3):
    power = np.abs(np.fft.fft2(channels[..., index] * window))
    # Average neighbouring bins, keeping the broad shape of the stains and vertical runs.
    power = sum(np.roll(power, (r, c), (0, 1)) for r in range(-2, 3) for c in range(-3, 4)) / 35
    phase = np.fft.fft2(rng.standard_normal((SIZE, SIZE)))
    amplitude = sample(power, fy, fx)
    amplitude[0, 0] = 0
    field = np.fft.ifft2(phase * amplitude).real
    # Match the photographed value distribution, which keeps the dark runs and rust blooms.
    ranks = field.ravel().argsort().argsort()
    source = np.sort(channels[..., index].ravel())
    sheet[..., index] = source[(ranks * (source.size - 1) / (ranks.size - 1)).astype(int)].reshape(SIZE, SIZE)
color = sheet @ axes.T + mean
# Crisp paint chips: dark pits, some with a rust-coloured rim.
chips = tiled_noise(24, 160) + 0.55 * tiled_noise(3, 9)
rim, pit = np.clip((chips - 2.05) / 0.12, 0, 1)[..., None], np.clip((chips - 2.35) / 0.10, 0, 1)[..., None]
color = color * (1 - rim * 0.55) + np.array([104, 74, 50]) * rim * 0.55
color = color * (1 - pit * 0.75) + np.array([40, 34, 30]) * pit * 0.75
color *= 1 + 0.035 * tiled_noise(120, 480)[..., None]
result = np.clip(color, 0, 255).astype(np.uint8)
TARGET.parent.mkdir(parents=True, exist_ok=True)
Image.fromarray(result).save(TARGET, quality=90)
print(TARGET, "seam", np.abs(result[:, 0].astype(int) - result[:, -1]).mean(), "inside", np.abs(result[:, 0].astype(int) - result[:, 1]).mean())
