# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy==2.3.5", "soundfile==0.14.0"]
# ///
"""Offline foley, transients, short score and receiver inserts. See assets/audio/actions."""
import argparse
from pathlib import Path
import wave

import numpy as np

from make_cues import RATE, write
from make_wind import darken, fade, read, seamless, write_shots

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


def take(folder, source, start, end, *, low=85, high=6500, tail=.045):
    """Mono cut from a CC0 high-quality preview named <sound ID>.mp3."""
    raw = read(folder, str(source), start, end).mean(axis=1, keepdims=True)
    cleaned = darken(raw, high, 10500, low)
    return norm(fade(cleaned, .005, tail)[:, 0])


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
    "hard": -20.5, "soft": -17.5, "metal": -20, "rung": -21, "crawl": -19,
    "pickup": -21, "release": -21, "swap": -19, "lights": -20, "reply": -20,
}


def save(name, x, loop=False):
    if not loop:
        x[:30] *= np.linspace(0, 1, 30)
        x[-300:] *= np.linspace(1, 0, 300)
    assert np.all(np.isfinite(x)) and np.max(abs(x)) > 0
    x = norm(x) * 10**(-1/20)
    if name.startswith(("release_", "crawl_", "pickup_", "swap_")):
        # Tame fabric snaps before matching quiet rustles to the other takes.
        x = norm(np.tanh(x * 3)) * 10**(-1/20)
    # Match variants by RMS without raising the peak above the headroom limit.
    target = RMS_TARGET_DB.get(name.rsplit("_", 1)[0])
    if target is not None:
        x *= min(1, 10**(target/20) / np.sqrt(np.mean(x*x)))
    if loop:
        assert abs(x[-1]-x[0]) < .12, name
    write(OUT / (name + ".wav"), x[:, None]*32767, loop)


def event(name, level, count=1, cooldown=.08, pitch=.05, *, reach=None, priority=0):
    names = [name] if count == 1 else [name+"_"+c for c in "abc"[:count]]
    refs = ", ".join(f'ExtResource("{n}")' for n in names)
    lines = ['[gd_resource type="Resource" script_class="SoundEvent" format=3]', '',
             '[ext_resource type="Script" path="res://core/audio/sound_event.gd" id="script"]']
    lines += [f'[ext_resource type="AudioStream" path="res://assets/audio/actions/{n}.wav" id="{n}"]' for n in names]
    if reach:
        lines.append(f'[ext_resource type="Resource" path="res://assets/audio/attenuation/{reach}.tres" id="range"]')
    lines += ['', '[resource]', 'script = ExtResource("script")', f'samples = Array[AudioStream]([{refs}])',
              f'volume_db = {level:.1f}', f'pitch_variation = {pitch}', f'cooldown_seconds = {cooldown}']
    if reach:
        lines.append('attenuation = ExtResource("range")')
    if priority:
        lines.append(f'priority = {priority}')
    path = OUT.parent / "events/actions" / (name+".tres")
    path.parent.mkdir(exist_ok=True)
    path.write_text("\n".join(lines)+"\n", encoding="utf8", newline="\n")


def handling(folder):
    for i, suffix in enumerate("abc"):
        buckle = cut("rv/light_switch_" + "aba"[i], .12, .8+.18*i)
        wood = cut("player/step_wood_"+suffix, .29, 1.2)
        metal = cut("rv/debris_metal_"+suffix, .5, 1.1)
        grab = [.58, 2.68, 5.88][i]
        pull = [3.77, 8.31, 12.56][i]
        slide = [2.06, 5.8, 10.04][i]
        save("pickup_"+suffix, mix((0, take(folder, 657832, grab, grab+.42)), (.075, .42*buckle), (.11, .28*wood)))
        save("release_"+suffix, mix((0, .38*buckle), (.018, take(folder, 237047, slide, slide+.37, low=155))))
        save("swap_"+suffix, mix((0, take(folder, 657832, pull, pull+.38)), (.14, .21*buckle)))
        save("metal_"+suffix, mix((0, metal), (0, .4*wood)))
        save("soft_"+suffix, mix((0, wood), (.005, cloth(.21))))
        save("hard_"+suffix, mix((0, wood), (.012, .42*tap(310+i*33)), (.09, .18*tap(420))))
    for name, db in dict(pickup=-11, release=-14, swap=-17, metal=-10, soft=-12, hard=-11).items():
        event(name, db, 3, priority=int(name in ("pickup", "release", "swap")))
    for name, freq, delay, db in [
        ("box_open", 260, .16, -12), ("box_close", 145, .085, -10),
        ("store", 210, .085, -15), ("take", 380, .06, -15),
        ("queued", 650, .07, -13), ("done", 320, .21, -10),
        ("switch", 1080, .037, -11), ("snap", 1720, .027, -10),
        ("fan_start", 190, .12, -13), ("fan_stop", 120, .055, -14),
    ]:
        if name in ("switch", "snap"):
            latch = cut("rv/light_switch_a" if name == "switch" else "rv/install_c", .16, 1.15)
        elif name.startswith("box"):
            at = .25 if name == "box_open" else .79
            latch = take(folder, 274766, at, at+.44)
        elif name in ("store", "take"):
            at = 13.22 if name == "store" else 17.10
            latch = take(folder, 657832, at, at+.5)
        else:
            latch = cut("rv/hatch_latch_a", .28, max(.8, min(2, freq/240)))
        clip = mix((0, .64*tap(freq, .011)), (.01, .19*cloth(delay+.07)), (delay, latch))
        # Retired, but its random draws keep every later clip reproducible.
        if name == "fan_stop": continue
        save(name, clip)
        # The dispatch room has its own event for the fan start.
        if name != "fan_start": event(name, db, priority=1)
    for name, freq, delay in [("tick", 810, 0), ("page", 520, .034), ("open", 405, .06),
                              ("close", 710, .06), ("accept", 620, .088), ("reject", 265, .095)]:
        second = freq * (.67 if name in ("close", "reject") else 1.48)
        save(name, mix((0, tap(freq, .009)), (delay, .62*tap(second, .014))))
    save("start_fail", mix((0, cut("rv/engine_start", .63, .78)), (.49, .65*cut("rv/blocked_a", .32))))
    event("start_fail", -8, cooldown=.8, priority=1)


