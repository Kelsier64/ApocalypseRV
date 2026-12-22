"""Cut the quiet outdoor air beds and the room tones of walk-in buildings.

The air bed keeps a calm outdoors from being digitally silent: one loop for open,
wooded and dry ground. Every loop is dark, flattened and free of birds, insects
and single events, since the game varies the level, and all have the same
A-weighted loudness. Their loop flag is set in the Godot import file.

    uv run --with numpy==2.3.5 --with soundfile==0.14.0 art_source/audio/make_air.py .godot/audio-source assets/audio

Inputs are the Freesound high-quality previews listed in
assets/audio/ambience/README.md, saved as <SOURCES key>.mp3 in one folder.
"""

import argparse
from pathlib import Path

import numpy as np

from make_wind import RATE, darken, equalize, flatten, read, seamless, widen, write_ogg

SOURCES = {"trees_far": 259968, "winter_wind_01c": 117513, "trees": 150174,
           "barn": 577498, "quiet_room": 761024}
SEAM = 2.0
LOUDNESS_DBA = -30.0
PEAK_DB = -3.0

# Output -> (source, start, loop seconds, gentle low-pass corner, steep cut) in Hz.
AIR = {
    "air_open": ("trees_far", 47.0, 26.0, 600.0, 2500.0),
    "air_forest": ("trees", 64.0, 28.0, 1100.0, 3500.0),
    "air_dry": ("winter_wind_01c", 84.0, 30.0, 500.0, 2200.0),
}
# Buildings add (frequency, gain dB, width in octaves) resonances of the shell.
BUILDINGS = {
    "building_metal": ("barn", 118.0, 24.0, 900.0, 3000.0, [(232.0, 8.0, 0.08), (377.0, 10.0, 0.06), (611.0, 10.0, 0.05), (890.0, 8.0, 0.05)]),
    "building_concrete": ("quiet_room", 2.0, 21.0, 600.0, 2000.0, [(125.0, 4.0, 0.2), (270.0, 9.0, 0.35), (520.0, 9.0, 0.4)]),
}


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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    for name, spec in {**AIR, **BUILDINGS}.items():
        audio = recorded(args.source, *spec)
        write_ogg(args.output / f"ambience/{name}.ogg", audio)
        print(f"{name}: {len(audio) / RATE:.1f} s, {loudness(audio):.1f} dBA")


if __name__ == "__main__":
    main()
