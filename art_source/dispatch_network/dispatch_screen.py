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
from kit import Part, rect, save  # noqa: E402

FACE = -0.080  # Front sheet of the case.
SCREEN = (-0.036, 0.031, 0.270, 0.2025)  # Centre X and Z, width, height: 4:3.
COLUMN = 0.163  # Lamp, button and fuses to the right of the tube.
OUT = (0, -1, 0)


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
    # Pressed louvres under the tube shed drips and shade their slots.
    for row in range(3):
        top = -0.1105 - row * 0.0165
        part.slab(-0.080, top - 0.0065, 0.196, 0.0055, 0.002, FACE + 0.002, FACE - 0.0008, "Dark fitting", bevel=0.0004)
        half = 0.104
        profile = [(FACE + 0.001, top + 0.004), (FACE - 0.0068, top - 0.0036), (FACE - 0.0060, top - 0.0050),
                   (FACE + 0.001, top - 0.0036)]
        part.loft([[Vector((-0.080 + end * half, y, zz)) for y, zz in profile]
                   for end in (-1, 1)], "Network steel")
    # Blank stamped maker's plate.
    part.slab(0.092, -0.128, 0.076, 0.034, 0.003, FACE + 0.001, FACE - 0.0018, "Screw steel", "Worn edge", 0.0006)
    part.slab(0.092, -0.128, 0.060, 0.020, 0.002, FACE, FACE - 0.0024, "Worn edge", bevel=0.0004)
    for sx in (-1, 1):
        part.turned((0.092 + sx * 0.0338, -0.0815, -0.128), OUT, [(0, 0.0024), (0.0012, 0.0024), (0.002, 0.0014)],
                    "Dark fitting", 10)
    for sx in (-1, 1):
        for sz in (-1, 1):
            part.screw((sx * 0.194, FACE, sz * 0.159), OUT, 0.0055)
    # Raised control strip.
    part.slab(COLUMN, 0.031, 0.062, 0.232, 0.008, FACE + 0.001, FACE - 0.004, "Network steel", "Worn edge", 0.0012)
    for z in (-0.0755, 0.1375):
        part.screw((COLUMN, FACE - 0.004, z), OUT, 0.0038)
    # Lamp socket, button guard and two capped fuses.
    strip = FACE - 0.004
    part.turned((COLUMN, strip + 0.001, 0.101), OUT,
                [(0, 0.0165), (0.004, 0.0165), (0.0055, 0.0150), (0.0055, 0.0118), (0.002, 0.0115)],
                ["Dark fitting", "Worn edge", "Screw steel", "Dark fitting"], 24)
    part.loft([rect(COLUMN, 0.036, 0.050, 0.050, 0.007, strip + 0.001), rect(COLUMN, 0.036, 0.050, 0.050, 0.007, strip - 0.007),
               rect(COLUMN, 0.036, 0.047, 0.047, 0.006, strip - 0.0085), rect(COLUMN, 0.036, 0.041, 0.041, 0.005, strip - 0.0085),
               rect(COLUMN, 0.036, 0.040, 0.040, 0.005, strip - 0.0005)],
              ["Dark fitting", "Worn edge", "Worn edge", "Dark fitting"])
    for sx in (-1, 1):
        at = (COLUMN + sx * 0.0135, strip + 0.001, -0.038)
        part.turned(at, OUT, [(0, 0.0112), (0.003, 0.0112), (0.0035, 0.0090), (0.012, 0.0086), (0.0135, 0.0072)],
                    ["Screw steel", "Screw steel", "Bakelite", "Bakelite"], 18)
        part.loft([[Vector((at[0] + a * 0.0058, y, -0.038 + b * 0.0011)) for a, b in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
                   for y in (strip - 0.012, strip - 0.0131)], "Screw steel")
    return part.build()


def hood():
    """Rolled steel visor around the tube with a rubber viewing lip and a deep dark throat."""
    part = Part("Hood")
    x, z, w, h = SCREEN
    outer = rect(x, z, w + 0.050, h + 0.050, 0.032, FACE + 0.002)
    top = z + h / 2 + 0.025
    bottom = z - h / 2 - 0.025

    def reach(point, deep, shallow):
        """The visor projects fully at the top and tapers toward the bottom."""
        blend = min(max((point.z - bottom) / (top - bottom), 0), 1)
        return shallow + (deep - shallow) * blend ** 0.8

    def ring(grow, deep, shallow):
        return [Vector((p.x, -reach(p, deep, shallow), p.z)) for p in rect(x, z, w + grow, h + grow, 0.012 + grow * 0.4, 0)]

    part.loft([outer, ring(0.050, 0.1125, 0.0880), ring(0.0535, 0.1130, 0.0885), ring(0.0535, 0.1190, 0.0945),
               ring(0.0490, 0.1200, 0.0955), ring(0.0410, 0.1200, 0.0955), ring(0.0370, 0.1180, 0.0935),
               ring(0.0370, 0.1100, 0.0860), rect(x, z, w + 0.006, h + 0.006, 0.0150, -0.066),
               rect(x, z, w - 0.004, h - 0.004, 0.0130, -0.056)],
              ["Network steel"] + ["Cable rubber"] * 5 + ["Dark fitting"] * 3, (False, False))
    return part.build()


def screen():
    part = Part("Screen")
    x, z, w, h = SCREEN
    columns, rows = 16, 12
    points = []
    for row in range(rows + 1):
        for column in range(columns + 1):
            u, v = column / columns * 2 - 1, row / rows * 2 - 1
            points.append((x + u * w / 2, -0.0595 - 0.0085 * (1 - u * u) * (1 - v * v) ** 0.9, z + v * h / 2))
    faces = [[row * (columns + 1) + c, row * (columns + 1) + c + 1, (row + 1) * (columns + 1) + c + 1,
              (row + 1) * (columns + 1) + c] for row in range(rows) for c in range(columns)]
    part.add(points, faces, "Phosphor glass")
    built = part.build(SCREEN)
    if built.data.polygons[0].normal.y > 0:
        built.data.flip_normals()
    return built


def lamp():
    pivot = (COLUMN, FACE - 0.004, 0.101)
    part = Part("PilotLens", pivot)
    part.turned(pivot, OUT, [(0, 0.0117), (0.004, 0.0117), (0.0085, 0.0092), (0.0105, 0.0045)], "Pilot lens", 8)
    return part.build(smooth=5)


def button():
    pivot = (COLUMN, FACE - 0.004, 0.036)
    part = Part("RepeatButton", pivot)
    part.slab(COLUMN, 0.036, 0.0375, 0.0375, 0.0045, pivot[1], pivot[1] - 0.0125, "Bakelite", bevel=0.0018)
    # Three finger ribs.
    for step in (-1, 0, 1):
        part.slab(COLUMN, 0.036 + step * 0.008, 0.022, 0.0028, 0.0012, pivot[1] - 0.012, pivot[1] - 0.0138, "Bakelite", bevel=0.0005)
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
for build in (case, hood, screen, lamp, button, yoke, lead):
    build()
save("dispatch_screen")
