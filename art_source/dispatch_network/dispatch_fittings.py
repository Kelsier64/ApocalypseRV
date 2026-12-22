"""Loose fittings of the dispatch room: the operator's chair, the shaded lamp over the dais and the rail of mask hooks.

Each node has its own origin: the chair on the floor, the lamp at its bulb, the rail on the wall at hook height.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import OUT, Part, rect, save  # noqa: E402

HOOKS, HOOK_PITCH = 9, 0.28


def bow(points, radius, steps=5):
    """Path with rounded corners."""
    points = [Vector(p) for p in points]
    path = [points[0]]
    for before, corner, after in zip(points, points[1:], points[2:]):
        a, b = corner + (before - corner).normalized() * radius, corner + (after - corner).normalized() * radius
        path += [a.lerp(corner, t).lerp(corner.lerp(b, t), t) for t in (i / steps for i in range(steps + 1))]
    return path + [points[-1]]


def chair():
    """Bent steel tube with a pressed plywood seat. It faces -Y."""
    part = Part("Chair")
    for sx in (-1, 1):
        x = sx * 0.190
        part.tube(bow([(x, -0.215, 0.012), (x, -0.185, 0.440), (x, 0.200, 0.425)], 0.05), 0.0125, "Worn edge", 8)
        part.tube(bow([(x, 0.255, 0.012), (x, 0.185, 0.440), (x * 0.96, 0.265, 0.840)], 0.10), 0.0125, "Worn edge", 8)
        for y in (-0.215, 0.255):
            part.turned((x, y, 0.0), (0, 0, 1), [(0, 0.017), (0.030, 0.017), (0.034, 0.013)], "Cable rubber", 10)
    for y, z in ((-0.200, 0.190), (0.226, 0.190)):
        part.tube([(-0.190, y, z), (0.190, y, z)], 0.008, "Worn edge", 8)

    def seat(z, cut):
        ring = rect(0, 0, 0.420 - cut, 0.410 - cut, 0.055, 0, 4)
        return [Vector((p.x, p.z - 0.010, z - 0.010 * math.cos(p.x * 7.4) * math.cos(p.z * 5.0))) for p in ring]
    part.loft([seat(0.450, 0.006), seat(0.454, 0.0), seat(0.464, 0.0), seat(0.468, 0.006)], "Bakelite")

    def back(y, cut):
        ring = rect(0, 0.735, 0.390 - cut, 0.190 - cut, 0.045, 0, 4)
        return [Vector((p.x, y + (p.z - 0.735) * 0.20 + 0.030 * math.cos(p.x * 6.5) - 0.012, p.z)) for p in ring]
    part.loft([back(0.232, 0.006), back(0.228, 0.0), back(0.220, 0.0), back(0.216, 0.006)], "Bakelite")
    for sx in (-1, 1):
        for z in (0.690, 0.780):
            part.turned((sx * 0.165, 0.226 + (z - 0.735) * 0.2, z), OUT, [(0, 0.008), (0.006, 0.008), (0.008, 0.004)], "Screw steel", 8)
    return part.build()


def lamp():
    """Enamelled factory shade on a rod. The bulb is at the origin."""
    part = Part("LampShade")
    part.turned((0, 0, 0.215), (0, 0, -1),
                [(0, 0.030), (0.050, 0.032), (0.056, 0.060), (0.110, 0.120), (0.190, 0.225), (0.232, 0.250), (0.236, 0.250),
                 (0.232, 0.244), (0.190, 0.217), (0.112, 0.112), (0.070, 0.045), (0.070, 0.004)],
                ["Dark fitting"] * 2 + ["Network steel"] * 3 + ["Worn edge"] * 2 + ["Shade lining"] * 3 + ["Dark fitting"], 28, (True, True))
    part.turned((0, 0, 0.150), (0, 0, -1), [(0, 0.022), (0.075, 0.022), (0.085, 0.017)], "Bakelite", 14)
    part.turned((0, 0, 0.210), (0, 0, 1), [(0, 0.008), (0.265, 0.008)], "Worn edge", 8)
    part.turned((0, 0, 0.480), (0, 0, -1), [(0, 0.055), (0.010, 0.055), (0.035, 0.020)], "Dark fitting", 16)
    part.build()
    bulb = Part("LampBulb")
    bulb.turned((0, 0, 0.068), (0, 0, -1), [(0, 0.014), (0.022, 0.020), (0.045, 0.031), (0.068, 0.034), (0.088, 0.027), (0.100, 0.010)], "Bulb", 14)
    bulb.build()


def rail():
    part = Part("MaskRail")
    length = HOOKS * HOOK_PITCH + 0.04
    part.slab(0, 0, length, 0.095, 0.006, 0.0, -0.022, "Network steel", "Worn edge", 0.003)
    for sx in (-1, 0, 1):
        part.screw((sx * (length / 2 - 0.045 if sx else 0.14), -0.022, 0.028), OUT, 0.008)
    for i in range(HOOKS):
        x = (i - (HOOKS - 1) / 2) * HOOK_PITCH
        part.slab(x, -0.004, 0.030, 0.062, 0.006, -0.021, -0.026, "Worn edge", bevel=0.001)
        part.tube(bow([(x, -0.024, 0.0), (x, -0.095, -0.016), (x, -0.108, 0.034)], 0.02), 0.0055, "Worn edge", 8)
    return part.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
chair()
lamp()
rail()
save("dispatch_fittings")
