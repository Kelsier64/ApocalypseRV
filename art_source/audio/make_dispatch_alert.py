# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the attention tone the cab speaker plays before bad news: three harsh two-tone buzzes, chosen by the user.

It shares the station ident's receiver sound. The clip matches the word bank's PCM format, so
SupervisorVoice can put it in front of a line.

    uv run art_source/audio/make_dispatch_alert.py
"""
import wave
from pathlib import Path

import numpy as np

from make_station_ident import RATE, SCORE_RATE, level, radio

OUT = Path(__file__).resolve().parents[2] / "assets/audio/dispatch_speaker/alert.wav"
PITCHES = (853, 960)
BUZZ = 0.26
GAP = 0.07
RELEASE = 0.3  # The last buzz fades out instead of stopping dead.
REST = 0.45  # Silence before the first word.
PEAK = 0.5  # Louder than the spoken words.


def buzz(length):
    t = np.arange(int(length * SCORE_RATE)) / SCORE_RATE
    chord = sum(np.sin(2 * np.pi * hertz * t) + .5 * np.sin(4 * np.pi * hertz * t)
                + .33 * np.sin(6 * np.pi * hertz * t) for hertz in PITCHES)
    return np.tanh(2.5 * chord / len(PITCHES)) * np.minimum(1, np.minimum(t, t[::-1]) / .003)


def silence(length):
    return np.zeros(int(length * SCORE_RATE))


if __name__ == "__main__":
    track = np.concatenate([buzz(BUZZ), silence(GAP), buzz(BUZZ), silence(GAP), buzz(BUZZ + RELEASE), silence(REST)])
    samples = int(RATE * len(track) / SCORE_RATE)
    track = np.fft.irfft(np.fft.rfft(radio(level(track)))[:samples // 2 + 1], samples)  # Band-limited to the bank's rate.
    track *= PEAK / np.abs(track).max()
    fade, fades = int((3 * BUZZ + 2 * GAP) * RATE), int(RELEASE * RATE)
    track[fade:fade + fades] *= np.cos(np.linspace(0, np.pi / 2, fades)) ** 2
    track[fade + fades:] = 0
    with wave.open(str(OUT), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((track * 32767).astype("<i2").tobytes())
    print(OUT, round(len(track) / RATE, 2), "s")
