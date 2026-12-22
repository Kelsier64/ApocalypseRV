"""Pneumatic tube kit: pieces of one 0.5 m tube, laid end to end by the game.

Each piece starts at its origin and runs along +Y, which is Godot's -Z. The elbow turns from there
toward +Z, Godot's up. Barrels and glass are 1 m long and may be stretched a little to fit a run.
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import TUBE, Part, circle, flange, save  # noqa: E402

AHEAD = Vector((0, 1, 0))
SIDES = 32
BEND = 0.500  # Radius of the elbow's centre line.
CEILING = 0.340  # From the tube's centre to the ceiling.


def barrel():
    part = Part("Barrel")
    part.turned((0, 0, 0), AHEAD, [(0, TUBE), (0.055, TUBE), (0.062, TUBE + 0.006), (0.078, TUBE + 0.006), (0.085, TUBE), (0.915, TUBE),
                                   (0.922, TUBE + 0.006), (0.938, TUBE + 0.006), (0.945, TUBE), (1, TUBE)], "Network steel", SIDES, (False, False))
    # Riveted lap seam, turned away from the room's centre line.
    seam = Vector((math.cos(math.radians(200)), 0, math.sin(math.radians(200))))
    side = AHEAD.cross(seam)
    part.loft([[seam * r + side * s + AHEAD * y for r, s in ((TUBE - 0.004, -0.022), (TUBE + 0.004, -0.020), (TUBE + 0.004, 0.020), (TUBE - 0.004, 0.022))]
               for y in (0.090, 0.910)], "Network steel")
    for step in range(9):
        part.turned(seam * (TUBE + 0.003) + AHEAD * (0.130 + step * 0.0925), seam, [(0, 0.008), (0.003, 0.007), (0.005, 0.003)], "Worn edge", 8)
    return part.build()


def joint():
    part = Part("Joint")
    flange(part, (0, 0, 0), AHEAD)
    return part.build()


def elbow():
    part = Part("Elbow")
    rings, steps = [], 14
    for step in range(steps + 1):
        angle = math.pi / 2 * step / steps
        along = Vector((0, math.cos(angle), math.sin(angle)))
        inward = Vector((0, -math.sin(angle), math.cos(angle)))
        centre = Vector((0, 0, BEND)) - inward * BEND
        rings.append([centre + TUBE * (Vector((1, 0, 0)) * math.cos(math.tau * i / SIDES) + inward * math.sin(math.tau * i / SIDES))
                      for i in range(SIDES)])
        if step in (4, 10):  # Cast strengthening ribs.
            part.turned(centre - along * 0.011, along, [(0, TUBE - 0.004), (0.003, TUBE + 0.011), (0.019, TUBE + 0.011), (0.022, TUBE - 0.004)],
                        ["Network steel", "Worn edge", "Network steel"], SIDES)
    part.loft(rings, "Network steel", (False, False))
    return part.build()


def glass():
    """Dark discs close both ends, so the goods come out of the dark and go back into it."""
    part = Part("Glass")
    part.turned((0, 0, 0), AHEAD, [(0.040, 0.232), (0.960, 0.232)], "Tube glass", SIDES, (False, False))
    for start, way in ((0, 1), (1, -1)):
        part.turned(AHEAD * start, AHEAD * way, [(0, TUBE), (0.055, TUBE), (0.060, TUBE + 0.010), (0.092, TUBE + 0.010), (0.097, 0.240), (0.097, 0.226), (0.045, 0.226)],
                    ["Network steel", "Worn edge", "Network steel", "Worn edge", "Cable rubber", "Dark fitting"], SIDES, (False, True))
    part.turned((0, 0.485, 0), AHEAD, [(0, 0.234), (0, 0.257), (0.030, 0.257), (0.030, 0.234)], ["Worn edge", "Network steel", "Worn edge"], SIDES, (False, False))
    for step in range(4):
        angle = math.radians(45 + 90 * step)
        at = Vector((math.cos(angle), 0, math.sin(angle))) * 0.262
        part.turned(at + AHEAD * 0.050, AHEAD, [(0, 0.0095), (0.900, 0.0095)], "Worn edge", 10)
        for y in (0.076, 0.500, 0.924):
            part.turned(at + AHEAD * (y - 0.014), AHEAD, [(0, 0.017), (0.028, 0.017)], "Screw steel", 6)
    return part.build()


def hanger():
    """Strap around the tube on two rods from a ceiling channel."""
    part = Part("Hanger")
    part.turned((0, -0.025, 0), AHEAD, [(0, TUBE - 0.002), (0, TUBE + 0.007), (0.050, TUBE + 0.007), (0.050, TUBE - 0.002)],
                ["Worn edge", "Network steel", "Worn edge"], SIDES, (False, False))
    for sx in (-1, 1):
        x = sx * 0.282
        part.slab(sx * 0.274, 0, 0.056, 0.012, 0.002, 0.025, -0.025, "Network steel", "Worn edge", 0.0015)
        part.turned((x, 0, -0.030), (0, 0, 1), [(0, 0.0075), (CEILING + 0.020, 0.0075)], "Screw steel", 10)
        for z in (-0.022, 0.006):
            part.turned((x, 0, z), (0, 0, 1), [(0, 0.016), (0.016, 0.016)], "Dark fitting", 6)
    part.slab(0, CEILING - 0.018, 0.680, 0.036, 0.004, 0.032, -0.032, "Network steel", "Worn edge", 0.003)
    return part.build()


def collar():
    """Ring on the wall where the tube goes in. The wall's face is at the origin."""
    part = Part("Collar")
    part.turned((0, 0.004, 0), -AHEAD, [(0, 0.350), (0.018, 0.350), (0.024, 0.342), (0.024, 0.285), (0.052, 0.272), (0.056, 0.262), (0.056, TUBE - 0.004)],
                ["Worn edge", "Worn edge", "Network steel", "Cable rubber", "Cable rubber", "Cable rubber"], 36, (False, False))
    for bolt in circle((0, -0.018, 0), -AHEAD, 0.316, 8):
        part.turned(bolt, -AHEAD, [(0, 0.022), (0.004, 0.022), (0.005, 0.014), (0.018, 0.014)], "Screw steel", 6)
    return part.build()


