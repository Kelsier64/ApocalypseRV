# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes thunder from the shape of a lightning channel.

Every short piece of a crooked channel sends out a pressure wave. Nearby pieces
arrive first, loud and sharp; the rest of the channel follows for seconds,
duller with distance. The near takes start with the crack, the far ones are only
the rumble.

    uv run art_source/audio/make_thunder.py
"""
import wave
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parents[2] / "assets/audio/weather"
SOUND_SPEED = 343.0
PIECE = 2.5
# name: (seed, metres to the channel, seconds, sample rate, tearing crackle, RMS dBFS of the loudest second)
TAKES = {
    "thunder_near_a": (11, 90.0, 6.0, 44100, 1.0, -10.0),
    "thunder_near_b": (29, 140.0, 6.5, 44100, 0.7, -10.0),
    "thunder_far_a": (43, 2600.0, 6.5, 24000, 0.0, -13.0),
    "thunder_far_b": (57, 3400.0, 7.5, 24000, 0.0, -13.0),
    "thunder_far_c": (71, 2200.0, 6.5, 24000, 0.0, -13.0),
}


def band(track, rate, low, high):
    """Zero-phase band-pass with soft edges."""
    hertz = np.fft.rfftfreq(len(track), 1 / rate)
    shape = 1 / (1 + (hertz / high) ** 4)
    shape *= 1 - 1 / (1 + (hertz / low) ** 4)
    return np.fft.irfft(np.fft.rfft(track) * shape, len(track))


def convolve(track, response):
    size = len(track) + len(response)
    return np.fft.irfft(np.fft.rfft(track, size) * np.fft.rfft(response, size), size)[:len(track)]


def channel(rng, away):
    """Points up to the cloud and then along it, wandering at several scales."""
    count = round(6500 / PIECE)
    rise = np.where(np.arange(count) < 2000 / PIECE, 1.0, 0.12)
    along = np.where(np.arange(count) < 2000 / PIECE, 0.15, 1.0) * rng.choice((-1.0, 1.0))
    steps = np.stack((np.zeros(count), along, rise), axis=1)
    for reach, amount in ((160, 0.55), (32, 0.7), (6, 0.8)):
        wander = rng.standard_normal((count // reach + 2, 3)) * amount
        at = np.arange(count) / reach
        steps += np.stack([np.interp(at, np.arange(len(wander)), wander[:, axis]) for axis in range(3)], axis=1)
    steps *= PIECE / np.linalg.norm(steps, axis=1)[:, None]
    points = np.cumsum(steps, axis=0) + (away, 0.0, 0.0)
    points[:, 2] = np.abs(points[:, 2])
    return points, steps / PIECE


def thunder(seed, away, seconds, rate, crackle):
    rng = np.random.default_rng(seed)
    points, along = channel(rng, away)
    distance = np.linalg.norm(points, axis=1)
    # A piece is loudest broadside on.
    broadside = 1 - np.sum(along * points / distance[:, None], axis=1) ** 2
    power = broadside * rng.lognormal(0.0, 0.7, len(points)) * distance.min() / distance
    arrival = (distance - distance.min()) / SOUND_SPEED + 0.02
    size = round(seconds * rate)
    track = np.zeros(size)
    edges = np.geomspace(distance.min() * 0.999, distance.max() * 1.001, 9)
    for near, far in zip(edges[:-1], edges[1:]):
        chosen = (distance >= near) & (distance < far)
        ticks = (arrival[chosen] * rate).astype(int)
        inside = ticks < size
        pulses = np.zeros(size)
        np.add.at(pulses, ticks[inside], power[chosen][inside])
        middle = np.sqrt(near * far)
        # The wave stretches and loses its treble on the way.
        length = max(8, round(0.007 * (middle / 100) ** 0.12 * rate))
        shape = np.linspace(1.0, -1.0, length)
        track += band(convolve(pulses, shape), rate, 45, 9000 / (1 + middle / 170))
    # Hills and trees smear it into a longer, darker tail.
    t = np.arange(round(3.2 * rate)) / rate
    echo = band(rng.standard_normal(len(t)), rate, 45, 900 if crackle else 420) * np.exp(-t * (1.7 if crackle else 1.1)) * np.minimum(1, t / 0.09)
    track += 0.55 * convolve(track, echo / np.sqrt(np.sum(echo ** 2)))
    track /= np.abs(track).max()
    if crackle:
        t = np.arange(size) / rate
        sparks = rng.standard_normal(size) * (rng.random(size) < 0.02 + 0.2 * np.exp(-t * 9))
        tear = band(sparks, rate, 900, 7500)
        swell = np.minimum(1, t / 0.05) * np.exp(-np.maximum(0, t - 0.05) * 7)
        # The nearest stretch lands as one blow just after the tearing starts.
        track *= 1 + 1.6 * np.exp(-((t - 0.09) / 0.07) ** 2)
        track += crackle * 0.9 * tear / np.abs(tear).max() * swell
    fade = np.minimum(1, (seconds - np.arange(size) / rate) / (seconds * 0.3)) ** 1.5
    return track * fade * np.minimum(1, np.arange(size) / (0.002 * rate))


def level(track, rate, target):
    """Bring the loudest second to the target, rounding off only what would clip."""
    window = np.ones(rate) / rate
    gain = 1.0
    for _ in range(8):
        shaped = np.tanh(track * gain / 0.96) * 0.96
        loudest = np.sqrt(convolve(np.concatenate((shaped, np.zeros(rate))) ** 2, window).max())
        gain *= 10 ** (target / 20) / loudest
    return np.tanh(track * gain / 0.96) * 0.96


if __name__ == "__main__":
    for name, (seed, away, seconds, rate, crackle, target) in TAKES.items():
        track = level(thunder(seed, away, seconds, rate, crackle), rate, target)
        with wave.open(str(OUT / f"{name}.wav"), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(rate)
            out.writeframes((track * 32767).astype("<i2").tobytes())
        power = np.abs(np.fft.rfft(track)) ** 2
        hertz = np.fft.rfftfreq(len(track), 1 / rate)
        centre = hertz[np.searchsorted(np.cumsum(power), power.sum() / 2)]
        print(f"{name}: peak {np.abs(track).max():.2f}, median power at {centre:.0f} Hz")
