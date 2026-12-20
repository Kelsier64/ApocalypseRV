"""Build sand footfalls from the six checked-in CC0 dirt takes (Python stdlib)."""
from array import array
from math import exp, pi, sqrt
from pathlib import Path
from random import Random
import wave

FOLDER = Path(__file__).resolve().parents[2] / "assets/audio/player"


def render(take):
    rng = Random("sand-" + take)
    with wave.open(str(FOLDER / f"step_dirt_{take}.wav")) as source:
        assert source.getsampwidth() == 2 and source.getnchannels() == 1
        rate = source.getframerate()
        steps = array("h", source.readframes(source.getnframes()))

    # A muffled heel, then sand grains sliding at the toe. Follow the recorded
    # envelope so each take keeps its own timing and double impacts.
    def alpha(hz):
        return 1 - exp(-2 * pi * hz / rate)

    heel, high, low = alpha(395), alpha(rng.uniform(2200, 3400)), alpha(430)
    attack, release = alpha(42), alpha(2.9)
    body = envelope = upper = lower = grit = thump = 0.0
    pressure = alpha(160)
    mix = []
    for i, value in enumerate(steps):
        body += heel * (value - body)
        envelope += (attack if abs(value) > envelope else release) * (abs(value) - envelope)
        grain = rng.uniform(-1, 1) * (2.5 if rng.random() < 0.045 else 1)
        upper += high * (grain - upper)
        lower += low * (upper - lower)
        grit += high * (upper - lower - grit)
        thump += pressure * (grain - thump)
        heel_weight = exp(-max(0, i / rate - 0.07) * 18)
        mix.append(body + value * 0.06 + (grit * 0.94 + thump * 2.4 * heel_weight) * envelope)

    gain = min(28000 / max(map(abs, mix)), sqrt(sum(x * x for x in steps) / sum(x * x for x in mix)))
    data = array("h", (round(x * gain * min(1, (len(mix) - i) / (0.045 * rate))) for i, x in enumerate(mix)))
    with wave.open(str(FOLDER / f"step_sand_{take}.wav"), "wb") as out:
        out.setparams((1, 2, rate, 0, "NONE", ""))
        out.writeframes(data.tobytes())


if __name__ == "__main__":
    for variant in "abcdef":
        render(variant)
