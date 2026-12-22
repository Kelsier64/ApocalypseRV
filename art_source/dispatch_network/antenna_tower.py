"""Roof antenna tower of a relay station: tapered lattice, a ring of wartime horns, two drum dishes and three red lamps.

The origin is on the roof deck, on the tower's axis. The ladder and the plant cabinet are on +X, one dish looks to -Y.
"""

import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import Part, louvres, save  # noqa: E402

UP = Vector((0, 0, 1))
FOOT, HEAD = 0.40, 17.0  # Lattice bottom and top.
LEVELS = [0.40, 2.75, 4.95, 7.0, 8.9, 10.65, 12.3, 13.85, 15.3, 16.4, 17.0]
DECK, DECK_HALF = 8.98, 1.75
HORNS = 7.75
DISHES = 14.55
LAMPS = {"LampTop": 23.60, "LampMiddle": 17.90, "LampLower": 12.20}  # Evenly spaced, one over the other.


def half(z):
    """Half width of the lattice."""
    return 1.35 + (0.52 - 1.35) * (z - FOOT) / (HEAD - FOOT)


def corner(index, z):
    sx, sy = ((1, 1), (-1, 1), (-1, -1), (1, -1))[index % 4]
    return Vector((sx * half(z), sy * half(z), z))


def box(part, center, size, name):
    x, y, z = center
    a, b, c = (s / 2 for s in size)
    part.loft([[Vector((x + i * a, y + j * b, z + k * c)) for i, j in ((1, 1), (-1, 1), (-1, -1), (1, -1))] for k in (-1, 1)], name)


def angle(part, a, b, size, out, name="Network steel", thick=0.016):
    """Angle iron from a to b with its heel toward `out`."""
    a, b, out = Vector(a), Vector(b), Vector(out)
    along = (b - a).normalized()
    u = (out - along * out.dot(along)).normalized()
    v = along.cross(u)
    u, v = (u + v) / math.sqrt(2), (u - v) / math.sqrt(2)
    profile = [(0, 0), (-size, 0), (-size, -thick), (-thick, -thick), (-thick, -size), (0, -size)]
    part.loft([[end + u * i + v * j for i, j in profile] for end in (a, b)], name)


def lattice():
    part = Part("Lattice")
    for i in range(4):
        foot = corner(i, FOOT)
        box(part, (foot.x, foot.y, 0.13), (0.78, 0.78, 0.26), "Plinth")
        box(part, (foot.x, foot.y, 0.275), (0.46, 0.46, 0.034), "Worn edge")
        box(part, (foot.x, foot.y, 0.35), (0.20, 0.20, 0.13), "Network steel")
        for sx in (-1, 1):
            for sy in (-1, 1):
                part.turned((foot.x + sx * 0.17, foot.y + sy * 0.17, 0.285), UP, [(0, 0.032), (0.05, 0.032)], "Screw steel", 6)
        out = Vector((foot.x, foot.y, 0)).normalized()
        angle(part, corner(i, FOOT - 0.02), corner(i, HEAD), 0.17, out, thick=0.026)
        for low, high in zip(LEVELS, LEVELS[1:]):
            face = (corner(i, low) + corner(i + 1, low)) / 2
            face = Vector((face.x, face.y, 0)).normalized()
            inset = face * -0.035
            size = 0.085 if low < 8 else 0.07
            angle(part, corner(i, low) + inset, corner(i + 1, high) + inset, size, face)
            angle(part, corner(i + 1, low) + inset * 2, corner(i, high) + inset * 2, size, face)
            angle(part, corner(i, high) + inset * 0.5, corner(i + 1, high) + inset * 0.5, size, face)
            # Gusset where the braces meet the leg.
            for at, toward in ((corner(i, high), 1), (corner(i + 1, high), -1)):
                along = (corner(i + 1, high) - corner(i, high)).normalized() * toward
                box_center = at + along * 0.13 - face * 0.012
                spread = along * 0.13
                part.loft([[box_center + spread + UP * 0.11 + face * d, box_center - spread + UP * 0.16 + face * d,
                            box_center - spread - UP * 0.16 + face * d, box_center + spread - UP * 0.11 + face * d] for d in (0, 0.012)], "Worn edge")
    # Head plate and the mast's stub.
    box(part, (0, 0, HEAD + 0.02), (1.20, 1.20, 0.05), "Worn edge")
    part.turned((0, 0, HEAD), UP, [(0.04, 0.24), (0.10, 0.24), (0.11, 0.14), (0.50, 0.13)], ["Worn edge", "Dark fitting", "Network steel"], 14)
    # Lamp crossbeams under the lower lamp.
    for direction in (Vector((1, 0, 0)), Vector((0, 1, 0))):
        reach = direction * (half(11.75) - 0.02)
        angle(part, -reach + UP * 11.80, reach + UP * 11.80, 0.09, UP)
    return part.build()


