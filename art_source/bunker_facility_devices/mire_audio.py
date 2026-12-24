# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "soundfile==0.14.0"]
# ///
"""Boots in a skinned-over flood, gas bursting from it and a man choking under water. See assets/audio/bunker_hazards."""
import argparse
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "art_source/audio"))
from make_interactions import band, cut, mix, norm, take, time
from make_wind import fade, write_wav

TAU = 2 * np.pi


def bubble(rng, freq, rise, length):
    """One air bubble: a sine that climbs as it nears the surface and dies away."""
    t = time(length)
    pitch = freq * (1 + rise * (t / length) ** 1.5)
    phase = np.cumsum(pitch) / 44100 * TAU + rng.uniform(0, TAU)
    return np.sin(phase) * np.minimum(1, t / .0025) * np.exp(-t * 4.2 / length)


def cloud(rng, seconds, count, low, high, rise, shape):
    """Many bubbles; shape gives how likely one is at each point in time."""
    out = np.zeros(round((seconds + .15) * 44100))
    grid = np.linspace(0, 1, 200)
    weight = np.interp(grid, *shape)
    for at in rng.choice(grid, count, p=weight / weight.sum()):
        freq = low * (high / low) ** rng.beta(1.4, 2.2)
        tone = bubble(rng, freq, rng.uniform(.3, 1) * rise, np.clip(14 / freq, .008, .075))
        start = round((at * seconds + rng.uniform(0, .006)) * 44100)
        size = min(len(tone), len(out) - start)
        out[start:start + size] += tone[:size] * (low / freq) ** .45 * rng.uniform(.3, 1)
    return norm(out)


def suck(rng, seconds, low, high):
    """Air drawn in behind a lifted sole: a narrow noise band that climbs and tears."""
    t = time(seconds)
    raw = rng.normal(size=len(t))
    steps = [band(raw, f * .72, f * 1.3) for f in np.geomspace(low, high, 6)]
    where = (t / seconds) ** 1.4 * 5
    sweep = sum(np.maximum(0, 1 - np.abs(where - i)) * layer for i, layer in enumerate(steps))
    flutter = .55 + .45 * np.sign(np.sin(TAU * (26 * t + 30 * t ** 2))) * rng.uniform(.6, 1)
    return norm(sweep * flutter * np.sin(np.pi * t / seconds) ** .8)


# Shouts and gargles in the drowning recording: start and end in the preview, then when each one sounds and how loud.
DROWNINGS = {
    "a": [(11.08, 11.52, .02, .9), (11.95, 12.72, .42, 1), (12.88, 13.36, 1.22, .85), (13.72, 14.46, 1.78, .6)],
    "b": [(3.18, 3.62, .02, .9), (1.40, 2.26, .44, 1), (9.22, 9.66, 1.34, .8), (13.72, 14.46, 1.84, .6)],
}


def drown(rng, source, cuts):
    """A man choking under water. Each gulp of air chops his voice and leaves as a bubble."""
    layers = []
    for start, end, at, level in cuts:
        voice = band(take(source, 488957, start, end, low=130, high=1700, tail=.09), 150, 1500)
        chop = np.zeros(len(voice))
        t = time(end - start)[:len(voice)]
        gulp = 0.0
        while gulp < end - start - .03:
            gap = rng.uniform(.085, .13)
            chop += np.exp(-((t - gulp - .035) / .034) ** 2)
            air = np.tanh(2 * bubble(rng, rng.uniform(170, 290), rng.uniform(.7, 1.3), .10))
            layers.append((at + gulp, .42 * level * rng.uniform(.6, 1) * air))
            layers.append((at + gulp + .015, .16 * level * cloud(rng, .09, 9, 380, 1700, .9, ([0, .3, 1], [.4, 1, .2]))))
            gulp += gap
        layers.append((at, level * voice * (.42 + .58 * np.minimum(1, chop))))
    # The voice is gone and only the last of the air still comes up.
    for at, level in [(2.66, .34), (2.80, .28), (3.12, .2)]:
        layers.append((at, level * bubble(rng, rng.uniform(190, 260), 1.1, .11)))
    return mix(*layers)


def save(folder, name, signal, rms_db):
    signal = band(signal, 55, 5200)
    gain = min(10 ** (-1.5 / 20) / np.max(np.abs(signal)), 10 ** (rms_db / 20) / np.sqrt(np.mean(signal ** 2)))
    write_wav(folder / f"{name}.wav", fade(signal[:, None] * gain, .002, .05))


def render(folder, previews):
    for index, letter in enumerate("abcde"):
        rng = np.random.default_rng(7100 + index)
        sole = band(cut("player/step_concrete_" + "abcd"[index % 4], .30, .8), 60, 420)
        slop = band(cut("bunker_hazards/wade" + ["", "_b", "_c", "_d"][index % 4], .42, rng.uniform(.60, .72)), 110, 1500)
        press = cloud(rng, .16, 26, 170, 1300, .5, ([0, .15, 1], [.2, 1, .1]))
        lift = cloud(rng, .20, 38, 230, 2100, 1.4, ([0, .6, 1], [.1, 1, .5]))
        pull = suck(rng, rng.uniform(.17, .24), 260, 1250)
        away = rng.uniform(.21, .26)
        save(folder, "mire_step_" + letter, mix((0, .55 * sole), (.018, .8 * slop), (.02, .5 * press),
                                               (away, .62 * pull), (away + .05, .6 * lift)), -20)
    for index, letter in enumerate("abcd"):
        rng = np.random.default_rng(7200 + index)
        big = bubble(rng, rng.uniform(120, 210), rng.uniform(1.1, 1.8), rng.uniform(.10, .15))
        skin = band(rng.normal(size=1300), 500, 3000) * np.exp(-np.arange(1300) / 220)
        after = cloud(rng, .24, 7 + index * 2, 260, 1200, .8, ([0, .2, 1], [.3, 1, .1]))
        save(folder, "mire_bubble_" + letter, mix((0, big), (.052, .28 * skin), (.07, .34 * after)), -22)
    if previews is None: return
    for index, (letter, cuts) in enumerate(DROWNINGS.items()):
        save(folder, "drown_" + letter, drown(np.random.default_rng(7300 + index), previews, cuts), -17)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previews", type=Path, nargs="?", help="folder with 488957.mp3, for the drowning only")
    parser.add_argument("--output", type=Path, default=ROOT / "assets/audio/bunker_hazards")
    args = parser.parse_args()
    render(args.output, args.previews)
