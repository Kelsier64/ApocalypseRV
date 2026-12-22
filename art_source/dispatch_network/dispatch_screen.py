"""RV dispatch screen: a radar-room CRT in a wall yoke, 0.60 x 0.49 x 0.31 m.

Drawn at 0.46 m wide, then enlarged: the game's low 3D resolution blurs text on a smaller tube.
The origin is the middle of the box. The wall plate lies on Y = 0.156 and the hood ends at Y = -0.156.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import (OUT, Part, fuse, hood, key_guard, lamp_socket, louvres, maker_plate, pilot_lens, rect,  # noqa: E402
                 repeat_button, save, tube_glass)

FACE = -0.080  # Front sheet of the case.
SCREEN = (-0.036, 0.031, 0.270, 0.2025)  # Centre X and Z, width, height: 4:3.
COLUMN = 0.163  # Lamp, button and fuses to the right of the tube.
STRIP = FACE - 0.004  # Front of the raised control strip.


def case():
    part = Part("Case")
    x, z, w, h = SCREEN
    # One folded shell: tube neck cover, body, rolled front lip, then the sheet around the tube.
    part.loft([
        rect(0, 0.004, 0.236, 0.196, 0.020, 0.094), rect(0, 0.004, 0.250, 0.210, 0.024, 0.088),
        rect(0, 0.004, 0.270, 0.226, 0.026, 0.060), rect(0, 0, 0.392, 0.322, 0.024, 0.020),
        rect(0, 0, 0.400, 0.330, 0.022, 0.010), rect(0, 0, 0.400, 0.330, 0.022, -0.056),
        rect(0, 0, 0.414, 0.344, 0.024, -0.058), rect(0, 0, 0.420, 0.350, 0.026, -0.062),
        rect(0, 0, 0.420, 0.350, 0.026, -0.076), rect(0, 0, 0.412, 0.342, 0.022, FACE),
        rect(x, z, w + 0.044, h + 0.044, 0.030, FACE), rect(x, z, w + 0.044, h + 0.044, 0.030, -0.050),
    ], ["Network steel"] * 6 + ["Worn edge", "Network steel", "Worn edge", "Network steel", "Dark fitting"])
    # Cooling slots over the neck, on the sloped top.
    for i in range(7):
        cx = -0.108 + i * 0.036
        part.loft([[Vector((cx + sx * 0.0075, y, top + lift)) for sx, y, top in
                    ((-1, 0.027, 0.1532), (1, 0.027, 0.1532), (1, 0.053, 0.1236), (-1, 0.053, 0.1236))]
                   for lift in (-0.004, 0.0012)], "Dark fitting")
    louvres(part, -0.080, -0.1105, 0.208, 3, FACE)
    maker_plate(part, 0.092, -0.128, FACE)
    for sx in (-1, 1):
        for sz in (-1, 1):
            part.screw((sx * 0.194, FACE, sz * 0.159), OUT, 0.0055)
    # Raised control strip.
    part.slab(COLUMN, 0.031, 0.062, 0.232, 0.008, FACE + 0.001, STRIP, "Network steel", "Worn edge", 0.0012)
    for z in (-0.0755, 0.1375):
        part.screw((COLUMN, STRIP, z), OUT, 0.0038)
    lamp_socket(part, COLUMN, 0.101, STRIP)
    key_guard(part, COLUMN, 0.036, STRIP)
    for sx in (-1, 1):
        fuse(part, COLUMN + sx * 0.0135, -0.038, STRIP)
    return part.build()


def yoke():
    """Wall plate and folded arms. The case hangs between two pivot knobs."""
    part = Part("WallYoke")
    part.slab(0, 0, 0.250, 0.380, 0.012, 0.120, 0.113, "Network steel", "Worn edge", 0.0012)
    for sx in (-1, 1):
        for sz in (-1, 1):
            part.screw((sx * 0.106, 0.113, sz * 0.178), OUT, 0.0065)
    part.slab(0, 0.0, 0.4240, 0.089, 0.004, 0.1135, 0.1065, "Network steel", bevel=0.0015)
    for sx in (-1, 1):
        outline = [(0.112, 0.045), (0.060, 0.045)]
        outline += [(-0.020 - 0.032 * math.sin(math.pi * k / 10), 0.032 * math.cos(math.pi * k / 10)) for k in range(11)]
        outline += [(0.060, -0.045), (0.112, -0.045)]
        part.loft([[Vector((sx * 0.2065, y, z)) for y, z in outline], [Vector((sx * 0.2125, y, z)) for y, z in outline]],
                  "Network steel")
        # Pivot spacer into the case, then a fluted locking knob.
        part.turned((sx * 0.198, -0.020, 0), (sx, 0, 0), [(0, 0.016), (0.009, 0.016)], "Dark fitting", 20)
        part.turned((sx * 0.2120, -0.020, 0), (sx, 0, 0), [(0, 0.013), (0.003, 0.013)], "Screw steel", 20)
        rings = []
        for travel, radius in ((0.0025, 0.0185), (0.0040, 0.0205), (0.0140, 0.0200), (0.0175, 0.0165)):
            rings.append([Vector((sx * (0.2120 + travel), -0.020 + r * math.cos(a), r * math.sin(a)))
                          for k in range(48) for a in [math.tau * k / 48]
                          for r in [radius - (0.0016 if k % 4 == 0 else 0)]])
        part.loft(rings, "Bakelite")
    return part.build()


def lead():
    """Armoured supply lead from the case floor back to the wall plate."""
    part = Part("SupplyLead")
    part.turned((0.120, 0.000, -0.160), (0, 0, -1), [(0, 0.013), (0.012, 0.013), (0.0135, 0.0105), (0.020, 0.0100), (0.0215, 0.008)],
                ["Dark fitting", "Screw steel", "Dark fitting", "Dark fitting"], 6)
    start, end = Vector((0.120, 0.000, -0.178)), Vector((0.098, 0.109, -0.128))
    path = [start, start + Vector((0, 0.001, -0.008))]
    a, b, c, d = path[-1], Vector((0.120, 0.014, -0.206)), Vector((0.104, 0.074, -0.196)), end + Vector((0, -0.006, -0.006))
    for i in range(1, 19):
        t = i / 18
        path.append(a * (1 - t) ** 3 + b * 3 * t * (1 - t) ** 2 + c * 3 * t * t * (1 - t) + d * t ** 3)
    path.append(end + Vector((0, 0.004, 0)))
    part.tube(path, 0.0062, "Cable rubber")
    part.slab(0.098, -0.128, 0.034, 0.034, 0.005, 0.1135, 0.103, "Dark fitting", bevel=0.0015)
    return part.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
Part.scale = 1.3
case()
hood(SCREEN, FACE)
tube_glass(SCREEN, FACE)
pilot_lens(COLUMN, 0.101, STRIP)
repeat_button(COLUMN, 0.036, STRIP)
yoke()
lead()
save("dispatch_screen")