def supplies(folder):
    save("eat", take(folder, 507453, 0, .82, high=4400))
    gulp = take(folder, 320139, .54, 1.32, low=125)
    save("drink", mix((0, .55*take(folder, 320139, .08, .54)), (.32, gulp)))
    save("pills", mix((0, tap(1480, .008)), (.04, .8*tap(1200, .007)), (.21, 1.2*gulp)))
    save("wrap", mix((0, take(folder, 237047, 3.34, 4.26, low=180)), (.61, .36*burst(.12, 870, 7500))))
    save("kit", mix((0, cut("rv/hatch_release_a", .23, 1.55)), (.14, take(folder, 657832, 10.06, 10.77))))
    save("fuel", mix((0, cut("rv/hatch_release_a", .22)), (.15, .67*take(folder, 522118, 45.6, 47.10, tail=.23)),
                     (.24, .72*take(folder, 522120, 6.9, 8.38, tail=.18)), (1.59, .6*cut("rv/hatch_latch_a", .28))))
    save("ignite", mix((0, cut("rv/light_switch_b", .12)), (.06, burst(.48, 600, 6200))))
    for name in ("eat", "drink", "pills", "wrap", "kit", "fuel", "ignite"):
        event(name, -12, priority=1)
    t = time(2)
    for name, base, width, rate in [("fan", 84, 650, 3), ("flare", 420, 5400, 11),
                                    ("roll", 90, 440, 7), ("drag", 340, 2600, 16)]:
        x = noise(t, base, width) * (1 + .16*np.sin(TAU*rate*t) + .25*noise(t, 1, 37))
        if name == "fan":
            x += .28*np.sin(TAU*84*t) + .11*np.sin(TAU*168*t + .28*np.sin(TAU*3*t))
        if name == "flare":
            x += .3*noise(t, 1300, 8100)*norm(noise(t, 80, 330)**6)
        save(name, x, True)


def body_and_score(folder):
    beats = mix((0, tap(66, .042)), (.163, .64*tap(81, .033)))
    # Keep a little chest resonance for speakers without a strong bass response.
    save("heart", band(beats, 38, 180) + .18*band(beats, 165, 365))
    shots = {}
    for c, (start, end) in zip("abcd", [(14.58, 16.04), (16.05, 17.55), (22.86, 24.32), (24.38, 25.88)]):
        shots["breath_"+c] = ("609482", start, end, (5100, 8500, 155), .038, .11)
    for c, start in zip("abc", [1.51, 4.36, 7.12]):
        shots["pant_"+c] = ("609482", start, start+.93, (4600, 8500, 155), .025, .09)
    for name, start in zip(("hurt", "hurt_b", "hurt_c"), [1.08, 4.95, 8.45]):
        shots[name] = ("610991", start, start+.52, (5500, 9000, 90), .007, .095)
    write_shots(folder, OUT, shots)
    accents()


