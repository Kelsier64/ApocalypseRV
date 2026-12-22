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


def rubble(t):
    """Short clusters of stone impacts, with lighter chips trailing the first bounce."""
    track = np.zeros_like(t)
    s = t[:int(0.08 * RATE)]
    for _ in range(62):
        at = 0.23 + rng.gamma(2.3, 0.32)
        size = rng.uniform(0.3, 1.0)
        level = size ** 2 * np.exp(-at * 0.85)
        for bounce in range(3):
            start = int(at * RATE)
            if start + len(s) > len(t):
                break
            knock = noise(s, 180 / size, 1200 / size) * np.exp(-s * 105 / size)
            chip = noise(s, 1600, 8400) * np.exp(-s * 315)
            track[start:start + len(s)] += level * (knock + 0.75 * chip)
            at += rng.uniform(0.018, 0.105) / (bounce + 1)
            level *= 0.48
    return track


def blast():
    t = clock(4.6)
    # A pressure front followed by a short rarefaction. No sustained pitch.
    x = t / 0.004
    front = (1 - x) * np.exp(-x)
    crack = noise(t, 590, 9400) * np.exp(-t * 39)
    rip = noise(t, 145, 2800) * np.exp(-t * 5.8)
    body = noise(t, 55, 370) * np.exp(-t * 3.7)
    roll = noise(t, 29, 104) * np.exp(-t * 2.15)
    # Uneven reflections broaden the initial report before the outdoor bus takes over.
    report = 1.4 * front + 1.7 * crack + 1.15 * rip + 1.3 * body
    reflected = band(report, 70, 1600)
    for delay, gain in ((0.019, -0.48), (0.057, 0.42), (0.123, 0.35), (0.203, -0.27), (0.34, 0.2)):
        i = int(delay * RATE)
        report[i:] += gain * reflected[:-i]
    air = noise(t, 85, 1550) * np.exp(-t * 2.25)
    surge = 0.7 + 0.55 * noise(t, 3, 21)
    mix = np.tanh(1.95 * (report + 1.85 * roll + 0.95 * surge * air)) + 0.47 * rubble(t)
    return band(mix, 25, 13500) * np.minimum(1, t / 0.0003) * np.minimum(1, (4.6 - t) / 0.4)


def thud(burst):
    """The outdoor report through the roof, with a little loose grit overhead."""
    t = clock(3.2)
    through_roof = band(burst, 32, 220)[:len(t)]
    rattle = noise(t, 440, 3100) * np.exp(-((t - 0.34) / 0.21) ** 2)
    grit = band(rubble(t), 250, 2800)
    return (through_roof + 0.06 * rattle + 0.23 * grit) * np.minimum(1, t / 0.004) * np.minimum(1, (3.2 - t) / 0.4)


def dud():
    t = clock(1.7)
    knock = np.sin(2 * np.pi * np.cumsum(52 + 70 * np.exp(-t * 22)) / RATE) * np.exp(-t * 13)
    slap = noise(t, 200, 2600) * np.exp(-t * 34)
    casing = sum(np.sin(2 * np.pi * f * t) * np.exp(-t * d) * a for f, d, a in ((311, 9, .30), (487, 11, .22), (842, 15, .14), (1310, 22, .08)))
    dirt = noise(t, 900, 5200) * np.exp(-((t - 0.42) / 0.26) ** 2) * 0.12
    return (np.tanh(1.7 * knock + slap) + casing + dirt) * np.minimum(1, (1.7 - t) / 0.2)


def write(name, track, peak):
    track = track * (peak / np.abs(track).max())
    with wave.open(str(OUT / f"{name}.wav"), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((track * 32767).astype("<i2").tobytes())
    print(name, round(len(track) / RATE, 2), "s, RMS", round(20 * np.log10(np.sqrt(np.mean(track ** 2))), 1), "dB")


OUT.mkdir(parents=True, exist_ok=True)
write("siren", siren(), .7)
write("tone", tone(), .7)
write("incoming", incoming(), .9)
burst = blast()
write("blast", burst, .97)
write("thud", thud(burst), .9)

# Keep the original dud's noise sequence independent of changes to the burst.
rng = np.random.default_rng(5721)
rng.bit_generator.advance(1_963_449)
write("dud", dud(), .85)
