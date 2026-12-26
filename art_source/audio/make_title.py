# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the title screen's machine hum loop and the tick of one printed line.

    uv run art_source/audio/make_title.py
"""
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio/title"
SECONDS = 6


def hum():
    """Mains hum with a slow beat and fan air; every partial fits the loop a whole number of times."""
    count = SECONDS * RATE
    t = np.arange(count) / RATE
    rng = np.random.default_rng(48)
    mix = np.zeros(count)
    for hertz, level in ((50, .30), (100, 1.0), (100 + 1 / SECONDS, .45), (150, .16), (200, .34), (300, .12), (400, .05)):
        mix += level * np.sin(2 * np.pi * hertz * t + rng.uniform(0, 2 * np.pi))
    # Shaped in the frequency domain, so the air also loops without a seam.
    hertz = np.fft.rfftfreq(count, 1 / RATE)
    shape = 1 / (1 + (hertz / 420) ** 2) * (1 - 1 / (1 + (hertz / 90) ** 4))
    air = np.fft.irfft(shape * np.exp(2j * np.pi * rng.random(len(hertz))), count)
    mix += .8 * air / np.abs(air).max()
    return mix * .5 / np.abs(mix).max()


def tick():
    """A small relay: one dry contact and a short body."""
    t = np.arange(int(.045 * RATE)) / RATE
    rng = np.random.default_rng(7)
    contact = rng.standard_normal(len(t)) * np.exp(-t / .0012)
    body = np.sin(2 * np.pi * 1750 * t) * np.exp(-t / .004) + .6 * np.sin(2 * np.pi * 620 * t) * np.exp(-t / .008)
    mix = (.5 * contact + body) * np.minimum(1, t / .0004) * np.minimum(1, (t[-1] - t) / .01)
    return mix * .5 / np.abs(mix).max()


def save(name, track):
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / name), "wb") as target:
        target.setnchannels(1)
        target.setsampwidth(2)
        target.setframerate(RATE)
        target.writeframes((track * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    save("hum.wav", hum())
    save("tick.wav", tick())
