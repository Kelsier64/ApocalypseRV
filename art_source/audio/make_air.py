"""Build candidate quiet air beds and building room tones for the ambience playground.

The air bed keeps a calm outdoors from being digitally silent. A set holds one
loop per ground (air_open, air_forest, air_dry) and one room tone per building
material (room_wood, room_metal, room_concrete). Every loop is dark, flattened
and free of birds, insects and single events, since the game varies the level.

    uv run --with numpy==2.3.5 --with soundfile==0.14.0 art_source/audio/make_air.py .godot/audio-source .godot/air-candidates

Inputs are Freesound high-quality previews, all CC0 1.0, saved as <key>.mp3 (see
SOURCES here and in make_wind.py). Needs numpy and soundfile.

Sets: "field" is recorded distant wind, "hollow" is synthesized air with slow
resonances and needs no recording, and "uneasy" is "field" over a faint low drone.
Every loop has the same A-weighted loudness, so sets compare at equal level.
"""

import argparse
from pathlib import Path

import numpy as np

from make_wind import RATE, darken, equalize, flatten, read, seamless, widen, write_ogg

SOURCES = {"trees_far": 259968, "winter_wind_01c": 117513, "trees": 150174,
           "attic": 187292, "barn": 577498, "quiet_room": 761024}
SEAM = 2.0
LOUDNESS_DBA = -30.0
PEAK_DB = -3.0

# Output -> (source, start, loop seconds, gentle low-pass corner, steep cut) in Hz.
FIELD = {
    "air_open": ("trees_far", 47.0, 26.0, 600.0, 2500.0),
    "air_forest": ("trees", 64.0, 28.0, 1100.0, 3500.0),
    "air_dry": ("winter_wind_01c", 84.0, 30.0, 500.0, 2200.0),
}
# Rooms add (frequency, gain dB, width in octaves) resonances of the shell.
ROOMS = {
    "room_wood": ("attic", 74.0, 24.0, 700.0, 2500.0, [(180.0, 5.0, 0.3), (410.0, 7.0, 0.25)]),
    "room_metal": ("barn", 118.0, 24.0, 900.0, 3000.0, [(232.0, 8.0, 0.08), (377.0, 10.0, 0.06), (611.0, 10.0, 0.05), (890.0, 8.0, 0.05)]),
    "room_concrete": ("quiet_room", 2.0, 21.0, 600.0, 2000.0, [(125.0, 4.0, 0.2), (270.0, 9.0, 0.35), (520.0, 9.0, 0.4)]),
}
# Synthesized air: (spectral slope dB per octave, low-pass corner, [(frequency,
# gain dB, width in octaves)] resonances that drift independently).
HOLLOW = {
    "air_open": (-4.5, 550.0, [(170.0, 7.0, 0.35), (390.0, 6.0, 0.3)]),
    "air_forest": (-3.0, 900.0, [(260.0, 4.0, 0.6), (720.0, 5.0, 0.6)]),
    "air_dry": (-5.0, 450.0, [(145.0, 9.0, 0.2), (310.0, 10.0, 0.15), (465.0, 7.0, 0.12)]),
}
HOLLOW_SECONDS = 32.0
# Drone partials in Hz with level in dB; close pairs beat slowly against each other.
DRONE = [(73.4, 0.0), (73.75, -2.0), (110.0, -5.0), (110.4, -6.0), (155.6, -13.0), (220.5, -16.0)]
# The drone sits in the lows, where A-weighting hides its energy, so keep it well under.
DRONE_DBA = -41.0


def a_weight(f):
    f = np.maximum(f, 1.0) ** 2
    return 1.2589 * 12194.0 ** 2 * f ** 2 / ((f + 20.6 ** 2) * np.sqrt((f + 107.7 ** 2) * (f + 737.9 ** 2)) * (f + 12194.0 ** 2))


def loudness(audio):
    return 10 * np.log10(np.mean(equalize(audio, a_weight) ** 2) + 1e-20)


def level(audio, target):
    audio = audio * 10 ** ((target - loudness(audio)) / 20)
    return audio * min(1.0, 10 ** (PEAK_DB / 20) / np.max(np.abs(audio)))


def resonances(peaks):
    def gain(f):
        octave = np.log2(np.maximum(f, 1.0))
        return 10 ** (sum(db * np.exp(-0.5 * ((octave - np.log2(at)) / width) ** 2) for at, db, width in peaks) / 20)
    return gain


def recorded(folder, source, start, seconds, corner, steep, peaks=()):
    audio = darken(read(folder, source, start, start + seconds + SEAM), corner, steep)
    if audio.shape[1] == 1: audio = np.repeat(audio, 2, axis=1)
    if peaks: audio = equalize(audio, resonances(peaks))
    return level(seamless(widen(flatten(audio)), SEAM), LOUDNESS_DBA)


def noise(rng, frames, slope):
    """Stereo noise falling by slope dB per octave; periodic, so it loops without a seam."""
    audio = rng.standard_normal((frames, 2))
    return equalize(audio, lambda f: (np.maximum(f, 30.0) / 200.0) ** (slope / 6.02))


def drift(rng, frames, depth_db):
    """Slow periodic gain in dB, from a few cycles per loop."""
    at = np.arange(frames) / frames * 2 * np.pi
    curve = sum(np.sin(cycles * at + rng.uniform(0, 2 * np.pi)) / cycles for cycles in (1, 2, 3, 5))
    return 10 ** (depth_db * curve / np.max(np.abs(curve)) / 20)


def hollow(rng, slope, corner, peaks):
    frames = round(HOLLOW_SECONDS * RATE)
    base = darken(noise(rng, frames, slope), corner, 2500.0)
    audio = base * drift(rng, frames, 1.5)[:, None]
    for at, db, width in peaks:
        band = equalize(base, lambda f: np.exp(-0.5 * ((np.log2(np.maximum(f, 1.0)) - np.log2(at)) / width) ** 2))
        audio = audio + band * ((10 ** (db / 20) - 1.0) * drift(rng, frames, 5.0))[:, None]
    return level(audio, LOUDNESS_DBA)


def drone(rng, frames):
    """Periodic partials: each frequency is rounded to whole cycles per loop."""
    at = np.arange(frames) / frames * 2 * np.pi
    audio = np.zeros((frames, 2))
    for frequency, db in DRONE:
        cycles = round(frequency * frames / RATE)
        for side in range(2):
            audio[:, side] += 10 ** (db / 20) * np.sin(cycles * at + rng.uniform(0, 2 * np.pi)) * drift(rng, frames, 3.0)
    return level(audio, DRONE_DBA)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rng = np.random.default_rng(20261222)
    rooms = {name: recorded(args.source, *spec) for name, spec in ROOMS.items()}
    field = {name: recorded(args.source, *spec) for name, spec in FIELD.items()}
    sets = {
        "field": field,
        "hollow": {name: hollow(rng, *spec) for name, spec in HOLLOW.items()},
        "uneasy": {name: level(audio + drone(rng, len(audio)), LOUDNESS_DBA) for name, audio in field.items()},
    }
    for folder, loops in sets.items():
        for name, audio in {**loops, **rooms}.items():
            write_ogg(args.output / folder / f"{name}.ogg", audio)
            print(f"{folder}/{name}: {len(audio) / RATE:.1f} s, {loudness(audio):.1f} dBA, "
                  f"{10 * np.log10(np.mean(audio ** 2)):.1f} dB RMS, seam {np.max(np.abs(audio[0] - audio[-1])):.4f}")


if __name__ == "__main__":
    main()
