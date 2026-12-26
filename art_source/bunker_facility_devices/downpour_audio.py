# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "soundfile==0.14.0"]
# ///
"""Water falling through a ceiling onto a flooded floor, from the project's heavy rain."""
import argparse
from pathlib import Path
import sys

import numpy as np
import soundfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "art_source/audio"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from make_wind import RATE, darken, seamless, write_wav
from mire_audio import cloud

SECONDS = 7.0
SEAM = 1.0


def downpour():
    rng = np.random.default_rng(9)
    rain, rate = soundfile.read(ROOT / "assets/audio/weather/rain_heavy.wav")
    assert rate == RATE
    frames = round((SECONDS + SEAM) * RATE)
    # Slowed down, the drops land heavier, and the room keeps the top of the hiss.
    at = np.arange(frames) * .78
    near = np.interp(at, np.arange(len(rain)), rain[:, 0])
    near = darken(near[:, None], 3200, steep=8500, low=140)
    near /= np.sqrt(np.mean(near ** 2))
    drops = cloud(rng, SECONDS + SEAM, 900, 420, 2600, .5, ([0, 1], [1, 1]))[:frames, None]
    drops /= np.sqrt(np.mean(drops ** 2))
    return seamless(np.tanh((near + drops * .42) * .45), SEAM)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "assets/audio/bunker_hazards")
    audio = downpour()
    audio *= 10 ** (-1 / 20) / np.abs(audio).max()
    print("RMS %.1f dBFS" % (20 * np.log10(np.sqrt(np.mean(audio ** 2)))))
    write_wav(parser.parse_args().output / "downpour.wav", audio, True)
