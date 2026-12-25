# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the gear teeth clashing when the RV refuses a shift.

    uv run art_source/audio/make_gear_grind.py
"""
import wave
from pathlib import Path

import numpy as np

RATE = 44100
PEAK = 0.7
OUT = Path(__file__).resolve().parents[2] / "assets/audio/rv"
# Ringing modes of the gear pair and housing: frequency, decay in seconds, level.
MODES = ((310, .020, .55), (640, .014, .8), (1130, .011, 1.0), (1870, .008, .8), (2950, .005, .5), (4300, .003, .28))


def band(track, low, high):
    """Zero-phase band-pass with soft edges."""
    hertz = np.fft.rfftfreq(len(track), 1 / RATE)
    shape = 1 / (1 + (hertz / high) ** 6) * (1 - 1 / (1 + (hertz / low) ** 6))
    return np.fft.irfft(np.fft.rfft(track) * shape, len(track))


def grind(seed, seconds, first_rate, last_rate):
    """Uneven tooth strikes that slow down, then the lever knocks back out of the gate."""
    rng = np.random.default_rng(seed)
    t = np.arange(int((seconds + .22) * RATE)) / RATE
    strikes = np.zeros(len(t))
    at = .012
    while at < seconds:
        progress = at / seconds
        # Pressure on the lever wavers, so the clatter comes in short surges.
        surge = .65 + .35 * np.sin(2 * np.pi * (11 * at + rng.uniform(-.05, .05)))
        strikes[int(at * RATE)] = surge * rng.uniform(.45, 1) * min(1, at / .03) * (1 - .55 * progress)
        at += rng.uniform(.8, 1.2) / (first_rate + (last_rate - first_rate) * progress)
    ring_t = np.arange(int(.12 * RATE)) / RATE
    ring = sum(level * np.exp(-ring_t / decay) * np.sin(2 * np.pi * hz * rng.uniform(.98, 1.02) * ring_t)
               for hz, decay, level in MODES)
    ring += .8 * rng.standard_normal(len(ring_t)) * np.exp(-ring_t / .003)
    teeth = np.convolve(strikes, ring)[:len(t)]
    # Teeth scraping past each other between strikes.
    pressure = np.convolve(strikes, np.exp(-ring_t / .02))[:len(t)]
    scrape = band(rng.standard_normal(len(t)), 700, 3800) * pressure
    since = np.maximum(0, t - seconds)
    knock = (t >= seconds) * np.minimum(1, since / .001) * (
        np.sin(2 * np.pi * 145 * since) * np.exp(-since / .035)
        + .5 * np.sin(2 * np.pi * 410 * since) * np.exp(-since / .015))
    mix = np.tanh(.8 * (teeth + .7 * scrape + 1.1 * knock))
    mix = band(mix, 70, 7000) * np.minimum(1, t / .003) * np.minimum(1, (t[-1] - t) / .03)
    return mix * PEAK / np.abs(mix).max()


def save(name, track):
    with wave.open(str(OUT / name), "wb") as target:
        target.setnchannels(1)
        target.setsampwidth(2)
        target.setframerate(RATE)
        target.writeframes((track * 32767).astype("<i2").tobytes())


save("gear_grind_a.wav", grind(4127, .42, 92, 66))
save("gear_grind_b.wav", grind(4128, .36, 84, 62))
