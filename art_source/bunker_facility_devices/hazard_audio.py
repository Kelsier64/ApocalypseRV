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
from make_wind import RATE, darken, fade, read, seamless, write_wav


def loudness(signal):
    """A-weighted RMS, so a bass-heavy take matches a bright one by ear."""
    f = np.fft.rfftfreq(len(signal), 1/RATE)**2
    weight = 1.2589 * 12194**2 * f**2 / (
        (f + 20.6**2) * np.sqrt((f + 107.7**2) * (f + 737.9**2)) * (f + 12194**2))
    return np.sqrt(2 * np.sum(np.abs(np.fft.rfft(signal) * weight)**2)) / len(signal)


def struck(source, name, start, end, **tone):
    """A cut that begins at its first clear contact, in step with the visible motion."""
    signal = take(source, name, start, end, **tone)
    return signal[max(0, np.argmax(np.abs(signal) > .2) - round(.003*RATE)):]


def decay(signal, hold, seconds):
    t = np.arange(len(signal)) / RATE
    return signal * np.exp(-np.maximum(0, t - hold) / seconds)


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

    def save_takes(name, takes):
        """Match the takes by ear. The highest peak of the set reaches -1 dBFS."""
        takes = [(x - np.mean(x)) / loudness(x - np.mean(x)) for x in takes]
        gain = 10**(-1/20) / max(np.max(np.abs(x)) for x in takes)
        for suffix, x in zip("abcd", takes):
            write_wav(output / f"{name}_{suffix}.wav", fade(x[:, None] * gain, .002, .03))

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

    # Bare spark snaps over a short mains arc, starting with the visible flash.
    sparks = [(8.55, 9.35), (15.65, 16.10), (21.0, 21.5), (60.0, 60.55)]
    arcs = [(10.08, 10.42), (11.68, 12.08), (14.90, 15.26), (16.70, 17.14)]
    save_takes("arc", [
        mix((0, struck(source, 449919, *spark, low=260, high=12000, tail=.1)[:round(.5*RATE)]),
            (.012, .22*decay(take(source, 393822, *arc, low=90, high=5000, tail=.15), .05, .10)))
        for spark, arc in zip(sparks, arcs)])

    # A large metal fan. The game bends the loop while the rotor changes speed.
    fan = read(source, "696458", 1.2, 8.37).mean(axis=1, keepdims=True)
    save("fan", seamless(darken(fan, 4200, 9000, 45), 1.0)[:, 0], -12, loop=True)
    save("fan_start", decay(struck(source, 874975, 76.6, 78.0, low=70, high=7000, tail=.5), .25, .35), -18)
    save("fan_stop", take(source, 874975, 67.75, 69.6, low=70, high=7000, tail=.9), -18)

    # A hollow pipe for the collar jolt, sheet metal for the clamp on concrete.
    save_takes("pipe_knock", [struck(source, 512966, at-.05, at+1.35, low=70, high=6500, tail=.7)
                              for at in (13.95, 14.42, 15.78)])
    save_takes("clamp_fall", [struck(source, 455808, at, at+1.1, low=110, high=9000, tail=.5)
                              for at in (.72, 12.62, 24.85)])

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
