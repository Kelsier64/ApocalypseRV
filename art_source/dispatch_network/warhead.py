"""Build the supervisor's stubby war-stock rocket and the ground it breaks.

warhead.glb stands nose down with the tip at the origin. strike_debris.glb holds loose pieces, each
with its own origin under its resting pose; the game scatters copies of them around a crater.
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import Part, save

UP = Vector((0, 0, 1))
RADIUS = 0.25


def around(angle, radius, z):
    return Vector((radius * math.cos(angle), radius * math.sin(angle), z))


def clear():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()


def patch(part, start, end, low, high, inner, outer, name, steps=6):
    """A plate that follows the round casing."""
    part.loft([[around(start + (end - start) * i / steps, r, z)
                for r, z in ((inner, low), (outer, low + 0.004), (outer, high - 0.004), (inner, high))]
               for i in range(steps + 1)], name)


def casing():
    part = Part("Casing")
    # Fuze cap, blunt nose, straight body and boat tail in one turned skin.
    part.turned((0, 0, 0), UP, [(0, 0.040), (0.012, 0.052), (0.075, 0.060), (0.085, 0.083), (0.110, 0.088)], "Brass", 24)
    part.turned((0, 0, 0), UP, [
        (0.105, 0.096), (0.118, 0.112), (0.150, 0.150), (0.200, 0.186), (0.270, 0.216), (0.360, 0.237), (0.470, 0.248), (0.560, RADIUS),
        (0.566, 0.243), (0.576, 0.243), (0.582, RADIUS), (1.120, RADIUS),
        (1.126, 0.243), (1.136, 0.243), (1.142, RADIUS), (1.545, RADIUS), (1.625, RADIUS), (1.690, RADIUS), (1.760, 0.244), (1.900, 0.216), (2.060, 0.176), (2.110, 0.158)],
        ["Worn edge"] + ["Network steel"] * 6 + ["Dark fitting"] * 3 + ["Network steel"]
        + ["Dark fitting"] * 3 + ["Network steel", "Band paint"] + ["Network steel"] * 5, 36)
    # Venturi, open at the back.
    part.turned((0, 0, 0), UP, [(2.090, 0.150), (2.120, 0.142), (2.200, 0.150), (2.390, 0.198), (2.400, 0.198), (2.400, 0.182),
                                (2.210, 0.130), (2.110, 0.080)],
                ["Dark fitting", "Worn edge", "Network steel", "Torn steel", "Torn steel", "Dark fitting", "Dark fitting"], 28)
    # Riveted joint bands, each a little proud of the skin.
    for z in (0.625, 1.075, 1.190, 1.655):
        part.turned((0, 0, z), UP, [(-0.024, 0.246), (-0.022, 0.2555), (0.022, 0.2555), (0.024, 0.246)], "Network steel", 36)
        for k in range(18):
            a = math.tau * (k + 0.5) / 18
            part.turned(around(a, 0.2545, z), around(a, 1, 0), [(0, 0.0095), (0.005, 0.0085), (0.008, 0.004)], "Worn edge", 6)
    # Cable raceway from the fuze to the motor, with straps.
    raceway = math.radians(-68)
    patch(part, raceway - 0.075, raceway + 0.075, 0.60, 1.74, 0.240, 0.279, "Network steel", 3)
    for z in (0.74, 0.96, 1.30, 1.54):
        patch(part, raceway - 0.15, raceway + 0.15, z - 0.014, z + 0.014, 0.240, 0.284, "Worn edge", 4)
    part.tube([around(raceway, r, z) for r, z in ((0.262, 0.61), (0.258, 0.52), (0.246, 0.38), (0.212, 0.23), (0.150, 0.140), (0.080, 0.098))],
              0.011, "Cable rubber", 8)
    # Arming hatch and two lifting lugs.
    hatch = math.radians(-128)
    patch(part, hatch - 0.33, hatch + 0.33, 1.27, 1.52, 0.240, 0.2575, "Worn edge", 8)
    patch(part, hatch - 0.29, hatch + 0.29, 1.285, 1.505, 0.250, 0.2600, "Network steel", 8)
    for a, z in ((-0.26, 1.30), (0.26, 1.30), (-0.26, 1.49), (0.26, 1.49)):
        part.turned(around(hatch + a, 0.2585, z), around(hatch + a, 1, 0), [(0, 0.011), (0.006, 0.010), (0.008, 0.006)], "Screw steel", 8)
    for z in (0.90, 1.48):
        a = math.radians(100)
        patch(part, a - 0.13, a + 0.13, z - 0.05, z + 0.05, 0.240, 0.261, "Worn edge", 4)
        out, side = around(a, 1, 0), around(a + math.pi / 2, 1, 0)
        loop = [out * 0.258 + UP * z + side * (0.030 * math.cos(t)) + out * (0.045 * math.sin(t))
                for t in [math.pi * i / 8 for i in range(9)]]
        part.tube(loop, 0.009, "Screw steel", 8)
    return part.build()


def fins():
    part = Part("Fins")
    outline = [(0.150, 1.700), (0.262, 1.700), (0.462, 1.985), (0.470, 2.010), (0.470, 2.330), (0.455, 2.345), (0.180, 2.300), (0.140, 2.05)]
    middle = Vector((0.33, 2.05))
    for k in range(4):
        a = math.tau * k / 4 + math.pi / 4
        out, side = around(a, 1, 0), around(a + math.pi / 2, 1, 0)
        rings = []
        for offset, shrink in ((-0.009, 0.965), (-0.005, 1.0), (0.005, 1.0), (0.009, 0.965)):
            ring = []
            for r, z in outline:
                p = middle + (Vector((r, z)) - middle) * shrink
                ring.append(out * p.x + side * offset + UP * p.y)
            rings.append(ring)
        part.loft(rings, ["Worn edge", "Worn edge", "Worn edge"])
        for i in (-1, -2):
            part.finishes[i] = "Network steel"
        # Root angles bolted through the fin.
        for sign in (-1, 1):
            foot = []
            for z, r in ((1.74, 0.246), (1.90, 0.216), (2.05, 0.178)):
                foot.append([out * (r - 0.02) + side * sign * 0.006 + UP * z, out * (r + 0.050) + side * sign * 0.006 + UP * z,
                             out * (r + 0.050) + side * sign * 0.016 + UP * z, out * (r + 0.012) + side * sign * 0.018 + UP * z,
                             out * (r + 0.004) + side * sign * 0.050 + UP * z, out * (r - 0.02) + side * sign * 0.050 + UP * z])
            part.loft(foot, "Network steel")
            for z, r in ((1.80, 0.236), (1.90, 0.216), (2.00, 0.191)):
                part.turned(out * (r + 0.032) + side * sign * 0.014 + UP * z, side * sign, [(0, 0.009), (0.007, 0.008)], "Screw steel", 6)
    return part.build()


def settle(part, name):
    """Lay a loose piece on the ground: centred, its lowest point at zero."""
    low = min(p.z for p in part.points)
    middle = sum(part.points, Vector()) / len(part.points)
    part.points = [p - Vector((middle.x, middle.y, low)) for p in part.points]
    part.name = name
    return part


def slab(name, seed, size, thick):
    """A broken plate of road: worn top, torn stony sides."""
    dice = random.Random(seed)
    part = Part(name)
    count = 8
    angles = [math.tau * (i + dice.uniform(-0.28, 0.28)) / count for i in range(count)]
    radii = [size * dice.uniform(0.62, 1.05) for _ in range(count)]
    rings = []
    for z, grow in ((0, 0.80), (thick * 0.35, 0.98), (thick * 0.72, 1.02), (thick * 0.94, 1.0), (thick, 0.96)):
        ring = []
        for a, r in zip(angles, radii):
            jag = dice.uniform(0.93, 1.06) if z < thick * 0.9 else 1.0
            ring.append((r * grow * jag * math.cos(a), r * 0.78 * grow * jag * math.sin(a), z + (dice.uniform(-0.1, 0.1) * thick if 0 < z < thick * 0.9 else 0)))
        rings.append(ring)
    part.loft(rings, ["Subsoil", "Old asphalt", "Old asphalt", "Old asphalt"])
    part.finishes[-2] = "Subsoil"
    return settle(part, name).build(smooth=22)


def clod(name, seed, size, finish_name):
    dice = random.Random(seed)
    part = Part(name)
    rings = []
    for z, r in ((0, 0.62), (0.28, 0.98), (0.62, 0.92), (0.95, 0.60), (1.10, 0.25)):
        rings.append([(size * r * dice.uniform(0.74, 1.12) * math.cos(math.tau * i / 7 + z), size * r * dice.uniform(0.74, 1.12) * math.sin(math.tau * i / 7 + z),
                       size * (z * 0.72 + (dice.uniform(-0.09, 0.09) if z else 0))) for i in range(7)])
    part.loft(rings, finish_name)
    return settle(part, name).build(smooth=18)


def shard(name, seed, arc, length, bend):
    """Torn casing. It rests on its two long edges, painted side up."""
    dice = random.Random(seed)
    part = Part(name)
    steps = 7
    rings = []
    for i in range(steps + 1):
        a = (i / steps - 0.5) * arc
        low = -length / 2 + dice.uniform(0, 0.42) * length * (0.6 if 0 < i < steps else 1.0)
        high = length / 2 - dice.uniform(0, 0.42) * length * (0.6 if 0 < i < steps else 1.0)
        ring = []
        for r in (RADIUS, RADIUS - 0.011):
            spans = [low, low * 0.4 + high * 0.6, high]
            for y in (spans if r == RADIUS else reversed(spans)):
                lift = bend * (y / length) ** 2 + dice.uniform(-0.006, 0.006)
                ring.append(((r + lift) * math.sin(a), y, (r + lift) * math.cos(a)))
        rings.append(ring)
    part.loft(rings, "Network steel")
    # Fresh tears are bright; the inside is burnt.
    faces_per_band = 6
    for index in range(steps * faces_per_band):
        side = index % faces_per_band
        part.finishes[index] = ("Network steel", "Network steel", "Torn steel", "Dark fitting", "Dark fitting", "Torn steel")[side]
    part.finishes[-1] = part.finishes[-2] = "Torn steel"
    return settle(part, name).build(smooth=30)


def loose_fin():
    part = Part("Fin")
    outline = [(-0.16, -0.30), (0.02, -0.33), (0.17, -0.04), (0.18, 0.27), (0.05, 0.31), (-0.02, 0.24), (-0.10, 0.30), (-0.15, 0.10)]

    def curl(x, y):
        return 0.16 * max(0.0, x + 0.02) ** 1.3 + 0.10 * max(0.0, y) ** 1.6

    part.loft([[(x * s, y * s, curl(x, y) + z) for x, y in outline] for z, s in ((0, 0.97), (0.004, 1.0), (0.010, 1.0), (0.014, 0.97))],
              ["Torn steel", "Torn steel", "Torn steel"])
    part.finishes[-1] = "Network steel"
    part.finishes[-2] = "Dark fitting"
    return settle(part, "Fin").build()


def nozzle():
    part = Part("Nozzle")
    part.turned((0, 0, 0), UP, [(0, 0.198), (0.010, 0.198), (0.200, 0.150), (0.280, 0.142), (0.290, 0.120), (0.200, 0.132), (0.012, 0.182), (0, 0.184)],
                ["Torn steel", "Network steel", "Network steel", "Torn steel", "Dark fitting", "Dark fitting", "Torn steel"], 24)
    dice = random.Random(5)
    part.points = [Vector((p.x * 1.06, p.y * 0.86, p.z + (dice.uniform(-0.03, 0.03) if p.z > 0.25 else 0))) for p in part.points]
    turn = Matrix.Rotation(math.radians(96), 3, "X")
    part.points = [turn @ p for p in part.points]
    return settle(part, "Nozzle").build()


clear()
casing()
fins()
save("warhead")

clear()
pieces = [slab("SlabA", 11, 0.52, 0.11), slab("SlabB", 23, 0.40, 0.10), slab("SlabC", 37, 0.30, 0.09),
          clod("ClodA", 41, 0.20, "Subsoil"), clod("ClodB", 53, 0.14, "Subsoil"), clod("ClodC", 67, 0.10, "Old asphalt"),
          shard("ShardA", 71, 1.7, 0.62, 0.30), shard("ShardB", 83, 1.0, 0.44, -0.25), shard("ShardC", 97, 0.62, 0.30, 0.5),
          loose_fin(), nozzle()]
for index, piece in enumerate(pieces):  # A tray for review; the game reads only the meshes.
    piece.location = ((index % 4 - 1.5) * 0.95, (index // 4 - 1) * 0.95, 0)
save("strike_debris")
