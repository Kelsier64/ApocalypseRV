"""Render original mono spot effects for bunker hazards (metres use scene attenuation)."""
import array
import math
import random
import wave
from pathlib import Path

OUT = Path(__file__).resolve().parents[2] / "assets/audio/bunker_hazards"
RATE = 22050


def render(name, length, seed):
    rng = random.Random(seed)
    slow = last = 0.
    samples = array.array("h")
    for i in range(round(length * RATE)):
        t = i / RATE
        noise = rng.uniform(-1, 1)
        slow += .12 * (noise - slow)
        high = noise - last
        last = noise
        if name == "pressure":
            value = (.23 * high + .22 * math.sin(t * (3600 + 1800*t))) * (.18 + t/length)
        elif name == "vent":
            value = (.45 * noise + .65 * slow) * (.86 + .14 * math.sin(23*t))
        elif name == "arc":
            value = (.40 * high + .22 * math.sin(754*t)) * (.25 + .75 * max(0, math.sin(250*t)))
        elif name == "fall":
            value = (.90 * slow + .18 * noise) * math.exp(-3*t) * (.35 + .65*abs(math.sin(24*t)))
        else:
            slap = math.exp(-19*t)
            bubbles = math.sin(2*math.pi*(470*t+1000*t*t)) * math.exp(-13*t)
            value = (1.2*slow + .33*noise)*slap + .30*bubbles + .48*slow*math.exp(-7*t)
        envelope = min(1., t/.012, (length-t)/.045)
        samples.append(round(29000 * max(-1, min(1, value * envelope))))
    OUT.mkdir(exist_ok=True)
    with wave.open(str(OUT / (name + ".wav")), "wb") as dest:
        dest.setparams((1, 2, RATE, 0, "NONE", ""))
        dest.writeframes(samples.tobytes())


for index, (effect, duration) in enumerate((("pressure",1.1), ("vent",1.65), ("arc",.19),
                                           ("fall",.82), ("wade",.43))):
    render(effect, duration, 316 + index)
