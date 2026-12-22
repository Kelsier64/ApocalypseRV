# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the station ident the user chose: eleven short relay tones that open a station's announcements.

The clip matches the word bank's PCM format, so SupervisorVoice can put it in front of a line.

    uv run art_source/audio/make_station_ident.py
"""
import wave
from pathlib import Path

import numpy as np

SCORE_RATE = 48000
RATE = 16000
LENGTH = 2.0
PEAK = 0.34  # About as loud as the spoken words.
OUT = Path(__file__).resolve().parents[2] / "assets/audio/dispatch_speaker/ident.wav"
# Start and gate in ms, pitch in Hz, gain.
SCORE = [(0, 72, 514, .74), (194, 113, 1045, .87), (309, 83, 514, .74), (412, 73, 513, .9),
         (609, 91, 691, .92), (819, 64, 611, 1), (1031, 86, 1235, .84), (1140, 72, 608, .97),
         (1267, 118, 830, .91), (1481, 105, 1647, .83), (1595, 128, 829, .94)]


def render():
    track = np.zeros(int(SCORE_RATE * LENGTH))
    for start, gate, hertz, gain in SCORE:
        t = np.arange((gate + 145) * SCORE_RATE // 1000) / SCORE_RATE
        phase = np.cumsum(2 * np.pi * hertz / SCORE_RATE * (1 - .024 * np.exp(-t * 130) + .005 * np.sin(38 * t)))
        envelope = (1 - np.exp(-t * 410)) * np.exp(-np.maximum(t - gate * .001, 0) * 48)
        tone = (np.sin(phase) + .71 * np.sin(phase * 2 + .21) + (.27 + .36 * np.exp(-t * 23)) * np.sin(phase * 3 + 1.2)
                + .13 * np.sin(phase * 4 + .45))
        at = (start + 16) * SCORE_RATE // 1000
        track[at:at + len(t)] += gain * envelope * np.tanh(.98 * tone)
    return track


if __name__ == "__main__":
    track = render()
    samples = int(RATE * LENGTH)
    track = np.fft.irfft(np.fft.rfft(track)[:samples // 2 + 1], samples)  # Band-limited to the bank's rate.
    track *= PEAK / np.abs(track).max()
    with wave.open(str(OUT), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((track * 32767).astype("<i2").tobytes())
    print(OUT, LENGTH, "s")
