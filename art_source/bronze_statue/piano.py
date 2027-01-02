"""Render the statue cues with uv run --with numpy art_source/bronze_statue/piano.py."""
from pathlib import Path
import wave

import numpy as np

AUDIO = Path("assets/audio")
RATE = 48000
STEP = RATE * 60 // 100 // 4  # Sixteenths at 100 bpm.
# Step from zero, keys, strength. Share the original attack across registers.
SCORES = [
    [(0, "Eb3 Eb5", 1), (1, "E5", .56), (3, "Bb4 A5", .82)],
    [(0, "A2 Eb5", 1), (2, "C5", .58), (3, "B4", .72), (5, "F4 Bb4", .88)],
    [(0, "Eb3 Bb4 Db5", .95), (3, "E5", .85), (4, "Eb5", .49), (6, "A3", .86)],
    [(0, "B2 F5", 1), (1, "E5", .65), (2, "Bb4", .55), (3, "Eb4 A4", .9)],
    [(0, "Eb3 A4", 1), (2, "Bb4", .47), (3, "Db5", .8), (4, "C5", .55), (6, "Gb4 B4", .78)],
    [(0, "A2 E4 Eb5", 1), (3, "Bb5", .72), (5, "A5", .49), (7, "Eb3 E5", .79)],
]
with wave.open(str(AUDIO / "bronze_statue_stop.wav")) as source:
    assert source.getframerate() == RATE
    attack = np.frombuffer(source.readframes(8400), "<i2") / 32768


def key(name, t):
    midi = 12 * (int(name[-1]) + 1) + "C D EF G A B".index(name[0]) - ("b" in name)
    hz = 440 * 2 ** ((midi - 69) / 12)
    ratio = hz / 623
    pos = t * RATE * ratio
    hammer = np.interp(pos, np.arange(len(attack)), attack, right=0)
    hammer *= np.minimum(1, ratio * 1.4) * np.clip((len(attack) - pos) / 2100, 0, 1)
    # Let two slightly mistuned strings ring past the sampled attack.
    ring = np.zeros_like(t)
    for k, gain in enumerate([1, .52, .23, .19, .08, .07], 1):
        phase = 2 * np.pi * hz * k * (1 + .00024 * k**2) * t
        ring += gain * (np.sin(phase) + .72 * np.sin(phase * 1.003)) * np.exp(-t * (2.6 + k))
    # High partials die away faster than the lower strings.
    for k in range(2, 17):
        phase = 2 * np.pi * hz * k * (1 + .00012 * k**2) * t
        ring += 1.9 * np.sin(phase + k*k) * np.exp(-t * (9 + k*2)) / k**.65
    return hammer + .31 * ring * (1 - np.exp(-800 * t))


def render(score):
    out = np.zeros(score[-1][0] * STEP + int(.85 * RATE))
    for step, notes, strength in score:
        for i, name in enumerate(notes.split()):
            start = step * STEP + i * 211
            t = np.arange(len(out) - start) / RATE
            out[start:] += strength * key(name, t) * (.71 if name[-1] in "23" else 1)
    for delay, gain in [(1621, .12), (3011, -.09), (4523, .07), (7079, .05)]:
        out[delay:] += gain * out[:-delay]
    out[-9600:] *= np.linspace(1, 0, 9600)
    return .89 * np.tanh(out * .16 / out.std())


def save(path, data):
    with wave.open(str(path), "wb") as dest:
        dest.setparams((1, 2, RATE, 0, "NONE", "NONE"))
        dest.writeframes((data * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    preview = np.zeros(len(SCORES) * STEP * 16)
    for i, score in enumerate(SCORES):
        cue = render(score)
        save(AUDIO / f"bronze_piano_{i+1}.wav", cue)
        start = i * 16 * STEP
        preview[start:start+len(cue)] = cue
        print(i+1, len(cue)/RATE, cue.std(), abs(cue).max())
    save(".godot/bronze_all.wav", preview)
    for beat in range(4 * len(SCORES)):
        start = beat * STEP * 4
        t = np.arange(2400) / RATE
        preview[start:start+len(t)] += .09 * np.sin(2*np.pi*(1550 if beat%4 == 0 else 990)*t) * np.exp(-100*t)
    save(".godot/bronze_beats.wav", preview)
