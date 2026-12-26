# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Synthesize the soft palm pat on an RV window, two takes, with a fixed seed.

    uv run art_source/audio/make_window_pat.py assets/audio/rv
"""

import sys
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PEAK = 0.7
SECONDS = 0.42


def band(noise, low, high):
    spectrum = np.fft.rfft(noise)
    frequency = np.fft.rfftfreq(len(noise), 1 / RATE)
    shape = 1 / (1 + (frequency / high) ** 4)
    shape *= 1 - 1 / (1 + (frequency / low) ** 4)
    return np.fft.irfft(spectrum * shape, len(noise))


def pat(seed, pitch):
    rng = np.random.default_rng(seed)
    t = np.arange(int(RATE * SECONDS)) / RATE
    # The flesh of the palm lands first and the fingers a few milliseconds later.
    sound = np.zeros_like(t)
    for start, level, low, high, decay in ((0.004, 1.0, 70, 420, 0.020), (0.015, 0.45, 160, 1100, 0.011)):
        body = band(rng.standard_normal(len(t)), low, high)
        age = np.maximum(t - start, 0)
        envelope = (1 - np.exp(-age / 0.0016)) * np.exp(-age / decay) * (t >= start)
        sound += level * body / np.abs(body).max() * envelope
    # The loose pane answers with a few dull, quickly damped modes.
    age = np.maximum(t - 0.005, 0)
    for frequency, level, decay in ((96, 0.55, 0.055), (171, 0.38, 0.045), (268, 0.17, 0.034), (431, 0.06, 0.022)):
        sound += level * np.sin(2 * np.pi * frequency * pitch * age) * np.exp(-age / decay) * (1 - np.exp(-age / 0.003))
    sound *= np.minimum(1, (SECONDS - t) / 0.05)
    return sound / np.abs(sound).max() * PEAK


def main():
    folder = Path(sys.argv[1])
    for name, seed, pitch in (("window_pat_a", 31, 1.0), ("window_pat_b", 47, 0.93)):
        samples = (pat(seed, pitch) * 32767).astype("<i2")
        with wave.open(str(folder / f"{name}.wav"), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(RATE)
            out.writeframes(samples.tobytes())


if __name__ == "__main__":
    main()