def deck():
    """Service platform over the horns, with the ladder that reaches it and goes on to the head."""
    part = Part("Platform")
    inner = half(DECK) + 0.06
    wide = DECK_HALF - inner
    for sign in (-1, 1):
        box(part, (0, sign * (inner + wide / 2), DECK), (2 * DECK_HALF, wide, 0.035), "Network steel")
        box(part, (sign * (inner + wide / 2), 0, DECK), (wide, 2 * inner, 0.035), "Network steel")
        for x, y, sx, sy in ((0, sign * DECK_HALF, 2 * DECK_HALF + 0.05, 0.05), (sign * DECK_HALF, 0, 0.05, 2 * DECK_HALF - 0.05)):
            box(part, (x, y, DECK - 0.04), (sx, sy, 0.17), "Worn edge")
    for i, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        edge = Vector((sx * DECK_HALF, sy * DECK_HALF, DECK))
        angle(part, corner(i, 7.35), edge + Vector((-sx * 0.05, -sy * 0.05, -0.08)), 0.09, -UP)
        nxt = Vector((-sy * DECK_HALF, sx * DECK_HALF, DECK))
        for step in range(3):
            post = edge.lerp(nxt, step / 3)
            part.tube([post, post + UP * 1.05], 0.024, "Worn edge", 6)
        # A rail left bent where something struck it.
        for height in (0.55, 1.05):
            middle = edge.lerp(nxt, 0.5) + UP * height
            if i == 2:
                middle += Vector((0, -0.16, -0.12)) if height > 1 else Vector((0, -0.07, -0.03))
            part.tube([edge + UP * height, middle, nxt + UP * height], 0.022, "Worn edge", 6)
    # Ladder on the +X face, following the taper.
    def rail(z, side):
        return Vector((half(z) + 0.17, side * 0.21, z))
    for side in (-1, 1):
        part.tube([rail(z, side) for z in (0.02, 4.0, 8.9, HEAD + 0.6)], 0.024, "Worn edge", 6)
    count = 46
    for i in range(count):
        z = 0.35 + i * (HEAD - 0.35) / (count - 1)
        part.tube([rail(z, -1), rail(z, 1)], 0.014, "Worn edge", 5)
    for z in LEVELS[1:-1]:
        for side in (-1, 1):
            part.tube([rail(z, side), Vector((half(z) - 0.02, side * 0.21, z))], 0.016, "Dark fitting", 5)
    return part.build()


