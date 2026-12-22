# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the station ident the user chose: eleven slow tones, already heard through a radio.

The clip matches the word bank's PCM format, so SupervisorVoice can put it in front of a line.

    uv run art_source/audio/make_station_ident.py
"""
import wave
from pathlib import Path

import numpy as np

SCORE_RATE = 48000
RATE = 16000
SPEED = .78
LENGTH = 2.6
PEAK = 0.34  # About as loud as the spoken words.
OUT = Path(__file__).resolve().parents[2] / "assets/audio/dispatch_speaker/ident.wav"
# Start and gate in ms before SPEED stretches them, pitch in Hz, gain.
SCORE = [(0, 72, 514, .74), (194, 113, 1045, .87), (309, 83, 514, .74), (412, 73, 513, .9),
         (609, 91, 691, .92), (819, 64, 611, 1), (1031, 86, 932.33, .84), (1140, 72, 608, .97),
         (1267, 118, 830, .91), (1481, 105, 1244.51, .83), (1595, 128, 829, .94)]


def render():
    track = np.zeros(round((1.723 / SPEED + .39) * SCORE_RATE))
    for index, (start, gate, hertz, gain) in enumerate(SCORE):
        at = round((.018 + .001 * start / SPEED) * SCORE_RATE)
        t = np.arange(len(track) - at) / SCORE_RATE
        phase = 2 * np.pi * hertz * t
        release = 13 if index == len(SCORE) - 1 else 24  # The last tone rings out.
        envelope = ((1 - np.exp(-t * 170)) * (.73 + .27 * np.exp(-t * 28))
                    * np.exp(-np.maximum(0, t - gate * .001 / SPEED) * release))
        tone = (np.sin(phase) + (.32 + .12 * np.exp(-30 * t)) * np.sin(phase * 2 + .13)
                + .105 * np.sin(phase * 3) + .065 * np.exp(-22 * t) * np.sin(phase * 4.01))
        track[at:] += envelope * tone * (.68 + .32 * gain) * (600 / hertz) ** .29
    track[-2400:] *= np.linspace(1, 0, 2400) ** 2
    return track


def level(track):
    return track * min(.78 / np.abs(track).max(), .176 / np.std(track))


def radio(track):
    """The narrow, overdriven receiver of the version the user picked."""
    low = high = 0.0
    out = np.zeros_like(track)
    for i, value in enumerate(track):
        low += (1 - np.exp(-2 * np.pi * 620 / SCORE_RATE)) * (value - low)
        high += (1 - np.exp(-2 * np.pi * 2300 / SCORE_RATE)) * (np.tanh(2.6 * (value - low)) - high)
        out[i] = high
    return level(out)


if __name__ == "__main__":
    track = radio(level(render()))
    samples = int(RATE * LENGTH)
    track = np.pad(track, (0, max(0, int(SCORE_RATE * LENGTH) - len(track))))[:int(SCORE_RATE * LENGTH)]
    track = np.fft.irfft(np.fft.rfft(track)[:samples // 2 + 1], samples)  # Band-limited to the bank's rate.
    track *= PEAK / np.abs(track).max()
    with wave.open(str(OUT), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((track * 32767).astype("<i2").tobytes())
    print(OUT, LENGTH, "s")
