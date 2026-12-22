# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=2"]
# ///
"""Synthesizes the attention tone the cab speaker plays before an urgent message.

The clip matches the word bank's PCM format, so SupervisorVoice can put it in front of a line.

    uv run art_source/audio/make_dispatch_alert.py
"""
import wave
from pathlib import Path

import numpy as np

RATE = 16000
OUT = Path(__file__).resolve().parents[2] / "assets/audio/dispatch_speaker/alert.wav"
BEATS = [(698, 0.17), (523, 0.17), (698, 0.17), (523, 0.34)]
REST = 0.3  # Silence before the first word.


def beat(hertz, length):
    t = np.arange(int(length * RATE)) / RATE
    tone = np.tanh(2.2 * (np.sin(2 * np.pi * hertz * t) + 0.35 * np.sin(4 * np.pi * hertz * t + 0.6)))
    fade = np.minimum(1.0, np.minimum(t, t[::-1]) / 0.008)
    return tone * fade


track = np.concatenate([beat(*step) for step in BEATS] + [np.zeros(int(REST * RATE))])
spectrum = np.fft.rfft(track)
hertz = np.fft.rfftfreq(len(track), 1 / RATE)
spectrum[(hertz < 300) | (hertz > 3400)] = 0
track = np.fft.irfft(spectrum, len(track))
track *= 0.42 / np.abs(track).max()
with wave.open(str(OUT), "wb") as out:
    out.setnchannels(1)
    out.setsampwidth(2)
    out.setframerate(RATE)
    out.writeframes((track * 32767).astype("<i2").tobytes())
print(OUT, round(len(track) / RATE, 2), "s")
