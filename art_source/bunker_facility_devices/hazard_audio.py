# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "soundfile==0.14.0"]
# ///
"""Render mono bunker sounds from the credited previews in assets/audio/bunker_hazards."""
import argparse
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "art_source/audio"))
from make_interactions import cut, mix, take, time
from make_wind import darken, fade, read, seamless, write_wav


def render(source, output):
    def save(name, signal, rms_db, loop=False):
        signal = signal - np.mean(signal)
        gain = min(10**(-1/20) / np.max(np.abs(signal)), 10**(rms_db/20) / np.sqrt(np.mean(signal**2)))
        audio = signal[:, None] * gain
        if loop:
            assert abs(audio[0, 0] - audio[-1, 0]) < .1
        else:
            fade(audio, .002, .028)
        write_wav(output / f"{name}.wav", audio, loop)

    # Heel contact comes first. Keep each splash below the next footfall.
    for suffix, concrete, start in [
        ("", "a", .72), ("_b", "b", 1.23), ("_c", "c", 2.27), ("_d", "d", 2.81)
    ]:
        foot = cut("player/step_concrete_" + concrete, .32)
        splash = take(source, 861369, start, start + .48, low=150, high=6900, tail=.12)
        save("wade" + suffix, mix((0, .64 * foot), (.024, splash)), -21)

    # Late, separate impacts let the listener hear fragments settle.
    stones = take(source, 567249, 1.72, 3.81, low=76, high=7100, tail=.28)
    save("fall", np.tanh(stones * 1.7), -18)

    # The warning and the jet follow the two hazard phases exactly.
    t = time(1.10)
    whistle = np.sin(2*np.pi*(510*t + 115*t**2 + .022*np.sin(36*t)))
    hiss = take(source, 493558, .21, 1.31, low=490, high=6600)
    save("pressure", (.73*hiss + .16*whistle) * (.17 + t**1.6), -21)
    jet = take(source, 493558, 1.355, 3.005, low=135, high=6550, tail=.34)
    save("vent", jet, -15)

    # Short irregular bursts followed by the mains buzz dying out.
    t = time(.19)
    rng = np.random.default_rng(318)
    noise = rng.uniform(-1, 1, len(t))
    bursts = np.interp(t, [0, .005, .027, .038, .046, .065, .091, .109, .126, .153, .19],
                       [0, 1, .32, .08, .85, .64, .04, .7, .14, .22, 0])
    spark = .55*np.diff(noise, prepend=0) * bursts
    spark += (.19*np.sin(2*np.pi*120*t) + .12*np.sin(2*np.pi*480*t)) * np.exp(-15*t)
    save("arc", spark, -19)

    # A restrained, local machine sound under the existing starter.
    motor = read(source, "748274", .36, 9.64).mean(axis=1, keepdims=True)
    motor = darken(motor, 1900, 5400, 52)
    save("generator", seamless(motor, .84)[:, 0], -16, loop=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previews", type=Path, help="CC0 previews named <sound ID>.mp3")
    parser.add_argument("--output", type=Path, default=ROOT / "assets/audio/bunker_hazards")
    args = parser.parse_args()
    render(args.previews, args.output)