def accents():
    """One low motif, with a different contour for each gameplay transition."""
    for name, root, length, attack, bend in [
        ("depart", 73.42, 4.3, .74, 2), ("enter", 55, 3.6, .43, -3), ("chase", 65.41, 2.4, .05, -9)
    ]:
        t = time(length)
        phase = TAU * (root*t + bend*t**2/(2*length))
        swell = np.minimum(1, t/attack) * (1 - t/length)**2
        low = np.sin(phase) + .39*np.sin(phase*1.497) + .23*np.sin(phase*2.01)
        x = (low + .19*noise(t, 67, 238)) * swell
        if name == "depart":
            # The fifth opens as the gate closes.
            rise = np.maximum(0, t-.58)
            fifth = .26*np.sin(3*phase) + .13*np.sin(3.01*phase) + .095*np.sin(4*phase)
            x += fifth * rise*np.exp(-1.13*rise) * np.minimum(1, length-t)
        elif name == "enter":
            # An off-centre, descending metallic resonance.
            ring = .15*np.sin(4.08*phase) + .08*np.sin(6.17*phase) + .04*np.sin(8.09*phase)
            x += ring * np.minimum(t/.18, 1)*np.exp(-1.72*t)
            x += .085*np.sin(phase*2.94)*np.sin(np.pi*t/length)**2
        else:
            # A short pressure drop, then a close pair of beating partials.
            hit = .43*np.sin(TAU*(53*t+2.7*(1-np.exp(-39*t))))
            edge = .14*np.sin(phase*3.02)+.13*np.sin(phase*3.17)+.06*np.sin(phase*6.05)
            x += (hit*np.exp(-8*t) + edge*np.exp(-2.7*t))*np.minimum(1, t/.009)
        save(name, x)


def operators():
    for name in ("lights", "reply"):
        raw = np.frombuffer((ROOT/".godot/operator"/(name+".wav")).read_bytes(), "<f4", offset=44)
        t = time(len(raw)/24000)
        voice = band(np.interp(t*24000, np.arange(len(raw)), raw), 350, 2950)
        save(name, np.tanh(2.3*voice) + .035*noise(t, 500, 3300))


def movement(folder):
    for c, (step, scrape) in zip("abc", [(3.94, 14.01), (4.56, 16.74), (7.13, 18.94)]):
        save("rung_"+c, mix((0, take(folder, 749712, step, step+.43, tail=.14)),
                            (.045, .48*cut("monsters/climb_grip_"+c, .34, 1.52))))
        save("crawl_"+c, mix((0, take(folder, 237047, scrape, scrape+.59, low=165, tail=.12)),
                             (.055, .53*cut("player/step_wood_"+c, .32, .72))))
    event("rung", -18, 3, cooldown=0)
    event("crawl", -19, 3, cooldown=0)
    save("sit", mix((0, take(folder, 237047, 7.1, 7.84, low=115)), (.14, cut("player/step_wood_d", .43, .70))))
    save("rise", mix((0, .47*cut("player/step_wood_b", .32, .80)), (.02, take(folder, 237047, 5.56, 6.44))))
    event("sit", -16)
    event("rise", -17)


def machinery(folder):
    rip = take(folder, 565267, 0, .64, low=125, high=6800)
    save("tape", mix((0, rip), (.45, .54*take(folder, 237047, 3.34, 3.86, low=125)),
                     (.62, .48*cut("player/step_wood_d", .27, .8))))
    save("patch", mix((0, .56*cut("rv/install_c", .35, .82)),
                      (.12, .74*take(folder, 774227, .02, 1.28, high=5250, tail=.23)),
                      (1.22, .63*cut("rv/light_switch_a", .19, .72))))
    for name in ("tape", "patch"):
        event(name, -12, priority=1)
    save("gate_release", take(folder, 202666, 1.21, 1.92, low=47, tail=.18))
    save("gate_stop", take(folder, 761943, 3.58, 4.94, low=49, tail=.45))
    for name in ("gate_release", "gate_stop"):
        event(name, -8, cooldown=0, pitch=.025, reach="vehicle", priority=1)
    # The two sliding leaves share a drive above the doorway.
    rollers = take(folder, 202666, 4.75, 7.45, low=60, high=3300)
    slide = take(folder, 761943, 2.07, 3.49, low=46, high=2900)
    bed = .57*rollers + .8*np.interp(np.linspace(0, len(slide)-1, len(rollers)), np.arange(len(slide)), slide)
    save("gate_drive", seamless(bed[:, None], .32)[:, 0], True)
    # One tool cycle with a pause between the two passes.
    save("panel_work", mix((0, cut("rv/jack_ratchet_a", .62, .94)),
                           (.32, .37*cut("rv/install_b", .45, .81)),
                           (.63, .42*cut("monsters/climb_grip_c", .54, 1.28)),
                           (.91, .72*cut("rv/jack_ratchet_b", .89, 1.07)),
                           (1.79, .57*cut("rv/install_a", .38, .89)),
                           (2.17, np.zeros(round(.16*RATE)))), True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previews", type=Path, help="CC0 clips named <Freesound ID>.mp3")
    args = parser.parse_args()
    handling(args.previews)
    supplies(args.previews)
    body_and_score(args.previews)
    movement(args.previews)
    machinery(args.previews)
    operators()
