"""Cut stems brushing a passing body from the checked-in CC0 tree gusts (Python stdlib)."""
from array import array
from math import exp, pi
from pathlib import Path
import wave

AUDIO = Path(__file__).resolve().parents[2] / "assets/audio"
SECONDS = 0.55
PEAK = 15000


def render(take):
    with wave.open(str(AUDIO / f"weather/tree_rush_{take}.wav")) as source:
        assert source.getsampwidth() == 2 and source.getnchannels() == 1
        rate = source.getframerate()
        gust = array("h", source.readframes(source.getnframes()))

    # The fullest stretch of leaves, without the low rumble of the wind.
    length = int(SECONDS * rate)
    hop = rate // 20
    start = max(range(0, len(gust) - length, hop), key=lambda at: sum(abs(x) for x in gust[at:at + length:8]))
    alpha = 1 - exp(-2 * pi * 900 / rate)
    low = lower = 0.0
    mix = []
    for i, value in enumerate(gust[start:start + length]):
        low += alpha * (value - low)
        high = value - low
        lower += alpha * (high - lower)
        # One brush: the stems catch, drag along the cloth and spring back.
        t = i / rate
        shape = min(1, t / 0.07) * exp(-max(0, t - 0.09) * 5.5) + 0.35 * exp(-((t - 0.36) / 0.05) ** 2)
        mix.append((high - lower) * shape * min(1, (length - i) / (0.05 * rate)))
    gain = PEAK / max(map(abs, mix))
    with wave.open(str(AUDIO / f"player/rustle_grass_{take}.wav"), "wb") as out:
        out.setparams((1, 2, rate, 0, "NONE", ""))
        out.writeframes(array("h", (round(x * gain) for x in mix)).tobytes())


if __name__ == "__main__":
    for variant in "abcde":
        render(variant)