def broken():
    """Barrel torn open about 0.6 m along, with the metal peeled outward."""
    part = Part("Broken")
    rng = random.Random(1951)
    tears = [0.60 + 0.10 * math.sin(i * 0.9) + rng.uniform(-0.075, 0.075) for i in range(SIDES)]
    flare = [max(0.0, rng.gauss(0.018, 0.022)) for _ in range(SIDES)]
    base = circle((0, 0, 0), AHEAD, 1, SIDES)

    def edge(radius, travel, bent):
        return [p * (radius + bent * flare[i]) + AHEAD * (travel if travel < 0.5 else tears[i] - (0.72 - travel)) for i, p in enumerate(base)]

    part.loft([edge(TUBE, 0, 0), edge(TUBE, 0.055, 0), edge(TUBE + 0.006, 0.062, 0), edge(TUBE + 0.006, 0.078, 0), edge(TUBE, 0.085, 0),
               edge(TUBE, 0.40, 0), edge(TUBE, 0.66, 0.4), edge(TUBE, 0.72, 1), edge(TUBE - 0.007, 0.72, 1), edge(TUBE - 0.007, 0.66, 0.4),
               edge(TUBE - 0.007, 0.40, 0), edge(TUBE - 0.007, 0.10, 0)],
              ["Network steel"] * 6 + ["Worn edge", "Screw steel"] + ["Dark fitting"] * 3, (False, True))
    return part.build(smooth=28)


bpy.ops.wm.read_factory_settings(use_empty=True)
for piece in (barrel, joint, elbow, glass, hanger, collar, broken):
    piece()
save("pneumatic_tube")
