"""Supervisor terminal: the dispatch room's wall cabinet, a CRT over a speaker grille, 0.96 x 1.42 x 0.34 m.

The origin is on the wall at the middle of the cabinet, 1.5 m above the floor, which puts the tube
just above standing eye height. The wall is Y = 0. The conduits reach the floor at Z = -1.5.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import (OUT, Part, fuse, hood, key_guard, lamp_socket, louvres, maker_plate, pilot_lens, rect,  # noqa: E402
                 repeat_button, save, tube_glass)

K = 1.95  # Size of the family's parts over the cab screen's drawing.
FACE = -0.262
SCREEN = (0, 0.280, 0.600, 0.450)  # Centre X and Z, width, height: 4:3.
ROW = -0.076  # Lamp, key, plate and fuses between the tube and the speaker.
STRIP = FACE - 0.010
LAMP, KEY = -0.318, -0.205
GRILLE = (0, -0.405, 0.800, 0.520)  # Centre X and Z, width, height.
FLOOR = -1.5
LINES = ((-0.290, 0.026), (-0.160, 0.026), (0.235, 0.038))  # Conduit X and radius.


def cabinet():
    part = Part("Case")
    x, z, w, h = SCREEN
    part.loft([
        rect(0, 0, 0.840, 1.340, 0.020, -0.034), rect(0, 0, 0.860, 1.360, 0.022, -0.040),
        rect(0, 0, 0.860, 1.360, 0.022, -0.206), rect(0, 0, 0.888, 1.388, 0.028, -0.210),
        rect(0, 0, 0.900, 1.400, 0.032, -0.218), rect(0, 0, 0.900, 1.400, 0.032, -0.252),
        rect(0, 0, 0.880, 1.380, 0.026, FACE),
        rect(x, z, w + 0.044 * K, h + 0.044 * K, 0.030 * K, FACE), rect(x, z, w + 0.044 * K, h + 0.044 * K, 0.030 * K, FACE + 0.055),
    ], ["Network steel"] * 3 + ["Worn edge", "Network steel", "Worn edge", "Network steel", "Dark fitting"])
    # Drip cowl folded over the top edge.
    profile = [(-0.036, 0.678), (-0.036, 0.716), (-0.225, 0.716), (-0.300, 0.690), (-0.300, 0.676), (-0.292, 0.676),
               (-0.292, 0.684), (-0.224, 0.706), (-0.224, 0.690)]
    part.loft([[Vector((end * 0.462, y, zz)) for y, zz in profile] for end in (-1, 1)], "Network steel")
    part.tube([(-0.462, -0.2985, 0.6765), (0.462, -0.2985, 0.6765)], 0.0045, "Worn edge", 8)
    louvres(part, -0.150, 0.655, 0.440, 3, FACE, 1.7)
    maker_plate(part, 0.270, 0.620, FACE, 2.0)
    for sx in (-1, 1):
        for zz in (0.655, 0.005, -0.145, -0.665):
            part.screw((sx * 0.418, FACE, zz), OUT, 0.0095)
    # Raised control strip.
    part.slab(0, ROW, 0.780, 0.106, 0.014, FACE + 0.001, STRIP, "Network steel", "Worn edge", 0.0025)
    for sx in (-1, 1):
        part.screw((sx * 0.368, STRIP, ROW), OUT, 0.0065)
    lamp_socket(part, LAMP, ROW, STRIP, 2.0)
    key_guard(part, KEY, ROW, STRIP, K)
    maker_plate(part, -0.010, ROW, STRIP, 2.0)
    for i in range(3):
        fuse(part, 0.172 + i * 0.066, ROW, STRIP, K)
    # Knuckle hinges on the left, toggle latches on the right.
    for zz in (0.500, 0.0, -0.500):
        part.turned((-0.459, -0.238, zz - 0.060), (0, 0, 1),
                    [(0, 0.008), (0.002, 0.0115), (0.038, 0.0115), (0.040, 0.0095), (0.042, 0.0115), (0.078, 0.0115),
                     (0.080, 0.0095), (0.082, 0.0115), (0.118, 0.0115), (0.120, 0.008)], "Dark fitting", 14)
    for zz in (0.380, -0.380):
        part.loft([[Vector((xx, y, zz + dz)) for y, dz in ((-0.150, 0.026), (-0.256, 0.020), (-0.256, -0.020), (-0.150, -0.026))]
                   for xx in (0.440, 0.457)], "Dark fitting")
        part.loft([[Vector((xx, y, zz + dz)) for y, dz in ((-0.165, 0.014), (-0.268, 0.013), (-0.268, -0.013), (-0.165, -0.014))]
                   for xx in (0.455, 0.466)], "Screw steel")
    # Side vents where the tube runs hot.
    for sx in (-1, 1):
        for i in range(6):
            zz = 0.420 - i * 0.034
            part.loft([[Vector((sx * xx, y, zz + dz)) for y, dz in ((-0.070, 0.006), (-0.180, 0.006), (-0.180, -0.006), (-0.070, -0.006))]
                       for xx in (0.426, 0.4312)], "Dark fitting")
    # Wall rails with bolted ears.
    for zz in (0.500, -0.500):
        part.slab(0, zz, 0.960, 0.090, 0.010, -0.0005, -0.036, "Network steel", "Worn edge", 0.003)
        for sx in (-1, 1):
            part.turned((sx * 0.455, -0.035, zz), OUT, [(0, 0.017), (0.003, 0.017), (0.0035, 0.0125), (0.013, 0.0125), (0.015, 0.010)],
                        ["Dark fitting", "Dark fitting", "Screw steel", "Screw steel"], 6)
    return part.build()


def speaker():
    """The supervisor's voice: heavy slats in a cast frame, two cones in the dark behind them."""
    part = Part("Grille")
    x, z, w, h = GRILLE
    part.loft([rect(x, z, w, h, 0.034, FACE + 0.001), rect(x, z, w, h, 0.034, FACE - 0.026), rect(x, z, w - 0.010, h - 0.010, 0.030, FACE - 0.032),
               rect(x, z, w - 0.054, h - 0.054, 0.020, FACE - 0.032), rect(x, z, w - 0.062, h - 0.062, 0.018, FACE - 0.028),
               rect(x, z, w - 0.062, h - 0.062, 0.018, FACE - 0.0015)],
              ["Network steel", "Worn edge", "Network steel", "Worn edge", "Dark fitting"], (False, True))
    for sx in (-1, 1):
        cone = (x + sx * 0.180, FACE - 0.001, z)
        part.turned(cone, OUT, [(0, 0.168), (0.007, 0.168), (0.009, 0.160), (0.009, 0.150), (0.006, 0.142), (0.0015, 0.060), (0.0015, 0.050),
                                (0.006, 0.040), (0.009, 0.020)],
                    ["Dark fitting", "Worn edge", "Dark fitting", "Cable rubber", "Cable rubber", "Cable rubber", "Screw steel", "Screw steel"], 32)
    inner_w, inner_h, count = w - 0.062, h - 0.062, 9
    pitch = inner_h / count
    for i in range(count):
        zz = z + inner_h / 2 - pitch * (i + 0.5)
        # Folded slat. It tips up, so the voice and the view of the cones reach a standing listener.
        profile = [(-0.0110, -0.0165), (-0.0135, -0.0175), (-0.0270, 0.0095), (-0.0265, 0.0145), (-0.0225, 0.0140), (-0.0235, 0.0090)]
        part.loft([[Vector((x + end * (inner_w / 2 + 0.001), FACE + y, zz + dz)) for y, dz in profile] for end in (-1, 1)], "Network steel")
        part.tube([(x - inner_w / 2, FACE - 0.0262, zz + 0.0125), (x + inner_w / 2, FACE - 0.0262, zz + 0.0125)], 0.0036, "Worn edge", 8)
    for sx in (-1, 0, 1):
        part.slab(x + sx * 0.246, z, 0.022, inner_h + 0.004, 0.003, FACE - 0.024, FACE - 0.0335, "Network steel", "Worn edge", 0.002)
        for sz in (-1, 0, 1):
            part.screw((x + sx * 0.246, FACE - 0.0335, z + sz * pitch * 3), OUT, 0.0060)
    for sx in (-1, 1):
        for sz in (-1, 1):
            part.screw((x + sx * (w / 2 - 0.020), FACE - 0.032, z + sz * (h / 2 - 0.020)), OUT, 0.0070)
    return part.build()


