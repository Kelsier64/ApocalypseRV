# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Render the scrape of a heavy jackpot being dragged up off a bunker floor.

    uv run art_source/bunker_facility_devices/cargo_audio.py

Layers the project's own drag loop under a slowed metal hit, both from assets/audio/actions.
"""

import wave
from pathlib import Path

import numpy as np

AUDIO = Path(__file__).resolve().parents[2] / "assets" / "audio"
RATE = 44100
PEAK = 10 ** (-1.0 / 20)
SECONDS = 1.3


def read(name: str) -> np.ndarray:
    with wave.open(str(AUDIO / "actions" / f"{name}.wav")) as clip:
        assert clip.getsampwidth() == 2, name
        data = np.frombuffer(clip.readframes(clip.getnframes()), "<i2").astype(float) / 32768
        data = data.reshape(-1, clip.getnchannels()).mean(axis=1)
        rate = clip.getframerate()
    return np.interp(np.arange(0, len(data), rate / RATE), np.arange(len(data)), data)


def slowed(data: np.ndarray, speed: float) -> np.ndarray:
    return np.interp(np.arange(0, len(data) - 1, speed), np.arange(len(data)), data)


def main() -> None:
    length = int(SECONDS * RATE)
    time = np.arange(length) / RATE
    drag = slowed(read("drag"), 0.7)
    drag = np.resize(drag, length)
    drag /= np.abs(drag).max()
    # Two heaves: the first breaks it loose, the second brings it up.
    heaves = np.exp(-(((time - 0.22) / 0.16) ** 2)) + 0.8 * np.exp(-(((time - 0.75) / 0.2) ** 2))
    out = drag * heaves
    hit = slowed(read("metal_b"), 0.6)
    hit /= np.abs(hit).max()
    start = int(0.95 * RATE)
    hit = hit[: length - start]
    out[start : start + len(hit)] += hit * 0.6
    out *= np.minimum(1.0, (SECONDS - time) / 0.15) * np.minimum(1.0, time / 0.01)
    out *= PEAK / np.abs(out).max()
    with wave.open(str(AUDIO / "bunker_hazards" / "cargo_scrape.wav"), "wb") as clip:
        clip.setnchannels(1)
        clip.setsampwidth(2)
        clip.setframerate(RATE)
        clip.writeframes((out * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main()
