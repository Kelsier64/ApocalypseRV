"""Sealed door: a riveted steel leaf welded into its frame under a NO ENTRY plate, 1.40 x 2.56 x 0.17 m.

The origin is on the wall at floor level in the middle of the door. The wall is Y = 0.
GapLight is the strip seen through the gap around the leaf.
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import OUT, Part, rect, save  # noqa: E402

FRAME = -0.150
LEAF = -0.085
MIDDLE = 1.170  # Height of the leaf's centre.
OPENING = (1.060, 2.300)
GAP = 0.020
PLATE = (0, 1.560, 0.460, 0.230)


def bead(part, at, axis, length, rng):
    """Lumpy weld, half sunk into the joint."""
    count = max(4, round(length / 0.011))
    profile = [(0, 0.005)] + [(length * (i + 0.5) / count, 0.0135 + rng.uniform(-0.0025, 0.003)) for i in range(count)] + [(length, 0.005)]
    part.turned(at, axis, profile, "Screw steel", 8)


def door():
    part = Part("Door")
    width, height = OPENING
    part.loft([rect(0, 1.280, 1.400, 2.560, 0.012, 0.010), rect(0, 1.280, 1.400, 2.560, 0.012, FRAME + 0.008), rect(0, 1.280, 1.384, 2.544, 0.010, FRAME),
               rect(0, MIDDLE, width + 0.012, height + 0.012, 0.012, FRAME), rect(0, MIDDLE, width, height, 0.010, FRAME + 0.006),
               rect(0, MIDDLE, width, height, 0.010, 0.010)],
              ["Network steel", "Worn edge", "Network steel", "Worn edge", "Dark fitting", "Network steel"], closed=True)
    w, h = width - 2 * GAP, height - 2 * GAP
    part.slab(0, MIDDLE, w, h, 0.012, -0.030, LEAF, "Network steel", "Worn edge", 0.004)
    # Riveted border strap.
    part.loft([rect(0, MIDDLE, w - 0.030, h - 0.030, 0.010, LEAF + 0.002), rect(0, MIDDLE, w - 0.030, h - 0.030, 0.010, LEAF - 0.012),
               rect(0, MIDDLE, w - 0.190, h - 0.190, 0.010, LEAF - 0.012), rect(0, MIDDLE, w - 0.190, h - 0.190, 0.010, LEAF + 0.002)],
              ["Worn edge", "Network steel", "Worn edge", "Network steel"], closed=True)

    def rivet(x, y, z):
        part.turned((x, y + 0.001, z), OUT, [(0, 0.0135), (0.005, 0.0120), (0.009, 0.0060)], "Worn edge", 10)

    for i in range(16):
        for sx in (-1, 1):
            rivet(sx * (w / 2 - 0.055), LEAF - 0.012, MIDDLE - h / 2 + 0.055 + i * (h - 0.110) / 15)
    for i in range(1, 6):
        for sz in (-1, 1):
            rivet(-w / 2 + 0.055 + i * (w - 0.110) / 6, LEAF - 0.012, MIDDLE + sz * (h / 2 - 0.055))
    for x in (-0.615, 0.615):
        for z in (0.140, 0.900, 1.660, 2.420):
            part.turned((x, FRAME + 0.001, z), OUT, [(0, 0.030), (0.005, 0.030), (0.006, 0.019), (0.022, 0.019)], "Screw steel", 6)
    rng = random.Random(4812)
    # Bars from jamb to jamb, and the blank where the lock used to be.
    for z, tilt in ((0.640, 0.010), (2.020, -0.014)):
        half = 0.045
        rings = [[Vector((x, y, z + s * tilt + dz)) for dz, y in ((-half, FRAME + 0.002), (half, FRAME + 0.002), (half, FRAME - 0.020), (-half, FRAME - 0.020))]
                 for s, x in ((-1, -0.665), (1, 0.665))]
        part.loft(rings, "Network steel")
        for s in (-1, 1):
            for dz in (-half, half):
                bead(part, (s * 0.600 - 0.050, FRAME - 0.003, z + s * tilt + dz), (1, 0, 0), 0.100, rng)
            bead(part, (s * 0.665, FRAME - 0.003, z + s * tilt - half), (0, 0, 1), 2 * half, rng)
    part.slab(0.300, 1.060, 0.170, 0.300, 0.008, LEAF + 0.002, LEAF - 0.010, "Worn edge", "Worn edge", 0.002)
    for sx in (-1, 1):
        bead(part, (0.300 + sx * 0.085, LEAF - 0.003, 0.912), (0, 0, 1), 0.296, rng)
    for sz in (-1, 1):
        bead(part, (0.217, LEAF - 0.003, 1.060 + sz * 0.150), (1, 0, 0), 0.166, rng)
    # Stitch welds leave the gap open between them.
    for i in range(6):
        for sx in (-1, 1):
            bead(part, (sx * (width / 2 - GAP / 2), LEAF - 0.004, 0.150 + i * 0.385 + rng.uniform(-0.03, 0.03)), (0, 0, 1), rng.uniform(0.09, 0.15), rng)
    for i in range(3):
        bead(part, (-0.400 + i * 0.330, LEAF - 0.004, MIDDLE + height / 2 - GAP / 2), (1, 0, 0), rng.uniform(0.09, 0.14), rng)
    x, z, pw, ph = PLATE
    for sx in (-1, 1):
        for sz in (-1, 1):
            part.screw((x + sx * (pw / 2 - 0.022), LEAF - 0.0135, z + sz * (ph / 2 - 0.022)), OUT, 0.0065)
    return part.build()


def plate():
    part = Part("Plate", (PLATE[0], LEAF, PLATE[1]))
    x, z, w, h = PLATE
    part.slab(x, z, w, h, 0.006, LEAF + 0.001, LEAF - 0.0135, "Entry plate", bevel=0.002)
    return part.build(PLATE)


def gap_light():
    part = Part("GapLight")
    width, height = OPENING
    part.loft([rect(0, MIDDLE, width + 0.004, height + 0.004, 0.010, -0.034), rect(0, MIDDLE, width - 2 * GAP - 0.010, height - 2 * GAP - 0.010, 0.010, -0.034)],
              "Gap light", (False, False))
    return part.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
door()
plate()
gap_light()
save("sealed_door")
