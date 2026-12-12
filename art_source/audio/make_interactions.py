# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5"]
# ///
"""Offline foley, transients, short score and receiver inserts. See assets/audio/actions."""
from pathlib import Path
import wave

import numpy as np

from make_cues import RATE, write

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/audio/actions"
rng = np.random.default_rng(12132026)
TAU = 2 * np.pi


def time(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def norm(x):
    return x / np.max(np.abs(x))


def band(x, lo, hi):
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    gain = 1 / np.sqrt((1 + (lo / np.maximum(f, 1))**6) * (1 + (f / hi)**6))
    return norm(np.fft.irfft(np.fft.rfft(x) * gain, n=len(x)))


def noise(t, lo, hi):
    return band(rng.normal(size=len(t)), lo, hi)


def cut(name, seconds, speed=1):
    with wave.open(str(OUT.parent / (name + ".wav"))) as clip:
        assert clip.getnchannels() == 1 and clip.getframerate() == RATE
        x = np.frombuffer(clip.readframes(clip.getnframes()), dtype="<i2").astype(float)
    t = time(seconds)
    return norm(np.interp(t * RATE * speed, np.arange(len(x)), x, right=0)) * np.minimum(1, (seconds-t)*25)


def mix(*layers):
    out = np.zeros(max(round(at*RATE)+len(x) for at, x in layers))
    for at, x in layers:
        start = round(at*RATE)
        out[start:start+len(x)] += x
    return out


def burst(length, lo, hi, attack=.2):
    t = time(length)
    return noise(t, lo, hi) * np.interp(t/length, [0, attack, 1], [0, 1, 0])**1.5


def tap(freq, decay=.018):
    t = time(decay * 7)
    shell = sum(np.sin(TAU*f*t) / i for i, f in enumerate([freq, 1.83*freq, 3.18*freq], 1))
    return (shell + 2*noise(t, 450, 6400)*np.exp(-t/.004)) * np.exp(-t/decay)


def cloth(length, pitch=1):
    t = time(length)
    grains = np.interp(t, time(length)[::360], rng.uniform(.2, 1, len(t[::360])))
    return norm((noise(t, 130, 650*pitch) + .45*noise(t, 1600, 4500*pitch))
                * grains * np.sin(np.pi*t/length)**1.4)


RMS_TARGET_DB = {
    "breath": -18, "hard": -20.5, "soft": -17.5, "metal": -20,
    "pickup": -21, "release": -18.5, "swap": -17, "lights": -20, "reply": -20,
}


def save(name, x, loop=False):
    if not loop:
        x[:30] *= np.linspace(0, 1, 30)
        x[-300:] *= np.linspace(1, 0, 300)
    assert np.all(np.isfinite(x)) and np.max(abs(x)) > 0
    x = norm(x) * 10**(-1/20)
    # Match variants by RMS without raising the peak above the headroom limit.
    target = RMS_TARGET_DB.get(name.rsplit("_", 1)[0])
    if target is not None:
        x *= min(1, 10**(target/20) / np.sqrt(np.mean(x*x)))
    if loop:
        assert abs(x[-1]-x[0]) < .12, name
    write(OUT / (name + ".wav"), x[:, None]*32767, loop)


def event(name, level, count=1, cooldown=.08, pitch=.05):
    names = [name] if count == 1 else [name+"_"+c for c in "abc"[:count]]
    refs = ", ".join(f'ExtResource("{n}")' for n in names)
    lines = ['[gd_resource type="Resource" script_class="SoundEvent" format=3]', '',
             '[ext_resource type="Script" path="res://core/audio/sound_event.gd" id="script"]']
    lines += [f'[ext_resource type="AudioStream" path="res://assets/audio/actions/{n}.wav" id="{n}"]' for n in names]
    lines += ['', '[resource]', 'script = ExtResource("script")', f'samples = Array[AudioStream]([{refs}])',
              f'volume_db = {level:.1f}', f'pitch_variation = {pitch}', f'cooldown_seconds = {cooldown}']
    path = OUT.parent / "events/actions" / (name+".tres")
    path.parent.mkdir(exist_ok=True)
    path.write_text("\n".join(lines)+"\n", encoding="utf8", newline="\n")


def handling():
    for i, suffix in enumerate("abc"):
        buckle = cut("rv/light_switch_" + "aba"[i], .12, .8+.18*i)
        wood = cut("player/step_wood_"+suffix, .29, 1.2)
        metal = cut("rv/debris_metal_"+suffix, .5, 1.1)
        save("pickup_"+suffix, mix((0, cloth(.18)), (.075, .54*buckle), (.11, .48*wood)))
        save("release_"+suffix, mix((0, .45*buckle), (.018, cloth(.22, 1.3))))
        save("swap_"+suffix, mix((0, cloth(.13)), (.09, .6*cloth(.14, 1.4)), (.14, .24*buckle)))
        save("metal_"+suffix, mix((0, metal), (0, .4*wood)))
        save("soft_"+suffix, mix((0, wood), (.005, cloth(.21))))
        save("hard_"+suffix, mix((0, wood), (.012, .42*tap(310+i*33)), (.09, .18*tap(420))))
    for name, db in dict(pickup=-11, release=-14, swap=-17, metal=-10, soft=-12, hard=-11).items():
        event(name, db, 3)
    for name, freq, delay, db in [
        ("box_open", 260, .16, -12), ("box_close", 145, .085, -10),
        ("store", 210, .085, -15), ("take", 380, .06, -15),
        ("queued", 650, .07, -13), ("done", 320, .21, -10),
        ("switch", 1080, .037, -11), ("snap", 1720, .027, -10),
        ("fan_start", 190, .12, -13), ("fan_stop", 120, .055, -14),
    ]:
        latch = cut("rv/hatch_latch_a", .28, max(.8, min(2, freq/240)))
        save(name, mix((0, tap(freq, .011)), (.01, .5*cloth(delay+.07)), (delay, latch)))
        event(name, db)
    for name, freq, delay in [("tick", 810, 0), ("page", 520, .034), ("open", 405, .06),
                              ("close", 710, .06), ("accept", 620, .088), ("reject", 265, .095)]:
        second = freq * (.67 if name in ("close", "reject") else 1.48)
        save(name, mix((0, tap(freq, .009)), (delay, .62*tap(second, .014))))
    save("start_fail", mix((0, cut("rv/engine_start", .63, .78)), (.49, .65*cut("rv/blocked_a", .32))))
    event("start_fail", -8, cooldown=.8)


def supplies():
    save("eat", mix(*[(i*.20, cut("player/step_gravel_"+c, .16, 1.7)) for i,c in enumerate("abc")],
                    (.08, .65*cloth(.49))))
    gulp = mix(*[(i*.092, cut("ambience/drip_"+c, .18, .52)) for i,c in enumerate("bac")])
    save("drink", mix((0, gulp), (.07, .4*burst(.35, 100, 460))))
    save("pills", mix((0, tap(1480, .008)), (.04, .8*tap(1200, .007)), (.22, gulp)))
    save("wrap", mix((0, cloth(.41, 1.6)), (.33, cloth(.35)), (.59, burst(.13, 870, 7500))))
    save("kit", mix((0, cut("rv/hatch_release_a", .23, 1.55)), (.14, cloth(.27)), (.4, cloth(.32))))
    save("fuel", mix((0, cut("rv/hatch_release_a", .19)), (.12, burst(1.25, 160, 1400)),
                     *[(.14+i*.13, .6*cut("ambience/drip_"+c, .28, .49)) for i,c in enumerate("abcdefabc")]))
    save("ignite", mix((0, cut("rv/light_switch_b", .12)), (.06, burst(.48, 600, 6200))))
    for name in ("eat", "drink", "pills", "wrap", "kit", "fuel", "ignite"):
        event(name, -12)
    t = time(2)
    for name, base, width, rate in [("fan", 84, 650, 3), ("flare", 420, 5400, 11),
                                    ("roll", 90, 440, 7), ("drag", 340, 2600, 16)]:
        x = noise(t, base, width) * (1 + .16*np.sin(TAU*rate*t) + .25*noise(t, 1, 37))
        if name == "fan":
            x += .28*np.sin(TAU*84*t) + .11*np.sin(TAU*168*t + .28*np.sin(TAU*3*t))
        if name == "flare":
            x += .3*noise(t, 1300, 8100)*norm(noise(t, 80, 330)**6)
        save(name, x, True)


def body_and_score():
    beats = mix((0, tap(66, .042)), (.163, .64*tap(81, .033)))
    save("heart", band(beats, 38, 160))
    for c in "ab":
        save("breath_"+c, mix((0, burst(.32, 650, 2100, .6)), (.34, 1.45*burst(.53, 230, 1200))))
    t = time(.48)
    phase = TAU*np.cumsum(102 + 46*np.exp(-t/.12) + 2*np.sin(39*t))/RATE
    throat = sum(np.sin(i*phase)/i**.7 for i in range(1, 18))
    save("hurt", (band(throat, 350, 850) + .55*noise(t, 300, 1500))*np.sin(np.pi*(t/.48)**.48)**2)
    for name, root, length, attack, bend in [
        ("depart", 73.42, 4.3, .74, 2), ("enter", 55, 3.6, .43, -3), ("chase", 65.41, 2.4, .05, -9)
    ]:
        t = time(length)
        phase = TAU * (root*t + bend*t**2/(2*length))
        x = np.sin(phase) + .39*np.sin(phase*1.497) + .23*np.sin(phase*2.01)
        x += .19*noise(t, 67, 238)
        save(name, x * np.minimum(1, t/attack) * (1 - t/length)**2)


def operators():
    for name in ("lights", "reply"):
        raw = np.frombuffer((ROOT/".godot/operator"/(name+".wav")).read_bytes(), "<f4", offset=44)
        t = time(len(raw)/24000)
        voice = band(np.interp(t*24000, np.arange(len(raw)), raw), 350, 2950)
        save(name, np.tanh(2.3*voice) + .035*noise(t, 500, 3300))


if __name__ == "__main__":
    handling()
    supplies()
    body_and_score()
    operators()
