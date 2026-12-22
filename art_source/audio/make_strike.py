# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the supervisor's strike: the siren beat, the incoming round, its burst and the final tone.

    uv run art_source/audio/make_strike.py
"""
import wave
from pathlib import Path

import numpy as np

RATE = 44100
OUT = Path(__file__).resolve().parents[2] / "assets/audio/strike"
rng = np.random.default_rng(5721)


def clock(seconds):
    return np.arange(int(seconds * RATE)) / RATE


def band(track, low, high):
    """Zero-phase band-pass with soft edges."""
    hertz = np.fft.rfftfreq(len(track), 1 / RATE)
    shape = 1 / (1 + (hertz / high) ** 6)
    if low:
        shape *= 1 - 1 / (1 + (hertz / low) ** 6)
    return np.fft.irfft(np.fft.rfft(track) * shape, len(track))


def noise(t, low, high):
    track = band(rng.standard_normal(len(t)), low, high)
    return track / np.abs(track).max()


def buzzer(t):
    """An iron armature on a coil: a hard 118 Hz buzz with a loose rattle on top."""
    phase = 2 * np.pi * 118 * t + 0.05 * np.sin(2 * np.pi * 9 * t)
    body = sum(np.sin(phase * n + n * n * 0.4) * a for n, a in ((1, .45), (2, .7), (3, 1.0), (4, .8), (5, .65), (7, .4), (9, .22)))
    rattle = noise(t, 1400, 3800) * np.maximum(0, np.sin(phase)) ** 4
    return band(np.tanh(1.6 * body) + 0.35 * rattle, 170, 3200)


def siren():
    t = clock(0.38)
    gate = np.minimum(1, t / 0.006) * np.minimum(1, (0.38 - t) / 0.03)
    clack = noise(t, 900, 5000) * np.exp(-t * 190)
    return buzzer(t) * gate + 0.8 * clack


def tone():
    t = clock(2.0)
    return buzzer(t) * np.minimum(1, t / 0.006) * np.minimum(1, (2.0 - t) / 0.004)


def incoming():
    """Eight seconds that end on the hit: a falling whistle, then the roar overtakes it."""
    t = clock(8.0)
    left = 8.0 - t
    pitch = 620 + 1250 * (left / 8.0) ** 0.8
    flutter = 1 + 0.010 * np.sin(2 * np.pi * 13 * t) + 0.004 * np.sin(2 * np.pi * 31 * t)
    phase = 2 * np.pi * np.cumsum(pitch * flutter) / RATE
    whistle = np.sin(phase) + 0.35 * np.sin(2 * phase + 0.4) + 0.12 * np.sin(3 * phase)
    air = noise(t, 500, 4200)
    roar = noise(t, 60, 420) * (0.7 + 0.3 * np.sin(2 * np.pi * 23 * t))
    near = np.exp(-left / 1.9)
    close = np.exp(-left / 0.45)
    return (0.40 * whistle * near * (1 - 0.6 * close) + 0.35 * air * near + 0.9 * air * close + 1.3 * roar * close) * np.minimum(1, t / 0.4)


def blast():
    t = clock(4.6)
    drop = 2 * np.pi * np.cumsum(30 + 62 * np.exp(-t * 7)) / RATE
    thump = np.sin(drop) * np.exp(-t * 3.4)
    crack = noise(t, 700, 9000) * np.exp(-t * 26)
    body = noise(t, 45, 900) * np.exp(-t * 5.2)
    tail = noise(t, 30, 260) * np.exp(-t * 1.25) * np.minimum(1, t / 0.12)
    # Road and rocket coming down again.
    debris = np.zeros_like(t)
    for _ in range(46):
        at = 0.6 + rng.gamma(2.2, 0.42)
        i = int(at * RATE)
        if i >= len(t) - 2000:
            continue
        s = t[:2000 + int(rng.integers(0, 2500))][: len(t) - i]
        debris[i:i + len(s)] += rng.uniform(0.1, 0.5) * np.sin(2 * np.pi * rng.uniform(140, 900) * s) * np.exp(-s * rng.uniform(60, 160))
    dirt = noise(t, 1500, 7000) * np.exp(-((t - 1.35) / 0.65) ** 2) * 0.10
    mix = np.tanh(1.9 * (1.25 * thump + 0.9 * crack + 1.0 * body)) + 0.55 * tail + 0.35 * debris + dirt
    return mix * np.minimum(1, (4.6 - t) / 0.4)


def thud():
    """The same burst through a roof and several floors."""
    t = clock(3.2)
    drop = 2 * np.pi * np.cumsum(27 + 38 * np.exp(-t * 6)) / RATE
    hum = np.sin(drop) * np.exp(-t * 2.6)
    shell = noise(t, 35, 190) * np.exp(-t * 2.2)
    rattle = noise(t, 1200, 3600) * np.exp(-((t - 0.32) / 0.22) ** 2) * 0.05
    return (np.tanh(1.6 * hum) + 0.8 * shell + rattle) * np.minimum(1, t / 0.012) * np.minimum(1, (3.2 - t) / 0.4)


def dud():
    t = clock(1.7)
    knock = np.sin(2 * np.pi * np.cumsum(52 + 70 * np.exp(-t * 22)) / RATE) * np.exp(-t * 13)
    slap = noise(t, 200, 2600) * np.exp(-t * 34)
    casing = sum(np.sin(2 * np.pi * f * t) * np.exp(-t * d) * a for f, d, a in ((311, 9, .30), (487, 11, .22), (842, 15, .14), (1310, 22, .08)))
    dirt = noise(t, 900, 5200) * np.exp(-((t - 0.42) / 0.26) ** 2) * 0.12
    return (np.tanh(1.7 * knock + slap) + casing + dirt) * np.minimum(1, (1.7 - t) / 0.2)


OUT.mkdir(parents=True, exist_ok=True)
for make, peak in ((siren, .7), (tone, .7), (incoming, .9), (blast, .97), (thud, .9), (dud, .85)):
    track = make()
    track *= peak / np.abs(track).max()
    with wave.open(str(OUT / f"{make.__name__}.wav"), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((track * 32767).astype("<i2").tobytes())
    print(make.__name__, round(len(track) / RATE, 2), "s, RMS", round(20 * np.log10(np.sqrt(np.mean(track ** 2))), 1), "dB")
