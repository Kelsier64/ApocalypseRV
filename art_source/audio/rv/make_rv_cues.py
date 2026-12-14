# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Cut the RV one-shot cues and contact loops from decoded CC0 recordings.

Every input is a 44.1 kHz mono PCM16 WAV named after its key in SOURCES, decoded
from the Freesound preview listed in assets/audio/rv/README.md. Variants of one
event are matched in loudness, then the loudest is set to the peak target. The
two contact loops have their slow level swings flattened before the seam.
Cuts begin at the attack and get only a 1 ms fade-in.
"""

import argparse
import wave
from pathlib import Path

import numpy as np

from make_pilot_wavs import RATE, loop_engine, read_clip, write_clip

# Output file: (source, start, end) in seconds. Files sharing a prefix before the
# last underscore form one event and are loudness matched.
CUTS = {
    "handbrake_a": ("handbrake_a", 0.15, 1.30),
    "handbrake_b": ("handbrake_b", 0.18, 1.20),
    "light_switch_a": ("switch_a", 0.0, 0.30),
    "light_switch_b": ("switch_b", 0.05, 0.20),
    "hatch_release_a": ("hood_open", 0.65, 2.90),
    "hatch_latch_a": ("boot_close", 0.12, 1.20),
    "ramp_clank_a": ("ramp", 14.21, 15.40),
    "ramp_clank_b": ("ramp", 27.05, 28.05),
    "ramp_clank_c": ("ramp", 28.93, 30.50),
    "jack_ratchet_a": ("ratchet_slow", 0.0, 2.40),
    "jack_ratchet_b": ("ratchet4", 0.0, 1.85),
    "install_a": ("bolt_clunk", 12.77, 13.50),
    "install_b": ("bolt_clunk", 14.09, 14.90),
    "install_c": ("bolt_clunk", 15.51, 16.30),
    "repair_done_a": ("wrench_a", 0.0, 0.53),
    "repair_done_b": ("ratchet_slow", 1.08, 1.60),
    "blocked_a": ("thud", 0.0, 0.60),
    "blocked_b": ("thump_bang", 0.18, 0.90),
    "blocked_c": ("thump_bang", 2.90, 3.60),
    "puncture_a": ("puncture_a", 0.88, 1.80),
    "puncture_b": ("puncture_a", 1.92, 2.85),
    "puncture_c": ("puncture_a", 4.02, 4.95),
    "puncture_d": ("puncture_a", 4.98, 5.95),
    "tree_hit_a": ("tree_trunk", 0.70, 2.00),
    "tree_hit_b": ("tree_trunk", 3.10, 3.85),
    "tree_hit_c": ("tree_trunk", 5.94, 7.20),
    "tree_hit_d": ("tree_trunk", 9.32, 10.10),
    "tree_hit_e": ("tree_trunk", 13.36, 14.05),
    "crash_light_a": ("collide_fast", 0.0, 0.30),
    "crash_light_b": ("collide", 0.0, 0.90),
    "crash_medium_a": ("clank_crash", 0.0, 0.50),
    "crash_medium_b": ("metal_impact", 0.0, 2.20),
    "crash_heavy_a": ("crash", 0.0, 2.40),
    "crash_heavy_b": ("crash_glass", 0.0, 2.60),
}
LOOPS = {
    "tire_slip": ("squeal_4", 3.0, 13.5),
    "hull_scrape": ("sheet_scrape", 0.30, 2.55),
}
PEAK_DB = -1.0
# Cuts start at the attack, so the fade-in stays short enough to keep it.
FADE_IN = 0.001
FADE_OUT = 0.04
LEVEL_WINDOW = 0.3


def attack_rms(audio):
    """Loudness of the first 200 ms after the attack, where variants compare."""
    start = int(np.argmax(np.abs(audio) > 0.5 * np.max(np.abs(audio))))
    head = audio[start:start + int(0.2 * RATE)]
    return np.sqrt(np.mean(head ** 2))


def flatten_level(audio):
    window = int(LEVEL_WINDOW * RATE)
    envelope = np.sqrt(np.convolve(audio ** 2, np.ones(window) / window, mode="same"))
    return audio * (np.median(envelope) / np.maximum(envelope, 0.25 * np.median(envelope)))


def finish_repair(folder, name, wrench):
    """A short turn, then the bolt and panel seat together."""
    bolt_start = 12.77 if name.endswith("_a") else 15.51
    bolt = read_clip(folder / "bolt_clunk.wav", bolt_start, bolt_start + .65)
    panel = read_clip(folder / "boot_close.wav", .12, .72)
    layers = [(0, wrench, .73), (.37, bolt, 1), (.40, panel, .56)]
    result = np.zeros(round(1.05 * RATE))
    for offset, clip, weight in layers:
        clip = clip - np.mean(clip)
        tail = round(FADE_OUT * RATE)
        clip[-tail:] *= np.linspace(1, 0, tail)
        start = round(offset * RATE)
        result[start:start + len(clip)] += clip / np.max(np.abs(clip)) * weight
    return np.tanh(1.7 * result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    events = {}
    for name, (source, start, end) in CUTS.items():
        audio = read_clip(args.source / f"{source}.wav", start, end)
        if name.startswith("repair_done_"):
            audio = finish_repair(args.source, name, audio)
        audio -= np.mean(audio)
        audio[:round(FADE_IN * RATE)] *= np.linspace(0.0, 1.0, round(FADE_IN * RATE))
        audio[-round(FADE_OUT * RATE):] *= np.linspace(1.0, 0.0, round(FADE_OUT * RATE))
        events.setdefault(name.rsplit("_", 1)[0], []).append((name, audio))
    for variants in events.values():
        reference = np.mean([attack_rms(audio) for _, audio in variants])
        scaled = [(name, audio * reference / attack_rms(audio)) for name, audio in variants]
        # One gain for the whole event keeps its variants level with each other.
        gain = 32767 * 10 ** (PEAK_DB / 20) / max(np.max(np.abs(audio)) for _, audio in scaled)
        for name, audio in scaled:
            with wave.open(str(args.output / f"{name}.wav"), "wb") as clip:
                clip.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
                clip.writeframes(np.rint(audio * gain).astype("<i2").tobytes())
    for name, (source, start, end) in LOOPS.items():
        audio = read_clip(args.source / f"{source}.wav", start, end)
        audio = flatten_level(audio - np.mean(audio))
        write_clip(args.output / f"{name}.wav", loop_engine(audio, 0.25), PEAK_DB, loop=True)


if __name__ == "__main__":
    main()