def conduits():
    """Power and trunk lines from the cabinet floor into the slab."""
    part = Part("Conduits")
    bottom = -0.680
    for cx, radius in LINES:
        y = -0.120
        gland = [(0, radius * 1.75), (0.022, radius * 1.75), (0.026, radius * 1.45), (0.052, radius * 1.35), (0.056, radius)]
        part.turned((cx, y, bottom + 0.002), (0, 0, -1), gland, ["Dark fitting", "Dark fitting", "Screw steel", "Dark fitting"], 8)
        part.turned((cx, y, bottom - 0.050), (0, 0, -1), [(0, radius), (bottom - 0.050 - FLOOR - 0.010, radius)], "Network steel", 18)
        part.turned((cx, y, FLOOR), (0, 0, 1), [(0, radius * 2.3), (0.008, radius * 2.3), (0.011, radius * 2.1), (0.011, radius * 1.3),
                                                (0.034, radius * 1.25), (0.037, radius)],
                    ["Dark fitting", "Dark fitting", "Dark fitting", "Screw steel", "Screw steel"], 20)
    # One saddle holds all three to the wall.
    part.slab(-0.025, -1.120, 0.670, 0.044, 0.004, -0.0005, -0.030, "Network steel", "Worn edge", 0.002)
    for cx, radius in LINES:
        outer = radius + 0.005
        arch = [(cx + outer * math.cos(math.pi * i / 12), -0.120 - outer * math.sin(math.pi * i / 12)) for i in range(13)]
        shape = [(cx + outer, -0.028)] + arch + [(cx - outer, -0.028)]
        part.loft([[Vector((px, py, -1.120 + end * 0.015)) for px, py in shape] for end in (-1, 1)], "Dark fitting")
    return part.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
cabinet()
hood(SCREEN, FACE, K)
tube_glass(SCREEN, FACE, K)
speaker()
pilot_lens(LAMP, ROW, STRIP, 2.0)
repeat_button(KEY, ROW, STRIP, K)
conduits()
save("supervisor_terminal")
