# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the relay station's dispatch room: relays, beacon tick, delivery tube and the thump
behind the sealed door. Everything is computed here, with no recordings.

    uv run art_source/audio/make_dispatch_room.py
"""
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio/dispatch_room"
rng = np.random.default_rng(4812)


def seconds(length):
    return np.arange(int(length * RATE)) / RATE


def band(noise, low, high):
    spectrum = np.fft.rfft(noise)
    hertz = np.fft.rfftfreq(len(noise), 1 / RATE)
    shape = 1 / (1 + (low / np.maximum(hertz, 1)) ** 4) / (1 + (hertz / high) ** 4)
    return np.fft.irfft(spectrum * shape, len(noise))


def noise(length, low, high):
    out = band(rng.standard_normal(int(length * RATE)), low, high)
    return out / np.abs(out).max()


def ring(length, modes):
    t = seconds(length)
    return sum(level * np.exp(-t / decay) * np.sin(2 * np.pi * hertz * t) for hertz, level, decay in modes)


def relay():
    """One armature: contact, then the softer bounce of its spring."""
    shift = rng.uniform(0.85, 1.25)
    out = ring(0.06, [(2350 * shift, 0.7, 0.005), (3900 * shift, 0.4, 0.003), (780 * shift, 0.5, 0.008)])
    out[: int(0.004 * RATE)] += 0.7 * noise(0.004, 1500, 9000)[: int(0.004 * RATE)]
    bounce = int(rng.uniform(0.007, 0.013) * RATE)
    out[bounce:] += 0.35 * out[:-bounce]
    return out


def place(track, sound, at, gain=1.0):
    """Adds a sound to a loop, wrapping its tail around the end."""
    index = (int(at * RATE) + np.arange(len(sound))) % len(track)
    np.add.at(track, index, sound * gain)


def chatter():
    """Eight seconds of a few relays each keeping their own time, over transformer hum."""
    length = 8.0
    t = seconds(length)
    track = 0.035 * (np.sin(2 * np.pi * 100 * t) + 0.5 * np.sin(2 * np.pi * 200 * t) + 0.2 * np.sin(2 * np.pi * 300 * t))
    for _ in range(9):
        steps = int(rng.integers(5, 23))
        voice, gain, start = relay(), rng.uniform(0.1, 0.45), rng.uniform(0, length)
        for step in range(steps):
            if rng.random() < 0.72:
                place(track, voice, start + step * length / steps, gain * rng.uniform(0.7, 1.0))
    return track


def tick():
    """An escapement jumping one tooth inside an iron box."""
    out = ring(0.32, [(1480, 0.55, 0.012), (2910, 0.35, 0.007), (410, 0.5, 0.05), (640, 0.25, 0.035)])
    out[: int(0.003 * RATE)] += noise(0.003, 2000, 10000)
    late = int(0.085 * RATE)
    out[late:] += 0.4 * out[:-late]
    return out


def suction(length=3.6):
    """Air takes the goods, rushes through the pipe and dies behind the wall."""
    t = seconds(length)
    rise = np.clip(t / 0.18, 0, 1) ** 2 * np.clip((length - t) / 0.75, 0, 1) ** 1.5
    air = noise(length, 180, 1500) * 0.7 + noise(length, 60, 240) * 0.6
    pipe = sum(np.sin(2 * np.pi * hertz * t + 3 * np.sin(2 * np.pi * 1.7 * t)) for hertz in (118, 177, 296)) * 0.1
    out = (air + pipe) * rise
    for joint in np.arange(0.35, 3.0, 0.27):
        knock = ring(0.2, [(170, 0.6, 0.05), (520, 0.3, 0.02)]) * rng.uniform(0.25, 0.6)
        at = int((joint + rng.uniform(-0.05, 0.05)) * RATE)
        out[at : at + len(knock)] += knock[: len(out) - at]
    return out


def thump():
    """Something takes the delivery, on the other side of steel and concrete."""
    out = ring(1.3, [(47, 1.0, 0.24), (71, 0.6, 0.16), (128, 0.25, 0.08)])
    body = noise(1.3, 40, 260) * np.exp(-seconds(1.3) / 0.06) * 0.7
    drag = noise(1.3, 60, 420) * np.exp(-(((seconds(1.3) - 0.62) / 0.16) ** 2)) * 0.16
    return out + body + drag


def hatch():
    """The port's lever and its iron door."""
    out = np.zeros(int(0.9 * RATE))
    for at, gain in ((0.0, 0.6), (0.16, 1.0)):
        hit = ring(0.6, [(212, 0.8, 0.09), (347, 0.5, 0.07), (911, 0.3, 0.035), (1730, 0.2, 0.015)])
        hit[: int(0.01 * RATE)] += 0.5 * noise(0.01, 500, 5000)
        start = int(at * RATE)
        out[start : start + len(hit)] += gain * hit
    return out


def lock():
    """The machine closes its bar over the battery."""
    out = np.zeros(int(1.1 * RATE))
    t = seconds(0.45)
    out[: len(t)] += 0.22 * np.sin(2 * np.pi * (90 + 60 * t) * t) * np.clip(t / 0.05, 0, 1)
    hit = ring(0.6, [(143, 1.0, 0.1), (389, 0.6, 0.06), (1210, 0.3, 0.02)])
    hit[: int(0.012 * RATE)] += noise(0.012, 400, 6000)
    start = int(0.45 * RATE)
    out[start : start + len(hit)] += hit
    return out


def save(name, sound, peak, loop=False):
    if not loop:
        fade = int(0.01 * RATE)
        sound[-fade:] *= np.linspace(1, 0, fade)
    sound = sound / np.abs(sound).max() * peak
    with wave.open(str(OUT / f"{name}.wav"), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes((sound * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    save("relays", chatter(), 0.6, loop=True)
    save("tick", tick(), 0.7)
    save("suction", suction(), 0.8)
    save("thump", thump(), 0.9)
    save("hatch", hatch(), 0.8)
    save("lock", lock(), 0.85)
