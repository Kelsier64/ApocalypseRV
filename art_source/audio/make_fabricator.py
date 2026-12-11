# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5"]
# ///
"""Rebuild the approved smooth fabricator motor and bearing loops."""
from pathlib import Path

import numpy as np

from make_cues import RATE, write

OUTPUT = Path(__file__).resolve().parents[2] / "assets/audio/fabricator"
SEED = 20261211 + 11
SAND = 0.2
FRAME = [(185, .07, 1), (310, .05, .8), (520, .04, .6), (870, .03, .4), (1430, .02, .3)]
# Base step rate, resonant modes (Hz, decay seconds, amplitude), bearing band.
AXES = {
    "x": (800, [(2600, .004, 1), (4100, .002, .5), (1150, .006, .4)], (500, 4500)),
    "z": (600, [(1900, .005, 1), (3000, .003, .6), (820, .008, .5)], (250, 2500)),
    "y": (400, [(1400, .006, 1), (2300, .004, .5), (600, .012, .6)], (120, 1200)),
}


def normalized(signal):
    return signal / np.max(np.abs(signal))


def band(signal, low, high):
    hz = np.fft.rfftfreq(RATE, 1 / RATE)
    gain = 1 / np.sqrt(1 + (low / np.maximum(hz, .001)) ** 4)
    gain /= np.sqrt(1 + (hz / high) ** 4)
    return np.fft.irfft(np.fft.rfft(signal) * gain, RATE)


def modes(spec, seconds=.08):
    time = np.arange(int(RATE * seconds)) / RATE
    return sum(amp * np.exp(-time / decay) * np.sin(2 * np.pi * hz * time)
               for hz, decay, amp in spec)


def resonate(signal, impulse):
    # Circular convolution preserves the resonance tail through the loop seam.
    return normalized(np.fft.irfft(np.fft.rfft(signal) * np.fft.rfft(impulse, RATE), RATE))


def frame(signal, rng, depth, wet):
    signal = signal * (1 + depth * normalized(band(rng.normal(size=RATE), 15, 90)))
    impulse = modes(FRAME, .3)
    impulse += .25 * rng.normal(size=len(impulse)) * np.exp(-np.arange(len(impulse)) / (.03 * RATE))
    return normalized(normalized(signal) * (1 - wet) + wet * resonate(signal, impulse))


def motor(rng, hz, resonances):
    steps = np.zeros(RATE)
    for k in range(hz):
        sample = round((k + rng.normal(0, .04)) / hz * RATE) % RATE
        steps[sample] += 1 + .4 * np.cos(2 * np.pi * (k % 4) / 4)
    signal = resonate(steps, modes(resonances))
    phase = 2 * np.pi * hz * np.arange(RATE) / RATE
    signal += (.08 + .1 * (1 - SAND)) * (np.sin(phase) + .35 * np.sin(2 * phase) + .12 * np.sin(3 * phase))
    signal += .12 * SAND * normalized(band(rng.normal(size=RATE), 400, 6000))
    texture = np.zeros(RATE)
    for _ in range(int(25 * SAND)):
        texture[rng.integers(RATE)] += rng.uniform(.3, 1)
    signal += .5 * resonate(texture, modes([(1800, .006, 1), (3100, .004, .6), (5200, .002, .4)]))
    return frame(normalized(signal), rng, .35, .6)


def roll(rng, low, high):
    low *= .5 + .5 * SAND
    high *= .3 + .7 * SAND
    bearings = np.zeros(RATE)
    for _ in range(int(900 * SAND)):
        bearings[rng.integers(RATE)] += rng.uniform(.1, 1)
    signal = normalized(band(bearings, low, high))
    signal += .7 * normalized(band(rng.normal(size=RATE), low * .6, high * .7))
    return frame(normalized(signal), rng, .5 * SAND, .4 + .3 * (1 - SAND))


if __name__ == "__main__":
    rng = np.random.default_rng(SEED)
    for axis, (hz, resonances, bearing_band) in AXES.items():
        for name, samples in [("motor", motor(rng, hz, resonances)), ("roll", roll(rng, *bearing_band))]:
            write(OUTPUT / f"{axis}_{name}.wav", samples[:, None] * 32767, loop=True)
