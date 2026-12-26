# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "soundfile==0.14.0"]
# ///
"""Synthesize the bunker alarm: an old motor horn that barks twice a second."""
import argparse
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "art_source/audio"))
from make_wind import RATE, darken, write_wav

SECONDS = 2.0
BARKS = 4


def horn():
    t = np.arange(round(SECONDS * RATE)) / RATE
    beat = t * BARKS / SECONDS % 1.0
    # The rotor winds up into each bark and sags after the contact opens.
    pitch = 392 * (1.0 - 0.32 * np.exp(-beat * 16) - 0.16 * np.clip((beat - .66) / .34, 0, 1))
    turns = np.cumsum(pitch) / RATE
    # Whole turns over the loop, so its ends meet.
    turns *= round(turns[-1]) / turns[-1]
    buzz = sum(np.sin(2 * np.pi * turns * k + k * k * .7) / k ** .8 for k in range(1, 22))
    gate = np.clip(beat / .03, 0, 1) * np.where(beat < .66, 1.0, np.exp(-(beat - .66) * 22))
    rattle = np.random.default_rng(6).normal(size=len(t)) * .25
    signal = np.tanh((buzz + rattle) * .9) * (gate * .97 + .03)
    # The throat of the horn passes the middle and little else.
    return darken(signal[:, None], 2600, steep=6500, low=300)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/audio/bunker_hazards")
    audio = horn()
    write_wav(parser.parse_args().output / "alarm.wav", audio * 10 ** (-3 / 20) / np.abs(audio).max(), True)
