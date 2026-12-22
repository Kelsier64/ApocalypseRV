"""Emergency beacon: clockwork code wheel, caged lamp and two dry cells, hung in a corner of every dispatch room.

The origin is on the wall at the middle of the case. The aerial climbs from it to the ceiling beam.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import OUT, Part, circle, louvres, maker_plate, save  # noqa: E402

UP = (0, 0, 1)
PLATE = -0.008  # Front of the back plate.
FACE = -0.150  # Front of the lid.
DIAL = Vector((0, FACE, 0.055))
STEPS, BLANK = 12, 6  # Wheel positions, and the one without a notch.
WHEEL = 0.058
LAMP = Vector((0, -0.080, 0.222))
CELLS = (-0.045, 0.045)
AERIAL_TOP = 1.90


def torus(part, center, axis, radius, wire, name, steps=28, sides=8):
    center, axis = Vector(center), Vector(axis).normalized()
    rings = []
    for spoke in circle((0, 0, 0), axis, 1.0, steps):
        rings.append([center + spoke * (radius + wire * math.cos(math.tau * k / sides)) + axis * wire * math.sin(math.tau * k / sides)
                      for k in range(sides)])
    part.loft(rings, name, closed=True)


def bend(points, radius, steps=5):
    points = [Vector(p) for p in points]
    path = [points[0]]
    for before, corner, after in zip(points, points[1:], points[2:]):
        a, b = corner + (before - corner).normalized() * radius, corner + (after - corner).normalized() * radius
        path += [a.lerp(corner, t).lerp(corner.lerp(b, t), t) for t in (i / steps for i in range(steps + 1))]
    return path + [points[-1]]


def case():
    part = Part("Case")
    part.slab(0, -0.110, 0.330, 0.660, 0.012, 0, PLATE, "Network steel", "Worn edge")
    for x in (-0.148, 0.148):
        for z in (0.202, -0.422):
            part.screw((x, PLATE, z), OUT, 0.0075)
    part.slab(0, 0, 0.270, 0.390, 0.012, PLATE + 0.001, -0.128, "Network steel", "Worn edge", 0.004)
    # The lid overlaps the tub on a rubber gasket.
    part.slab(0, 0, 0.262, 0.382, 0.010, -0.127, -0.133, "Cable rubber", bevel=0.001)
    part.slab(0, 0, 0.282, 0.402, 0.014, -0.132, FACE, "Network steel", "Worn edge", 0.004)
    for z in (-0.130, 0.130):
        part.turned((-0.146, -0.134, z - 0.030), UP, [(0, 0.0075), (0.060, 0.0075)], "Worn edge", 12)
        part.turned((-0.146, -0.134, z - 0.034), UP, [(0, 0.004), (0.068, 0.004)], "Screw steel", 8)
        # Swing bolts on the opening side.
        part.slab(0.148, z, 0.018, 0.026, 0.003, -0.108, FACE - 0.004, "Dark fitting", "Worn edge")
        part.turned((0.148, FACE - 0.003, z), OUT, [(0, 0.0105), (0.010, 0.0105), (0.013, 0.007)], "Screw steel", 6)

    # Porthole over the wheel.
    part.turned(DIAL + Vector((0, 0.001, 0)), OUT,
                [(0, 0.100), (0.006, 0.100), (0.008, 0.097), (0.008, 0.092), (0.026, 0.090), (0.029, 0.087), (0.029, 0.080),
                 (0.026, 0.078), (0.0015, 0.078), (0.0015, 0.002)],
                ["Network steel", "Worn edge", "Network steel", "Network steel", "Worn edge", "Worn edge", "Worn edge", "Dark fitting", "Dark fitting"], 40)
    for i in range(6):
        angle = math.tau * (i + 0.5) / 6
        part.screw(DIAL + Vector((0.0955 * math.cos(angle), -0.007, 0.0955 * math.sin(angle))), OUT, 0.0032)
    # Lower lid: louvres over the clockwork, a blank plate and the winding key.
    louvres(part, -0.050, -0.082, 0.110, 3, FACE, 0.9)
    maker_plate(part, -0.050, -0.158, FACE, 0.95)
    key = Vector((0.075, FACE, -0.115))
    part.turned(key + Vector((0, 0.001, 0)), OUT, [(0, 0.022), (0.003, 0.022), (0.004, 0.020), (0.004, 0.010), (0.016, 0.009)],
                ["Dark fitting", "Worn edge", "Dark fitting", "Brass"], 20)
    part.turned(key, OUT, [(0.010, 0.0048), (0.036, 0.0048)], "Brass", 12)
    for side in (-1, 1):
        wing = Vector((math.cos(0.5), 0, math.sin(0.5))) * side
        torus(part, key + wing * 0.0165 + Vector((0, -0.033, 0)), OUT, 0.0125, 0.0032, "Brass", 20, 8)

    # Lamp base and its cage.
    foot = Vector((LAMP.x, LAMP.y, 0.193))
    part.turned(foot, UP, [(0, 0.058), (0.007, 0.058), (0.010, 0.055), (0.010, 0.038), (0.027, 0.036), (0.029, 0.033), (0.029, 0.012)],
                ["Network steel", "Worn edge", "Network steel", "Dark fitting", "Worn edge", "Dark fitting"], 28)
    for x, y in ((1, 0), (0, 1)):
        reach = Vector((x, y, 0)) * 0.048
        part.tube(bend([foot - reach + Vector((0, 0, 0.006)), foot - reach + Vector((0, 0, 0.122)), foot + reach + Vector((0, 0, 0.122)),
                        foot + reach + Vector((0, 0, 0.006))], 0.034, 7), 0.0023, "Worn edge", 8)
    for height in (0.044, 0.080):
        torus(part, foot + Vector((0, 0, height)), UP, 0.048, 0.0021, "Worn edge")

    # Aerial gland on the case top.
    part.turned((0.098, -0.060, 0.192), UP, [(0, 0.017), (0.010, 0.017), (0.012, 0.012), (0.026, 0.011), (0.028, 0.007)],
                ["Dark fitting", "Dark fitting", "Shade lining", "Shade lining"], 16)

    # Two dry cells on a shelf, strapped to the plate.
    part.slab(0, -0.4255, 0.200, 0.009, 0.002, PLATE + 0.001, -0.122, "Network steel", "Worn edge")
    part.slab(0, -0.414, 0.200, 0.020, 0.002, -0.1185, -0.122, "Network steel", "Worn edge", 0.001)
    for x in CELLS:
        base = Vector((x, -0.066, -0.4215))
        part.turned(base, UP, [(0, 0.032), (0.002, 0.034), (0.010, 0.034), (0.011, 0.0335), (0.148, 0.0335), (0.149, 0.034), (0.156, 0.034),
                               (0.158, 0.032), (0.155, 0.030), (0.155, 0.002)],
                    ["Screw steel"] * 3 + ["Cell jacket"] + ["Screw steel"] * 3 + ["Cable rubber"] * 2, 28)
        for at in ((x, -0.066), (x, -0.090)):
            part.turned((*at, -0.2675), UP, [(0, 0.0065), (0.004, 0.0065), (0.005, 0.0032), (0.018, 0.0032)], "Brass", 10)
            part.turned((*at, -0.2585), UP, [(0, 0.0058), (0.005, 0.0058)], "Brass", 6)
    band = []
    for grow, z in ((0.0345, -0.352), (0.0365, -0.352), (0.0365, -0.334), (0.0345, -0.334)):
        ring = [Vector((0.045 + grow, PLATE + 0.002, z))]
        ring += [Vector((0.045 + grow * math.cos(a), -0.066 - grow * math.sin(a), z)) for a in (math.pi / 2 * i / 8 for i in range(9))]
        ring += [Vector((-0.045 - grow * math.sin(a), -0.066 - grow * math.cos(a), z)) for a in (math.pi / 2 * i / 8 for i in range(9))]
        ring += [Vector((-0.045 - grow, PLATE + 0.002, z))]
        band.append(ring)
    # An open strip: its ends are buried in the plate.
    count = len(band[0])
    part.add([p for ring in band for p in ring],
             [[a * count + i, a * count + i + 1, (a + 1) % 4 * count + i + 1, (a + 1) % 4 * count + i] for a in range(4) for i in range(count - 1)]
             + [[0, count, 2 * count, 3 * count], [count - 1, 2 * count - 1, 3 * count - 1, 4 * count - 1]], "Worn edge")
    # Leads: one from each end of the pair into the case, one across.
    for x in (-0.070, 0.070):
        part.turned((x, -0.076, -0.194), (0, 0, -1), [(0, 0.011), (0.008, 0.011), (0.014, 0.0075)], "Dark fitting", 14)
    part.tube(bend([(-0.045, -0.090, -0.2545), (-0.062, -0.096, -0.246), (-0.070, -0.076, -0.226), (-0.070, -0.076, -0.200)], 0.008), 0.0032, "Cable rubber", 8)
    part.tube(bend([(0.045, -0.066, -0.2545), (0.062, -0.066, -0.246), (0.070, -0.076, -0.226), (0.070, -0.076, -0.200)], 0.008), 0.0032, "Cable rubber", 8)
    part.tube(bend([(-0.045, -0.066, -0.2545), (-0.020, -0.070, -0.236), (0.018, -0.086, -0.236), (0.045, -0.090, -0.2545)], 0.012), 0.0032, "Cable rubber", 8)
    return part.build()


def wheel():
    """Turns about its own axis, one position a tick. Position 0 is on top, the blank is opposite."""
    pivot = DIAL + Vector((0, -0.009, 0))
    part = Part("Wheel", pivot)
    outline = []
    for i in range(STEPS):
        middle = math.pi / 2 - math.tau * i / STEPS
        half = math.radians(5.5)
        for offset, radius in (((15 - 0.01) / 57.2958, WHEEL), (half + 0.03, WHEEL), (half, WHEEL - 0.011), (-half, WHEEL - 0.011),
                               (-half - 0.03, WHEEL)):
            if i == BLANK:
                radius = WHEEL
            outline.append((radius * math.cos(middle + offset), radius * math.sin(middle + offset)))
    # The rim stands proud of a dished web.
    def ring(scale, y):
        return [pivot + Vector((u * scale, y, v * scale)) for u, v in outline]

    def round_ring(radius, y):
        return [pivot + Vector((radius * u / math.hypot(u, v), y, radius * v / math.hypot(u, v))) for u, v in outline]
    part.loft([round_ring(0.004, 0.003), ring(0.97, 0.003), ring(1, 0.002), ring(1, -0.002), ring(0.97, -0.003), round_ring(0.040, -0.003),
               round_ring(0.037, -0.0008), round_ring(0.015, -0.0008), round_ring(0.013, -0.005), round_ring(0.006, -0.006)],
              ["Brass"] * 4 + ["Brass", "Worn edge", "Dark fitting", "Brass", "Brass"])
    for i in range(3):
        angle = math.tau * i / 3 + 0.4
        part.turned(pivot + Vector((0.026 * math.cos(angle), 0.0, 0.026 * math.sin(angle))), OUT, [(0, 0.0075), (0.0022, 0.0075), (0.0028, 0.0066)], "Brass", 14)
    part.turned(pivot + Vector((0, 0.008, 0)), OUT, [(0, 0.0045), (0.016, 0.0045), (0.0165, 0.0035)], "Screw steel", 12)
    return part.build()


def contact():
    """The finger that rides the rim and drops into each notch. It swings about its post."""
    pivot = DIAL + Vector((0.048, -0.009, 0.050))
    part = Part("Contact", pivot)
    part.turned(pivot + Vector((0, 0.009, 0)), OUT, [(0, 0.0055), (0.014, 0.0055), (0.015, 0.004)], "Screw steel", 12)
    tip = DIAL + Vector((0, -0.009, WHEEL + 0.0055))
    along = (tip - pivot).normalized()
    across = Vector((-along.z, 0, along.x)) * 0.0022
    blade = [pivot + across, tip + across, tip - across, pivot - across]
    part.loft([[p + Vector((0, y, 0)) for p in blade] for y in (0.0022, -0.0022)], "Brass")
    part.loft([[tip + Vector((a * 0.0032, y, b)) for a, y in ((-1, -0.0026), (1, -0.0026), (1, 0.0026), (-1, 0.0026))] for b in (0.003, -0.0052)], "Screw steel")
    return part.build()


def window():
    part = Part("Window")
    steps = 40
    rings = [(0.0795, 0.024), (0.060, 0.0262), (0.035, 0.0275), (0.012, 0.028)]
    points = [p for radius, out in rings for p in circle(DIAL + Vector((0, -out, 0)), OUT, radius, steps)]
    faces = [[a * steps + i, a * steps + (i + 1) % steps, (a + 1) * steps + (i + 1) % steps, (a + 1) * steps + i]
             for a in range(len(rings) - 1) for i in range(steps)] + [[3 * steps + i for i in range(steps)]]
    part.add(points, faces, "Tube glass")
    built = part.build()
    if built.data.polygons[-1].normal.y > 0:
        built.data.flip_normals()
    return built


def lamp():
    """Fluted glass over the bulb."""
    part = Part("Lamp", LAMP)
    rings = []
    for height, radius in ((-0.004, 0.030), (0.006, 0.031), (0.046, 0.030), (0.060, 0.025), (0.069, 0.014), (0.072, 0.004)):
        rings.append([LAMP + Vector((r * math.cos(a), r * math.sin(a), height)) for a, r in
                      ((math.tau * i / 32, radius * (1.0 if i % 2 else 0.94)) for i in range(32))])
    part.loft(rings, "Pilot lens")
    return part.build(smooth=20)


def aerial():
    """Bare wire on porcelain standoffs, up the wall and into the beam."""
    part = Part("Aerial")
    x = 0.098
    part.tube(bend([(x, -0.060, 0.214), (x, -0.060, 0.262), (x, -0.030, 0.330), (x, -0.030, AERIAL_TOP)], 0.022), 0.0042, "Cable rubber", 8)
    for z in (0.42, 0.96, 1.50):
        part.turned((x, 0, z), OUT, [(0, 0.017), (0.004, 0.017), (0.005, 0.011), (0.015, 0.010), (0.017, 0.014), (0.023, 0.014), (0.025, 0.010),
                                     (0.032, 0.010), (0.036, 0.013), (0.041, 0.012)],
                    ["Dark fitting", "Dark fitting"] + ["Shade lining"] * 7, 16)
    return part.build()


bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
for build in (case, wheel, contact, window, lamp, aerial):
    build()
save("beacon_box")