def horns():
    part = Part("Horns")
    bell = [(-0.62, 0.155), (-0.60, 0.17), (-0.32, 0.17), (-0.30, 0.10), (-0.02, 0.105), (0.22, 0.155), (0.42, 0.25), (0.58, 0.39), (0.68, 0.545),
            (0.70, 0.575), (0.715, 0.575), (0.715, 0.55), (0.60, 0.37), (0.42, 0.215), (0.20, 0.12), (0.0, 0.07)]
    bell = [(travel * 1.3, radius * 1.3) for travel, radius in bell]
    finishes = ["Dark fitting"] * 3 + ["Worn edge"] + ["Network steel"] * 4 + ["Worn edge"] * 3 + ["Network steel", "Dark fitting", "Dark fitting", "Dark fitting"]
    for turn in range(4):
        spin = Matrix.Rotation(math.pi / 2 * turn, 3, "Z")
        for side in (-1, 1):
            # No two crews aimed them quite alike.
            stray = Matrix.Rotation(math.radians(((turn * 5 + side * 3) % 7 - 3) * 1.1), 3, "Z")
            axis = spin @ stray @ Vector((0, -math.cos(math.radians(9)), -math.sin(math.radians(9))))
            at = spin @ Vector((side * 0.80, -2.02, HORNS))
            part.turned(at, axis, bell, finishes, 22)
            part.turned(at, axis, [(0.13, 0.06), (0.44, 0.11), (0.61, 0.17), (0.63, 0.155)], "Dark fitting", 14)
            # Yoke down to the ring beam.
            for arm in (-1, 1):
                offset = spin @ Vector((arm * 0.20, 0, 0))
                part.tube([at + offset + axis * -0.2, at + offset * 1.25 + axis * -0.2 - UP * 0.12, at + offset * 0.7 + axis * -0.17 - UP * 0.47], 0.022, "Worn edge", 6)
        reach = 1.84
        beam = HORNS - 0.50
        a, b = spin @ Vector((-reach, -reach, beam)), spin @ Vector((reach, -reach, beam))
        angle(part, a, b, 0.11, spin @ Vector((0, -1, 0)), "Network steel", 0.02)
        for side in (-1, 1):
            root = spin @ Vector((side * half(beam), -half(beam), beam - 0.02))
            angle(part, root, spin @ Vector((side * half(beam), -reach, beam - 0.02)), 0.08, UP)
            angle(part, spin @ Vector((side * half(6.6), -half(6.6), 6.55)), spin @ Vector((side * half(beam), -reach + 0.08, beam - 0.05)), 0.065, -UP)
    return part.build()


def antennas():
    part = Part("Antennas")
    profile = [(0.0, 0.22), (0.10, 0.52), (0.20, 0.78), (0.30, 0.94), (0.80, 0.95), (0.82, 0.985), (0.86, 0.985), (0.875, 0.95), (0.93, 0.62), (0.955, 0.02)]
    finishes = ["Network steel"] * 4 + ["Worn edge"] * 3 + ["Radome"] * 2
    for direction, z in ((Vector((0, -1, 0)), DISHES), (Vector((-0.96, 0.28, 0)), DISHES - 0.75)):
        direction = direction.normalized()
        out = half(z) + 0.18
        part.turned(direction * out + UP * z, direction, profile, finishes, 28)
        across = direction.cross(UP)
        for dz in (-0.34, 0.34):
            for side in (-1, 1):
                part.tube([direction * (out + 0.12) + across * side * 0.30 + UP * (z + dz), direction * (half(z) - 0.08) + across * side * 0.42 + UP * (z + dz)], 0.035, "Worn edge", 6)
        part.tube([direction * (out + 0.03) + UP * z, direction * (half(z) * 0.2) + UP * z], 0.07, "Dark fitting", 8)
    # Mast.
    part.turned((0, 0, HEAD + 0.40), UP, [(0, 0.105), (3.0, 0.10), (3.02, 0.082), (5.55, 0.078), (5.75, 0.078)], "Network steel", 12)
    # Folded dipoles up one side of the mast.
    for z, turn in ((19.15, 0.3), (20.45, 0.3), (21.75, 0.3)):
        out = Vector((math.cos(turn), math.sin(turn), 0))
        base = UP * z
        part.tube([base, base + out * 0.52], 0.026, "Worn edge", 6)
        loop = []
        for k in range(12):
            a = math.tau * k / 12
            loop.append(base + out * (0.52 + 0.07 * math.cos(a)) + UP * (0.48 if math.sin(a) >= 0 else -0.48) + UP * 0.07 * math.sin(a))
        rings = []
        for k, p in enumerate(loop):
            along = (loop[(k + 1) % 12] - loop[k - 1]).normalized()
            side = out.cross(UP)
            up = along.cross(side)
            rings.append([p + 0.017 * (side * math.cos(math.tau * j / 6) + up * math.sin(math.tau * j / 6)) for j in range(6)])
        part.loft(rings, "Worn edge", closed=True)
    # Whips: three on the head, two on the platform rail, one of them bent.
    for x, y, z, tall, lean in ((0.52, 0.52, HEAD, 3.9, 0.10), (-0.52, 0.52, HEAD, 3.1, 0.06), (-0.52, -0.52, HEAD, 4.4, 0.12),
                                (-DECK_HALF, -DECK_HALF, DECK, 3.6, 0.05), (DECK_HALF, DECK_HALF, DECK, 3.0, 0.9)):
        out = Vector((x, y, 0)).normalized()
        base = Vector((x, y, z)) + out * 0.05
        part.turned(base, UP, [(0, 0.05), (0.32, 0.045), (0.34, 0.02)], ["Radome", "Dark fitting"], 8)
        path = [base + UP * (0.30 + (tall - 0.30) * t) + out * lean * t ** 2.4 for t in (0, 0.3, 0.55, 0.75, 0.9, 1.0)]
        part.tube(path, 0.017, "Worn edge", 5)
    # Lightning rod beside the top lamp.
    part.tube([(0.02, 0.10, 22.7), (0.02, 0.36, 22.95), (0.02, 0.36, 24.6)], 0.016, "Screw steel", 5)
    # Feeders from the dishes and the horns down one leg into the cabinet.
    for k, top in enumerate((DISHES - 0.4, DISHES - 1.2, HORNS - 0.5, 11.9)):
        path = [Vector((half(z) - 0.16, half(z) - 0.14 - k * 0.075, z)) for z in (top, (top + 1.6) / 2, 1.6)]
        path += [Vector((1.30, 0.95 - k * 0.075, 1.30)), Vector((1.95, 0.92 - k * 0.075, 1.22))]
        part.tube(path, 0.028, "Cable rubber", 6)
    return part.build()


