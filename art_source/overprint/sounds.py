# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy"]
# ///
"""Lower existing monster cues into the Overprint's voice and hands.

    uv run art_source/overprint/sounds.py

Reads assets/audio/{raker,monsters,apparitions}, writes assets/audio/overprint.
Each output layers slowed-down copies of cues that are already in the game.
"""

import wave
from pathlib import Path

import numpy as np

AUDIO = Path(__file__).resolve().parents[2] / "assets" / "audio"
RATE = 44100
PEAK = 10 ** (-1.0 / 20)

# Output: (source, playback rate, start in the output, gain dB) layers, fade-out seconds.
CUTS = {
    "hand_a": ([("apparitions/black_step_a", 0.72, 0.0, 0.0), ("monsters/body_hit_a", 0.6, 0.0, -9.0)], 0.10),
    "hand_b": ([("apparitions/black_step_b", 0.66, 0.0, 0.0), ("monsters/body_hit_b", 0.62, 0.01, -9.0)], 0.10),
    "hand_c": ([("apparitions/black_step_c", 0.76, 0.0, 0.0), ("monsters/body_hit_c", 0.56, 0.0, -9.0)], 0.10),
    "hand_d": ([("apparitions/black_step_d", 0.70, 0.0, 0.0), ("monsters/body_hit_d", 0.6, 0.02, -9.0)], 0.10),
    "jam_a": ([("monsters/body_hit_e", 0.55, 0.0, 0.0), ("raker/click_a", 0.62, 0.12, -3.0)], 0.40),
    "jam_b": ([("monsters/body_hit_a", 0.50, 0.0, 0.0), ("raker/click_b", 0.58, 0.10, -3.0)], 0.40),
    "wake_a": ([("raker/growl_a", 0.52, 0.0, 0.0), ("raker/click_c", 0.60, 0.5, -5.0)], 0.50),
    "strike_a": ([("raker/growl_b", 0.60, 0.0, 0.0), ("monsters/body_hit_e", 0.55, 0.28, -2.0)], 0.30),
}


def read(name: str) -> np.ndarray:
    with wave.open(str(AUDIO / f"{name}.wav")) as source:
        assert source.getframerate() == RATE and source.getsampwidth() == 2, name
        data = np.frombuffer(source.readframes(source.getnframes()), np.int16).astype(np.float64) / 32768
        return data.reshape(-1, source.getnchannels()).mean(axis=1)


def slowed(data: np.ndarray, rate: float) -> np.ndarray:
    return np.interp(np.arange(0, len(data) - 1, rate), np.arange(len(data)), data)


def main() -> None:
    out = AUDIO / "overprint"
    out.mkdir(exist_ok=True)
    for name, (layers, fade) in CUTS.items():
        parts = [(int(start * RATE), slowed(read(source), rate) * 10 ** (gain / 20)) for source, rate, start, gain in layers]
        mix = np.zeros(max(at + len(part) for at, part in parts))
        for at, part in parts:
            mix[at:at + len(part)] += part
        tail = min(int(fade * RATE), len(mix))
        mix[-tail:] *= np.linspace(1.0, 0.0, tail) ** 1.5
        mix *= PEAK / np.abs(mix).max()
        with wave.open(str(out / f"{name}.wav"), "wb") as target:
            target.setnchannels(1)
            target.setsampwidth(2)
            target.setframerate(RATE)
            target.writeframes((mix * 32767).astype("<i2").tobytes())
        print(f"{name}: {len(mix) / RATE:.2f} s")


if __name__ == "__main__":
    main()
