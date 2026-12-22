"""Delivery port: a cast floor housing with a round breech hatch, 0.86 x 1.82 x 0.86 m.

The origin is on the wall at floor level. The wall is Y = 0. The pneumatic tube leaves upward from
the flange at Y = -0.36, Z = 1.82.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import OUT, Part, flange, lamp_socket, louvres, maker_plate, pilot_lens, rect, save  # noqa: E402

UP = (0, 0, 1)
FACE = -0.660
STRIP = FACE - 0.010
SEAT = FACE - 0.096  # Machined ring the hatch closes on.
HATCH = 1.030  # Height of the hatch's centre.
HINGE = (-0.355, SEAT - 0.040, HATCH)
LEVER = (0.366, SEAT - 0.062, HATCH)
ROW = 1.490
GAUGE, LAMP = 0.0, -0.225
AXIS = -0.360  # Y of the tube.


def ring(radius, y, z=HATCH):
    return rect(0, z, 2 * radius, 2 * radius, radius * 0.999, y, 8)


def housing():
    part = Part("Case")

    def shell(grow, y):
        return rect(0, 0.860, 0.800 + grow, 1.520 + grow, 0.160 + grow / 2, y, 8)

    part.loft([shell(-0.02, -0.030), shell(0, -0.040), shell(0, -0.615), shell(-0.012, -0.642), shell(-0.050, FACE),
               ring(0.345, FACE), ring(0.335, FACE - 0.012), ring(0.335, SEAT + 0.008), ring(0.327, SEAT), ring(0.262, SEAT),
               ring(0.240, SEAT + 0.012), ring(0.235, -0.200)],
              ["Network steel"] * 4 + ["Network steel", "Worn edge", "Network steel", "Worn edge", "Screw steel", "Worn edge", "Dark fitting"])
    # Cast seam around the housing, the plinth and the neck up to the tube.
    part.slab(0, 0.860, 0.850, 1.570, 0.185, -0.285, -0.325, "Network steel", "Worn edge", 0.006)
    part.slab(0, 0.060, 0.860, 0.120, 0.012, -0.020, -0.690, "Network steel", "Worn edge", 0.006)
    part.turned((0, AXIS, 1.560), UP, [(0, 0.290), (0.080, 0.290), (0.105, 0.282), (0.150, 0.256), (0.190, 0.250), (0.245, 0.250)],
                "Network steel", 32)
    flange(part, (0, AXIS, 1.800), UP)
    for sx in (-1, 1):
        for z in (0.205, 0.620, 1.400):
            part.turned((sx * 0.405, -0.305, z), (sx, 0, 0), [(0, 0.016), (0.030, 0.016)], "Screw steel", 6)
        for z in (0.215, 0.590):
            part.screw((sx * 0.322, FACE, z), OUT, 0.012)
    # Instruments over the hatch.
    part.slab(0, ROW, 0.600, 0.130, 0.018, FACE + 0.001, STRIP, "Network steel", "Worn edge", 0.0025)
    lamp_socket(part, LAMP, ROW, STRIP, 2.0)
    maker_plate(part, 0.200, ROW, STRIP, 1.7)
    part.turned((GAUGE, STRIP + 0.001, ROW), OUT, [(0, 0.062), (0.020, 0.062), (0.024, 0.058), (0.024, 0.051), (0.012, 0.050)],
                ["Dark fitting", "Worn edge", "Screw steel", "Dark fitting"], 28)
    for step in range(9):
        angle = math.radians(225 - step * 33.75)
        out, side = Vector((math.cos(angle), 0, math.sin(angle))), Vector((-math.sin(angle), 0, math.cos(angle)))
        inner, wide = (0.036, 0.0022) if step % 4 == 0 else (0.040, 0.0013)
        middle = Vector((GAUGE, 0, ROW))
        corners = [middle + out * r + side * s for r, s in ((inner, -wide), (0.047, -wide), (0.047, wide), (inner, wide))]
        part.loft([[c + Vector((0, STRIP - d, 0)) for c in corners] for d in (0.0105, 0.0122)], "Screw steel")
    louvres(part, 0, 0.520, 0.440, 6, FACE, 2.0)
    # Hinge posts and the lever's stub shaft.
    for sz in (-1, 1):
        part.slab(HINGE[0], HATCH + sz * 0.215, 0.040, 0.050, 0.006, FACE + 0.002, HINGE[1] + 0.004, "Network steel", "Worn edge", 0.003)
        part.turned((HINGE[0], HINGE[1], HATCH + sz * 0.215 - 0.028), UP, [(0, 0.018), (0.004, 0.022), (0.052, 0.022), (0.056, 0.018)],
                    "Dark fitting", 16)
    part.turned((LEVER[0], FACE + 0.002, HATCH), OUT, [(0, 0.030), (0.020, 0.030), (0.024, 0.018), (0.159, 0.018)], "Worn edge", 18)
    # Compressed air from the wall.
    part.tube([(0.290, -0.170, 1.560), (0.290, -0.170, 1.900), (0.290, -0.160, 1.945), (0.290, -0.130, 1.975), (0.290, -0.085, 1.985),
               (0.290, 0.010, 1.985)], 0.024, "Dark fitting", 12)
    part.turned((0.290, 0.001, 1.985), OUT, [(0, 0.050), (0.012, 0.050), (0.016, 0.044)], "Worn edge", 18)
    part.turned((0.290, -0.170, 1.600), UP, [(0, 0.038), (0.040, 0.038), (0.046, 0.030)], "Screw steel", 6)
    return part.build()


def hatch():
    """Swings open to the left around its pivot."""
    part = Part("Hatch", HINGE)
    part.turned((0, SEAT + 0.004, HATCH), OUT,
                [(-0.030, 0.205), (-0.024, 0.222), (0, 0.228), (0, 0.258), (0.010, 0.258), (0.010, 0.312), (0.018, 0.328), (0.052, 0.328),
                 (0.062, 0.318), (0.066, 0.272), (0.088, 0.225), (0.108, 0.150), (0.116, 0.075), (0.118, 0.040)],
                ["Worn edge", "Screw steel", "Cable rubber", "Cable rubber", "Cable rubber", "Network steel", "Worn edge", "Network steel",
                 "Worn edge"] + ["Network steel"] * 4, 40)
    for step in range(12):
        angle = math.tau * (step + 0.5) / 12
        part.turned((0.292 * math.cos(angle), SEAT - 0.055, HATCH + 0.292 * math.sin(angle)), OUT, [(0, 0.013), (0.022, 0.013)], "Screw steel", 6)
    for sz in (-1, 1):
        z = HATCH + sz * 0.140
        part.slab(-0.245, z, 0.220, 0.056, 0.010, SEAT - 0.036, SEAT - 0.078, "Network steel", "Worn edge", 0.004)
        part.turned((HINGE[0], HINGE[1], z - 0.045), UP, [(0, 0.018), (0.004, 0.022), (0.086, 0.022), (0.090, 0.018)], "Dark fitting", 16)
    part.turned((HINGE[0], HINGE[1], HATCH - 0.250), UP, [(0, 0.008), (0.003, 0.011), (0.497, 0.011), (0.500, 0.008)], "Screw steel", 12)
    # Grab handle.
    y = SEAT - 0.100
    part.tube([(-0.110, y, HATCH), (-0.110, y - 0.055, HATCH), (-0.098, y - 0.075, HATCH), (-0.075, y - 0.085, HATCH), (0.075, y - 0.085, HATCH),
               (0.098, y - 0.075, HATCH), (0.110, y - 0.055, HATCH), (0.110, y, HATCH)], 0.0145, "Worn edge", 12)
    for sx in (-1, 1):
        part.turned((sx * 0.110, y + 0.004, HATCH), OUT, [(0, 0.032), (0.014, 0.032), (0.018, 0.026)], "Dark fitting", 18)
    return part.build()


def lever():
    """Cam that clamps the hatch rim. A quarter turn frees it."""
    part = Part("Lever", LEVER)
    x, y, z = LEVER
    part.turned((x, y + 0.012, z), OUT, [(0, 0.034), (0.028, 0.034), (0.032, 0.030)], "Worn edge", 20)
    part.turned((x, y - 0.018, z), OUT, [(0, 0.016), (0.014, 0.016)], "Screw steel", 6)
    # The toe over the rim and the arm hanging from the hub.
    part.loft([[Vector((x + dx, yy, z + dz)) for dz, yy in ((-h, y - 0.006), (h, y - 0.006), (h, y - 0.018), (-h, y - 0.018))]
               for dx, h in ((0, 0.026), (-0.060, 0.022), (-0.086, 0.014))], "Worn edge")
    part.tube([(x, y - 0.006, z), (x, y - 0.014, z - 0.060), (x, y - 0.034, z - 0.140), (x, y - 0.040, z - 0.250)], 0.0125, "Worn edge", 12)
    part.turned((x, y - 0.040, z - 0.235), (0, 0, -1),
                [(0, 0.014), (0.006, 0.020), (0.030, 0.0235), (0.075, 0.0225), (0.098, 0.018), (0.106, 0.008)], "Bakelite", 18)
    return part.build()


def needle():
    """Points straight up at mid scale."""
    pivot = (GAUGE, STRIP - 0.016, ROW)
    part = Part("Needle", pivot)
    part.loft([[Vector((GAUGE + dx, STRIP - d, ROW + dz)) for dx, dz in ((-0.0026, -0.014), (0.0026, -0.014), (0.0009, 0.042), (-0.0009, 0.042))]
               for d in (0.0150, 0.0165)], "Pilot lens")
    part.turned((GAUGE, STRIP - 0.010, ROW), OUT, [(0, 0.0065), (0.009, 0.0065), (0.011, 0.004)], "Screw steel", 14)
    return part.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
housing()
hatch()
lever()
needle()
pilot_lens(LAMP, ROW, STRIP, 2.0)
save("delivery_port")