def cabinet():
    """Weatherproof transmitter cabinet at the foot of the ladder side."""
    part = Part("Cabinet")
    box(part, (2.25, 0.80, 0.09), (0.86, 1.06, 0.18), "Plinth")
    x, y = 2.25, 0.80
    part.slab(x, 0.82, 0.70, 1.28, 0.03, y + 0.44, y - 0.44, "Network steel", "Worn edge", 0.012)
    box(part, (x, y, 1.50), (0.84, 1.02, 0.07), "Worn edge")
    louvres(part, x, 1.18, 0.46, 5, y - 0.44, 3.2)
    part.turned((x + 0.25, y - 0.43, 0.80), (0, -1, 0), [(0, 0.035), (0.05, 0.035), (0.06, 0.02)], "Dark fitting", 10)
    return part.build()


def lamp(name, z):
    """Ribbed red drum lens. The middle one wraps the mast."""
    part = Part(name, (0, 0, z))
    rings = [(-0.27, 0.225)]
    for k in range(5):
        base = -0.25 + k * 0.10
        rings += [(base, 0.245), (base + 0.05, 0.275)]
    rings += [(0.25, 0.245), (0.27, 0.225)]
    part.turned((0, 0, z), UP, rings, "Warning lens", 20)
    return part.build(smooth=20)


def lamp_mounts():
    part = Part("LampMounts")
    for name, z in LAMPS.items():
        if name == "LampLower":
            part.turned((0, 0, 11.70), UP, [(0, 0.06), (z - 0.33 - 11.70, 0.06)], "Network steel", 10)
        part.turned((0, 0, z), UP, [(-0.36, 0.11), (-0.345, 0.30), (-0.275, 0.30), (-0.265, 0.20)], ["Dark fitting", "Worn edge", "Dark fitting"], 20)
        part.turned((0, 0, z), UP, [(0.265, 0.20), (0.275, 0.30), (0.30, 0.30), (0.40, 0.12), (0.42, 0.10)], ["Dark fitting", "Worn edge", "Network steel", "Network steel"], 20)
        for k in range(6):
            a = math.tau * k / 6
            spot = Vector((0.292 * math.cos(a), 0.292 * math.sin(a), z))
            part.tube([spot - UP * 0.285, spot + UP * 0.285], 0.011, "Worn edge", 5)
    return part.build()


Part.scale = 1.3  # Drawn 24 m tall; a tower on an 81 m building needs more to read from the road.
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete()
for build in (lattice, deck, horns, antennas, cabinet, lamp_mounts):
    build()
for lamp_name, lamp_height in LAMPS.items():
    lamp(lamp_name, lamp_height)
save("antenna_tower")
