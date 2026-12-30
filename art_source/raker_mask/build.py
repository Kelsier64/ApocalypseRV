"""Raker's hazmat skin. Blender 5.2, metres, Z up and facing -Y."""

import itertools
import json
import struct
import zlib
from math import atan2, cos, pi, radians, sin, sqrt, tau
from pathlib import Path
from random import Random

import bmesh
import bpy
import numpy as np
from mathutils import Vector as V

MODELS = Path(__file__).resolve().parents[2] / "assets/models/raker"
SOURCE = MODELS / "raker.glb"
OUTPUT = MODELS / "raker_mask.glb"
rng = Random(2981)
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))

# Colours before the dirt map. Seam allowances and the wells under flaps
# have darker vertices so the folds also read under a direct flashlight.
SUIT = (145, 132, 67)
HEM = (112, 95, 48)
STRIPE = (209, 194, 165)
SKIN = (174, 126, 117)
SCAR = (135, 82, 77)
GLOVE = (63, 57, 55)
SEAL = (39, 34, 34)
METAL = (109, 95, 82)
GLASS = (18, 15, 17)
BONE = (246, 214, 165)
GUM = (119, 49, 51)
DARK = (27, 10, 17)
verts, faces, paint, weights, surfaces = [], [], [], [], []


def tint(color, value):
    return tuple(min(255, c * value) for c in color)


def mix(a, b, t):
    return {a: 1 - t, b: t}


def point(p, color, bone):
    verts.append(V(p))
    paint.append(color)
    weights.append({bone: 1} if isinstance(bone, str) else bone)
    return len(verts) - 1


def loft(rings, material=0, loop=False):
    """Bridge matching profiles, including the two end caps."""
    n = len(rings[0])
    start = len(faces)
    for a, b in zip(rings, rings[1:] + rings[: int(loop)]):
        for i in range(n):
            faces.append((a[i - 1], a[i], b[i], b[i - 1]))
    if not loop:
        for ring in (rings[0], rings[-1]):
            faces.append(tuple(ring))
    surfaces.extend([material] * (len(faces) - start))


def sweep(rows, n=12, u=X, v=Y, wear=0, material=0, loop=False):
    # Rows specify centre, radii, colour, weights and optional fold amplitude.
    rings = []
    phase = rng.random() * tau
    for j, (p, a, b, color, bone, *fold) in enumerate(rows):
        ring = []
        for i in range(n):
            angle = i * tau / n
            wave = sin(3 * angle + phase + j * 0.45) + 0.4 * sin(5 * angle - j)
            f = 1 + wear * (0.45 * wave + rng.uniform(-0.55, 0.55))
            q = V(p) + f * (u * (a * cos(angle)) + v * (b * sin(angle)))
            if fold:
                q += u.cross(v) * (fold[0] * wave)
            ring.append(point(q, tint(color, 1 + wear * wave), bone))
        rings.append(ring)
    loft(rings, material, loop)


def cord(path, radius, color, bone, n=7, material=0):
    path = list(map(V, path))
    axis = (path[-1] - path[0]).normalized()
    u = axis.orthogonal().normalized()
    sweep([(p, radius, radius, color, bone) for p in path], n, u, axis.cross(u), material=material)


def spine(z):
    levels = [(0.99, "pelvis"), (1.25, "spine_01"), (1.49, "spine_02"), (1.72, "spine_03")]
    for (lo, a), (hi, b) in itertools.pairwise(levels):
        if z < hi:
            return mix(a, b, max(0, (z - lo) / (hi - lo)))
    return "spine_03"


def torso():
    # Back gusset rises above the shoulder line. Front follows the sternum.
    shape = [
        (0.91, 0.109, 0.116, 0.09, 0.66),
        (0.982, 0.11, 0.194, 0.135, 0.86),
        (1.056, 0.11, 0.207, 0.141, 1),
        (1.117, 0.096, 0.18, 0.125, 0.82),
        (1.155, 0.083, 0.195, 0.134, 0.98),
        (1.205, 0.075, 0.159, 0.116, 0.76),
        (1.26, 0.072, 0.148, 0.119, 0.93),
        (1.328, 0.063, 0.157, 0.125, 0.8),
        (1.39, 0.060, 0.19, 0.15, 0.96),
        (1.432, 0.058, 0.19, 0.157, 0.78),
        (1.50, 0.065, 0.235, 0.179, 0.9),
        (1.63, 0.083, 0.29, 0.212, 1),
        (1.736, 0.10, 0.279, 0.224, 0.96),
        (1.83, 0.135, 0.238, 0.209, 1),
        (1.97, 0.184, 0.199, 0.183, 1.04),
        (2.082, 0.198, 0.121, 0.115, 1.06),
        (2.11, 0.203, 0.05, 0.044, 0.95),
    ]
    sweep([((0, y, z), a, b, tint(SUIT, shade), spine(z), 0.017) for z, y, a, b, shade in shape], 16, wear=0.09)
    # Storm flap and metal slider
    for x, r, color in [(0, 0.025, SEAL), (0, 0.008, METAL), (0.026, 0.009, HEM), (-0.026, 0.009, HEM)]:
        sweep(
            [
                ((x, y - b - 0.005, z), r, 0.009 if x or r > 0.01 else 0.012, color, spine(z))
                for z, y, a, b, _ in shape[2:13]
            ],
            5,
        )
    for j in range(25):
        z = 1.07 + j * 0.023
        y = np.interp(z, [s[0] for s in shape], [s[1] - s[3] for s in shape])
        cord([(-0.012, y - 0.017, z), (0.012, y - 0.017, z + 0.002)], 0.0044, METAL, spine(z), 3, 1)
    for x in [-0.014, 0.014]:
        cord([(x, -0.151, 1.61), (x, -0.17, 1.525)], 0.006, METAL, spine(1.56), 5, 1)
    for z, y in [(1.525, -0.17), (1.607, -0.151)]:
        cord([(-0.02, y, z), (0.02, y, z)], 0.008, METAL, spine(1.56), 5, 1)
    sweep(
        [
            ((0, y, z), a, b, tint(SUIT, k), w, 0.017)
            for z, y, a, b, k, w in [
                (1.62, 0.024, 0.203, 0.122, 0.65, "spine_03"),
                (1.77, 0.04, 0.242, 0.143, 0.9, "spine_03"),
                (1.84, 0.039, 0.192, 0.125, 0.84, mix("spine_03", "neck_01", 0.55)),
                (1.9, 0.034, 0.184, 0.112, 0.96, "neck_01"),
                (1.93, 0.03, 0.165, 0.104, 0.8, "neck_02"),
                (2, 0.011, 0.144, 0.097, 1, mix("head", "neck_02", 0.5)),
                (2.08, 0.001, 0.106, 0.096, 0.78, "head"),
            ]
        ],
        12,
        wear=0.11,
    )


def limb(side, arm):
    s = 1 if side == "_L" else -1
    names = ["upper_arm", "forearm", "hand"] if arm else ["thigh", "shin", "foot"]
    a, b, c = [x + side for x in names]
    start, joint, end = [rig.data.bones[x].head_local.copy() for x in (a, b, c)]
    d = (end - start).normalized()
    u = Y.cross(d).normalized() * -s
    v = d.cross(u)

    def at(t):
        return start.lerp(joint, t) if t < 1 else joint.lerp(end, t - 1)

    def weight(t):
        if t < 0.18:
            return mix(("clavicle" + side) if arm else "pelvis", a, min(1, max(0.08, 0.5 + 2.8 * t)))
        if t < 0.77:
            return a
        if t < 1.23:
            return mix(a, b, (t - 0.77) / 0.46)
        return mix(b, c, min(1, max(0, (t - 1.83) / 0.29)))

    # Underlying tissue is visible through the ripped sleeves and kneecaps.
    tissue = [
        (-0.16, 0.049),
        (-0.06, 0.094),
        (0.09, 0.101),
        (0.26, 0.076),
        (0.58, 0.06),
        (0.85, 0.054),
        (0.96, 0.062),
        (1.06, 0.06),
        (1.18, 0.061),
        (1.43, 0.047),
        (1.87, 0.034),
        (2.02, 0.032),
    ]
    if not arm:
        tissue = [
            (0.05, 0.09),
            (0.33, 0.078),
            (0.73, 0.063),
            (0.94, 0.07),
            (1.04, 0.071),
            (1.27, 0.059),
            (1.8, 0.045),
        ]
    sweep([(at(t), r, r, tint(SKIN, rng.uniform(0.78, 1.05)), weight(t), 0.009) for t, r in tissue], 8, u, v, 0.12)

    # Each tear has a dark turned-in edge, an uneven perimeter and a loose lip.
    def shell(rows, tears):
        rings = []
        n = 12
        for j, (t, radius, color) in enumerate(rows):
            ring = []
            for i in range(n):
                angle = tau * i / n
                k = i if arm else (i - 3 * s) % n
                amount = sum(
                    size * max(0, cos(tau * (k - center) / n)) ** 3 for row, center, size in tears if row == j
                )
                ripple = sin(3 * angle + j * 0.76 + s) + 0.4 * sin(6 * angle - j)
                h = t + amount + (0.037 if amount else 0.017) * ripple
                if amount:
                    h += rng.uniform(-0.052, 0.052)
                r = radius * (1 + 0.054 * ripple + rng.uniform(-0.04, 0.04))
                pos = at(h) + (u * cos(angle) + v * sin(angle)) * r
                ring.append(point(pos, tint(color, 0.97 + 0.095 * ripple), weight(h)))
            rings.append(ring)
        # Close the open edges against the exposed flesh with a rolled lip.
        for idx in (0, -1):
            lip = []
            for p in rings[idx]:
                delta = verts[p] - at(rows[idx][0])
                lip.append(point(verts[p] - (delta - d * delta.dot(d)) * 0.19, SEAL, weights[p]))
            rings.insert(0, lip) if idx == 0 else rings.append(lip)
        loft(rings)

    if arm:
        shell(
            [
                (-0.20, 0.095, HEM),
                (-0.085, 0.131, SUIT),
                (0.13, 0.128, SUIT),
                (0.27, 0.103, HEM),
                (0.34, 0.104, SUIT),
                (0.38, 0.101, SUIT),
                (0.386, 0.102, STRIPE),
                (0.515, 0.093, STRIPE),
                (0.52, 0.093, SUIT),
                (0.65, 0.086, SUIT),
                (0.71, 0.079, HEM),
                (0.785, 0.092, SUIT),
                (0.88, 0.094, SUIT),
            ],
            [(0, 0, 0.39), (1, 0, 0.32), (2, 0, 0.13), (12, 2, -0.16)],
        )
        shell(
            [
                (1.11, 0.083, SUIT),
                (1.39, 0.082, HEM),
                (1.5, 0.076, SUIT),
                (1.59, 0.064, HEM),
                (1.615, 0.069, SUIT),
                (1.695, 0.054, SUIT),
            ],
            [(0, 1, 0.29), (1, 1, 0.09)],
        )
        shell(
            [
                (1.60, 0.085, GLOVE),
                (1.66, 0.081, SEAL),
                (1.69, 0.071, GLOVE),
                (1.86, 0.054, GLOVE),
                (1.96, 0.05, SEAL),
                (2.08, 0.052, GLOVE),
            ],
            [],
        )
    else:
        shell(
            [
                (-0.11, 0.091, HEM),
                (0.03, 0.118, SUIT),
                (0.18, 0.137, SUIT),
                (0.27, 0.111, HEM),
                (0.36, 0.118, SUIT),
                (0.52, 0.102, SUIT),
                (0.71, 0.089, HEM),
                (0.82, 0.096, SUIT),
                (0.97, 0.094, SUIT),
            ],
            [(8, 0, -0.24), (7, 0, -0.18), (6, 0, -0.12)],
        )
        shell(
            [
                (1.04, 0.092, SUIT),
                (1.29, 0.09, SUIT),
                (1.43, 0.08, SUIT),
                (1.58, 0.067, HEM),
                (1.68, 0.082, SUIT),
                (1.72, 0.073, HEM),
                (1.8, 0.077, SUIT),
            ],
            [(0, 0, 0.18)],
        )
        boot(side)


def boot(side):
    s = 1 if side == "_L" else -1
    bone = "foot" + side
    sweep(
        [
            ((s * 0.206, 0.028, z), r, r, tint(GLOVE, k), bone, 0.006)
            for z, r, k in [
                (0.061, 0.079, 0.9),
                (0.135, 0.071, 1),
                (0.18, 0.068, 0.75),
                (0.23, 0.077, 1),
                (0.26, 0.078, 0.82),
                (0.27, 0.085, 1),
                (0.298, 0.085, 0.95),
            ]
        ],
        9,
        wear=0.04,
    )
    rings = []
    for z, w, l, col in [
        (0, 0.086, 0.191, SEAL),
        (0.012, 0.094, 0.2, GLOVE),
        (0.04, 0.094, 0.2, SEAL),
        (0.049, 0.09, 0.194, METAL),
        (0.056, 0.089, 0.194, GLOVE),
        (0.103, 0.086, 0.191, GLOVE),
        (0.131, 0.076, 0.172, GLOVE),
        (0.147, 0.065, 0.10, SEAL),
    ]:
        ring = []
        for i in range(12):

            def box(t):
                return (1 if t > 0 else -1) * abs(t) ** 0.63

            x = 0.201 * s + w * box(cos(i * tau / 12))
            y = (-0.088 if z < 0.14 else -0.014) + l * box(sin(i * tau / 12))
            ring.append(point((x, y, z), col, mix(bone, "toe" + side, min(0.95, max(0, (-y - 0.09) * 7)))))
        rings.append(ring)
    loft(rings)


def glove(side):
    hand = "hand" + side
    wrist = rig.data.bones[hand].head_local
    fingers = ["index", "middle", "ring", "pinky"]

    def knuckle(f, i):
        return rig.data.bones[f"{f}_{i:02d}{side}"].head_local.copy()

    axis = knuckle("pinky", 1) - knuckle("index", 1)
    center = knuckle("middle", 1).lerp(knuckle("ring", 1), 0.5)
    across = axis.normalized()
    normal = (center - wrist).cross(across).normalized()
    sweep(
        [
            (wrist.lerp(center, t), a, b, tint(GLOVE, k), hand, 0.004)
            for t, a, b, k in [
                (-0.25, 0.048, 0.04, 0.8),
                (0.15, 0.055, 0.045, 0.92),
                (0.36, 0.068, 0.046, 1.1),
                (0.78, 0.078, 0.042, 1),
                (0.97, 0.075, 0.036, 0.87),
                (1.1, 0.059, 0.024, 0.68),
            ]
        ],
        9,
        across,
        normal,
        0.06,
    )
    for f in fingers + ["thumb"]:
        thumb = f == "thumb"
        count = 2 if thumb else 3
        bones = [f"{f}_{i:02d}{side}" for i in range(1, count + 1)]
        joints = [knuckle(f, i) for i in range(1, count + 1)]
        d = (joints[-1] - joints[-2]).normalized()
        joints.append(joints[-1] + d * (0.069 if thumb else 0.052))
        width = 1.4 if thumb else (1 if f == "pinky" else 1.17)
        u = d.cross(Y).normalized()
        v = d.cross(u)
        rows = []
        for j, bone in enumerate(bones):
            for t, r, k in [(0.02, 0.021, 1.06), (0.83, 0.018, 0.84)]:
                w = mix(bones[j - 1] if j else hand, bone, 0.52) if t < 0.2 else bone
                rows.append((joints[j].lerp(joints[j + 1], t), width * r, width * r, tint(GLOVE, k), w, 0.002))
        end = joints[-1]
        rows += [
            (end - d * 0.006, 0.023 * width, 0.022 * width, GLOVE, bone, 0.004),
            (end + d * 0.008, 0.024 * width, 0.023 * width, tint(GLOVE, 1.28), bone, 0.007),
            (end + d * 0.004, 0.016 * width, 0.015 * width, SEAL, bone, 0.004),
        ]
        sweep(rows, 6, u, v, 0.07)
        bend = Y if not thumb else -X * (1 if side == "_L" else -1)
        length = rng.uniform(0.116, 0.145) * (0.8 if thumb else 1)
        sweep(
            [
                (
                    end + d * (t * length) + bend * (0.057 * max(0, t) ** 2.6),
                    r * width,
                    r * width,
                    tint(BONE, k),
                    bone,
                )
                for t, r, k in [
                    (-0.15, 0.014, 0.38),
                    (0.06, 0.016, 0.62),
                    (0.55, 0.011, 0.96),
                    (0.8, 0.006, 1),
                    (1, 0.0009, 0.76),
                ]
            ],
            6,
            u,
            v,
            0.048,
            1,
        )


def hood():
    # Ragged hood around the temples, turning under into the rubber seal.
    rings = []
    for y, rx, rz, z, k in [
        (0.108, 0.039, 0.047, 2.035, 0.71),
        (0.075, 0.109, 0.121, 2.036, 0.93),
        (0.004, 0.153, 0.158, 2.035, 1),
        (-0.072, 0.148, 0.149, 2.044, 0.88),
        (-0.102, 0.151, 0.147, 2.042, 1),
        (-0.125, 0.149, 0.132, 2.047, 0.83),
        (-0.154, 0.145, 0.123, 2.06, 1.06),
        (-0.15, 0.139, 0.119, 2.06, 0.59),
        (-0.081, 0.112, 0.098, 2.048, 0.35),
    ]:
        ring = []
        for i in range(24):
            a = tau * i / 24
            wave = 0.043 * sin(7 * a + y * 27) + 0.022 * sin(11 * a)
            p = (
                rx * cos(a) * (1 + wave),
                y - 0.041 * sin(a) + 0.009 * sin(5 * a + y * 28),
                z + rz * sin(a) * (1 + wave),
            )
            ring.append(point(p, tint(SUIT, k * (1 + wave * 2)), "head"))
        rings.append(ring)
    loft(rings)
    face_start = len(verts)
    sweep(
        [
            ((0, y, z), rx, rz, tint(SKIN, k), "head")
            for y, z, rx, rz, k in [
                (0.01, 2.052, 0.089, 0.091, 0.56),
                (-0.106, 2.061, 0.126, 0.106, 0.72),
                (-0.147, 2.065, 0.12, 0.097, 0.88),
                (-0.175, 2.074, 0.104, 0.076, 1),
                (-0.186, 2.076, 0.07, 0.069, 0.8),
                (-0.19, 2.075, 0.022, 0.05, 0.72),
            ]
        ],
        20,
        X,
        Z,
        0.069,
    )
    # Clear the palate. The old solid face extended behind the upper
    # incisors and cut across the airway when the jaw dropped.
    for p in verts[face_start:]:
        if p.y < -.08:
            p.z = max(p.z, MOUTH + .012)


def lenses():
    for s in (-1, 1):
        c = V((s * 0.061, -0.174, 2.101))
        f = V((s * 0.225, -1, 0.045)).normalized()
        u = Z.cross(f).normalized()
        v = f.cross(u)

        def lathe(profile, material, c=c, f=f, u=u, v=v):
            sweep([(c + f * d, r, r, col, "head") for d, r, col in profile], 18, u, v, material=material)

        lathe([(-0.038, 0.052, SCAR), (-0.006, 0.054, SKIN), (0.005, 0.054, SCAR), (0.013, 0.049, SEAL)], 0)
        lathe(
            [
                (-0.01, 0.052, SEAL),
                (0.013, 0.05, SEAL),
                (0.026, 0.05, GLOVE),
                (0.028, 0.052, METAL),
                (0.035, 0.052, tint(METAL, 0.62)),
                (0.037, 0.049, METAL),
                (0.037, 0.045, tint(METAL, 1.24)),
                (0.033, 0.043, SEAL),
                (0.03, 0.042, SEAL),
            ],
            1,
        )
        lathe([(0.03, 0.044, GLASS), (0.041, 0.036, GLASS), (0.046, 0.025, GLASS), (0.048, 0.013, GLASS)], 2)
    sweep(
        [
            ((0, y, z), rx, rz, col, "head")
            for y, z, rx, rz, col in [
                (-0.15, 2.051, 0.07, 0.05, SEAL),
                (-0.184, 2.061, 0.048, 0.047, GLOVE),
                (-0.201, 2.053, 0.036, 0.036, GLOVE),
                (-0.209, 2.04, 0.031, 0.017, SEAL),
            ]
        ],
        12,
        X,
        Z,
    )


MOUTH = 2.013
THROAT_MATERIAL = 3
THROAT_TRAVEL = .106  # Jaw drop at the filter, including hinge rotation.


def filter_half(s):
    bone = "head" if s > 0 else "jaw"
    # D-shaped stack with a solid back and a central crossbar.
    rings = []
    for y, r, k in [
        (-0.197, 0.068, 0.42),
        (-0.201, 0.079, 0.9),
        (-0.21, 0.077, 1.1),
        (-0.213, 0.073, 0.7),
        (-0.214, 0.072, 0.42),
    ]:
        rings.append(
            [
                point((r * cos(a * pi / 16), y, MOUTH + s * (r * sin(a * pi / 16) + 0.0002)), tint(GLOVE, k), bone)
                for a in range(17)
            ]
        )
    loft(rings)
    rim = []
    for i in range(19):
        a = i * pi / 18
        rim.append(
            [
                point((r * cos(a), y, MOUTH + s * (r * sin(a) + 0.00025)), tint(METAL, k), bone)
                for r, y, k in [
                    (0.077, -0.209, 0.5),
                    (0.078, -0.215, 0.76),
                    (0.076, -0.219, 1.1),
                    (0.071, -0.219, 0.84),
                    (0.068, -0.215, 0.5),
                    (0.068, -0.21, 0.48),
                ]
            ]
        )
    loft(rim, 1)
    for i in range(-6, 7):
        x = 0.0104 * i
        length = sqrt(0.070**2 - x * x)
        sweep(
            [
                ((x, -0.213 - depth, MOUTH + s * z), 0.0035, 0.0036, tint(METAL, k), bone)
                for z, depth, k in [(0.003, 0.001, 0.52), (length, 0, 0.49)]
            ],
            4,
            material=1,
        )
    sweep(
        [
            ((x, -0.217, MOUTH + s * 0.0032), 0.004, 0.003, tint(METAL, k), bone)
            for x, k in [(-0.076, 0.54), (-0.068, 0.94), (0.068, 0.98), (0.076, 0.54)]
        ],
        5,
        Y,
        Z,
        material=1,
    )


def maw():
    # The gum and tooth roots sit behind the solid grille. The commissures
    # run back to the jaw pivot and stretch with the lower half.
    for s in [-1, 1]:
        bone = "head" if s > 0 else "jaw"
        filter_half(s)
        for i in range(-4, 5):
            x = i * 0.0135
            depth = 0.186 - 0.017 * (i / 4) ** 2 - (0.014 if s < 0 else 0)
            length = (0.047 - 0.012 * (i / 4) ** 2) * rng.uniform(0.87, 1.07)
            base = V((x, -depth, MOUTH + s * 0.009))
            sweep(
                [
                    (base + V((-x * 0.046 * t, 0.005 * t * t, -s * length * t)), r, r * 0.76, tint(BONE, k), bone)
                    for t, r, k in [(-0.3, 0.005, 0.34), (0, 0.008, 0.52), (0.48, 0.0057, 0.95), (1, 0.0005, 0.83)]
                ],
                6,
                wear=0.055,
                material=1,
            )
        rings = []
        for i in range(-7, 8):
            a = i * pi / 14
            d = 0.133 + 0.045 * cos(a)
            rings.append(
                [
                    point((0.064 * sin(a), -d + y, MOUTH + s * z), color, bone)
                    for y, z, color in [
                        (-0.012, 0.024, SCAR),
                        (-0.012, 0.012, GUM),
                        (0, 0.008, GUM),
                        (0.018, 0.01, DARK),
                        (0.057, 0.02, DARK),
                        (0.04, 0.035, DARK),
                    ]
                ]
            )
        loft(rings)
    for s in [-1, 1]:
        rings = []
        for z, w, r, k in [
            (0.061, 0, 0.075, 0.72),
            (0.039, 0, 0.091, 1),
            (0.018, 0, 0.095, 0.84),
            (0.006, 0.24, 0.109, 1.03),
            (-0.002, 0.52, 0.112, 0.78),
            (-0.008, 0.72, 0.096, 0.94),
            (-0.018, 1, 0.084, 0.83),
            (-0.038, 1, 0.077, 0.76),
            (-0.056, 1, 0.051, 0.51),
        ]:
            ring = []
            for x, y, col in [
                (0.25, -0.052, SCAR),
                (0.77, -0.065, SKIN),
                (1, -0.115, SKIN),
                (0.98, -0.14, SCAR),
                (0.94, -0.158, SKIN),
                (0.86, -0.188, SKIN),
                (0.79, -0.204, SCAR),
                (0.70, -0.184, GUM),
                (0.62, -0.145, DARK),
                (0.55, -0.092, DARK),
            ]:
                ring.append(point((s * x * r, y, MOUTH + z), tint(col, k), mix("head", "jaw", w)))
            rings.append(ring)
        loft(rings)


def living_filter():
    """Pleated throat behind the fangs. Only the throat needs a morph buffer."""
    dilation = {}
    rings = []
    hooks = []
    # Start inside the cheeks, roll over the wet ridges into a recessed
    # black airway. Jaw weights unfold the outer skirt with the mouth.
    # radius, depth, jaw influence amplitude, relief, light, expansion
    for r, depth, jaw, relief, light, expand in [
        (.080, .102, .50, .000, .15, .000),
        (.069, .147, .49, .004, .42, .000),
        (.046, .146, .25, .014, .84, .006),
        (.021, .142, .08, .014, .96, .012),
        (.017, .133, .07, .006, .34, .012),
        (.013, .113, .05, .000, .04, .009),
    ]:
        ring = []
        for i in range(36):
            # Twelve unequal, slightly swept folds. The steep edge catches
            # the flashlight while the valleys stay dark.
            ridge = (1, .38, 0)[i % 3]
            a = tau * i / 36 + .045 * sin(i * 1.7) + (.069 - r) * 2
            radial = X * cos(a) + Z * sin(a)
            radius = r + relief * (.22 - .4 * ridge + .09 * sin(5 * a))
            p = radial * radius - Y * (depth + relief * ridge)
            p.z += MOUTH - .010 - jaw * THROAT_TRAVEL * sin(a)
            w = mix("head", "jaw", .50 - jaw * sin(a))
            color = tint((164, 55, 65), light * (.45 + .61 * ridge + .06 * sin(4 * a)))
            idx = point(p, color, w)
            dilation[idx] = (radial + Y * .24) * expand
            ring.append(idx)
            if len(rings) == 3 and i % 6 == 0:
                hooks.append((idx, radial))
        rings.append(ring)
    loft(rings, material=THROAT_MATERIAL)

    # Each hook rides the crest it grows out of. Evert the tips towards
    # the viewer on inhalation, then curl them back into the airway.
    for root, radial in hooks:
        tangent = Y.cross(radial)
        hook = []
        for t, radius, shade in [(0, .0035, .40), (.43, .0027, .85), (.76, .0016, 1), (1, .00025, .78)]:
            p = verts[root] + radial * (.002 - .012 * t * t) + Y * (.003 - .018 * t + .016 * t * t)
            ring = []
            for j in range(4):
                b = j * pi / 2
                offset = tangent * cos(b) + (radial * (1 - t) - Y * t) * sin(b)
                idx = point(p + offset * radius, tint(BONE, shade), weights[root])
                dilation[idx] = dilation[root] + (radial * .004 - Y * .01) * t
                ring.append(idx)
            hook.append(ring)
        loft(hook, material=THROAT_MATERIAL)
    return dilation


def grime():
    """Tileable, stepped mottling and fine scuffs, 32 cm repeat."""
    noise = np.random.default_rng(471)
    size = 256
    pixels = np.full((size, size), 205.0)
    for step, amount in [(32, 10), (16, 9), (8, 7), (4, 6), (2, 4), (1, 5)]:
        layer = noise.normal(size=(size // step,) * 2)
        pixels += np.repeat(np.repeat(layer, step, axis=0), step, axis=1) * amount
    for _ in range(600):
        x, y = noise.integers(size, size=2)
        length = noise.integers(1, 7)
        pixels[y : y + length, x] += noise.uniform(-80, 55)
    data = b"".join(b"\0" + row.tobytes() for row in pixels.clip(65, 255).astype("uint8"))

    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(data))
        + chunk(b"IEND", b"")
    )


def export(dilation):
    # Keep the v024 skeleton and compressed animation accessors byte for byte.
    # Strip the old mesh and images, retaining only skin and animation data.
    source = SOURCE.read_bytes()
    length = struct.unpack_from("<I", source, 12)[0]
    g = json.loads(source[20 : 20 + length])
    raw = source[28 + length :]
    skin = g["skins"][0]
    joints = {g["nodes"][idx]["name"]: i for i, idx in enumerate(skin["joints"])}
    first = skin["inverseBindMatrices"]
    view = g["accessors"][first]["bufferView"]
    offset = g["bufferViews"][view]["byteOffset"]
    blob = bytearray(raw[offset:])
    g["bufferViews"] = g["bufferViews"][view:]
    g["accessors"] = g["accessors"][first:]
    for v in g["bufferViews"]:
        v["byteOffset"] -= offset
    for a in g["accessors"]:
        a["bufferView"] -= view
    skin["inverseBindMatrices"] = 0
    for clip in g["animations"]:
        for sampler in clip["samplers"]:
            sampler["input"] -= first
            sampler["output"] -= first

    def jaw(clip, path="rotation"):
        channel = next(
            c
            for c in clip["channels"]
            if c["target"]["path"] == path and g["nodes"][c["target"]["node"]]["name"] == "jaw"
        )
        return clip["samplers"][channel["sampler"]]

    # The old 4-degree low reach barely parts the two halves. Share the
    # standing jaw curves, including the transitions at both ends of reach.
    clips = {a["name"]: a for a in g["animations"]}
    # The alert growl must not give away the teeth before a grab.
    jaw(clips["alert"]).update(
        input=jaw(clips["alert"], "translation")["input"],
        output=jaw(clips["idle"])["output"],
        interpolation="STEP",
    )
    for pose in ("low", "seat"):
        for phase in ("reach", "hold", "miss"):
            jaw(clips[f"grab_{pose}_{phase}"]).update(jaw(clips[f"grab_stand_{phase}"]))

    def append(data):
        g["bufferViews"].append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        blob.extend(data)
        blob.extend(bytes(-len(blob) % 4))
        return len(g["bufferViews"]) - 1

    def attribute(values, kind, bounds=False):
        data = np.array(values, dtype={5126: "<f4", 5121: "u1", 5123: "<u2"}[kind])
        count = len(data)
        acc = {
            "bufferView": append(data.tobytes()),
            "componentType": kind,
            "count": count,
            "type": {1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4"}[data.size // count],
        }
        if bounds:
            acc.update(min=data.min(0).tolist(), max=data.max(0).tolist())
        g["accessors"].append(acc)
        return len(g["accessors"]) - 1

    # Split the original hinge arc into rotation and downward travel. This
    # exposes the lower fangs instead of pointing the grille at the floor.
    jaw_node = g["nodes"][skin["joints"][joints["jaw"]]]
    rest = jaw_node["rotation"]
    base = atan2(rest[0], rest[3])
    head = rig.data.bones["head"].matrix_local.to_3x3().inverted()
    for name, clip in clips.items():
        if not name.startswith("grab_"):
            continue
        rotation = jaw(clip)
        acc = g["accessors"][rotation["output"]]
        start = g["bufferViews"][acc["bufferView"]]["byteOffset"]
        qs, positions = [], []
        for i in range(acc["count"]):
            x, _, _, w = struct.unpack_from("<4f", blob, start + i * 16)
            opening = max(0, (atan2(x, w) - base) * 2 / radians(38))
            # The legacy miss opened again after the snap. Keep the filter
            # shut once it has bitten air, including the blend back to gait.
            if name.endswith("_miss") and i >= (acc["count"] - 1) * 0.55:
                opening = 0
            # Keep the full gape, but tuck the lower half closer at contact.
            angle = base + radians(22) * opening**1.22 / 2
            qs.append((sin(angle), 0, 0, cos(angle)))
            shift = head @ V((0, -0.018, -0.081)) * opening**1.65
            positions.append(V(jaw_node["translation"]) + shift)
        rotation["output"] = attribute(qs, 5126)
        jaw(clip, "translation").update(
            input=rotation["input"], interpolation="LINEAR", output=attribute(positions, 5126)
        )

    for clip in clips.values():
        for sampler in clip["samplers"]:
            assert g["accessors"][sampler["input"]]["count"] == g["accessors"][sampler["output"]]["count"], clip[
                "name"
            ]
    mesh = bpy.data.meshes.new("Containment")
    # Shade the folds at full gape. In bind space the jaw compresses
    # their height, which would give the ridges nearly vertical normals.
    shading = verts.copy()
    for i in dilation:
        shading[i] = verts[i] + Z * (.5 - weights[i]["jaw"]) * THROAT_TRAVEL
    mesh.from_pydata(shading, [], faces)
    for poly, mat in zip(mesh.polygons, surfaces):
        poly.material_index = mat
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    g.pop("extensionsUsed", None)
    g["images"] = [{"name": "SuitWear", "mimeType": "image/png", "bufferView": append(grime())}]
    g["textures"] = [{"source": 0}]
    g.pop("samplers", None)
    g["materials"] = []
    parts = []
    for mat, (name, metal, rough) in enumerate(
        [("Quarantine", 0.02, 0.81), ("Grille", 0.26, 0.5), ("SmokedGlass", 0.24, 0.16), ("LivingFilter", 0, 0.29)]
    ):
        pbr = {"baseColorFactor": [0.86, 0.84, 0.82, 1], "metallicFactor": metal, "roughnessFactor": rough}
        if mat in (0, 1):
            pbr["baseColorTexture"] = {"index": 0}
        g["materials"].append({"name": name, "pbrMetallicRoughness": pbr})
        points, normals, colors, uv, ids, influence, indices = [], [], [], [], [], [], []
        cache = {}
        for face in mesh.polygons:
            if face.material_index != mat:
                continue
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for i in face.vertices:
                normal = face.normal
                if mat == THROAT_MATERIAL:
                    normal = normal.lerp(mesh.vertices[i].normal, .78).normalized()
                key = (i, tuple(round(k, 4) for k in normal))
                if key not in cache:
                    cache[key] = len(points)
                    p = verts[i]
                    points.append((p.x, p.z, -p.y))
                    normals.append((normal.x, normal.z, -normal.y))
                    uv.append((p[(axis + 1) % 3] / 0.32, p[(axis + 2) % 3] / 0.32))
                    colors.append([(c / 255) ** 2.2 for c in paint[i]])
                    w = [(joints[b], v) for b, v in weights[i].items() if v > 0]
                    assert 1 <= len(w) <= 4 and abs(sum(k for _, k in w) - 1) < 1e-5
                    w += [(0, 0)] * (4 - len(w))
                    ids.append([j for j, _ in w])
                    influence.append([k for _, k in w])
                indices.append(cache[key])
        assert 0 < len(points) < 65536
        attrs = {
            "POSITION": attribute(points, 5126, True),
            "NORMAL": attribute(normals, 5126),
            "COLOR_0": attribute(colors, 5126),
            "TEXCOORD_0": attribute(uv, 5126),
            "JOINTS_0": attribute(ids, 5121),
            "WEIGHTS_0": attribute(influence, 5126),
        }
        parts.append({"attributes": attrs, "indices": attribute(indices, 5123), "material": mat})
        if mat == THROAT_MATERIAL:
            deltas = [dilation[i] for i, _normal in cache]
            parts[-1]["targets"] = [{"POSITION": attribute([(d.x, d.z, -d.y) for d in deltas], 5126, True)}]
    # Keep the morph local to this small mesh, sharing the original skin.
    throat = parts.pop(THROAT_MATERIAL)
    g["meshes"] = [
        {"name": "RakerMask", "primitives": parts},
        {"name": "Throat", "primitives": [throat], "weights": [0], "extras": {"targetNames": ["Inhale"]}},
    ]
    rig_node = next(n for n in g["nodes"] if n["name"] == "Raker_Rig")
    rig_node["children"].append(len(g["nodes"]))
    g["nodes"].append({"name": "Throat", "mesh": 1, "skin": 0})
    g["buffers"] = [{"byteLength": len(blob)}]
    header = json.dumps(g, separators=(",", ":")).encode()
    header += b" " * (-len(header) % 4)
    OUTPUT.write_bytes(
        struct.pack("<4sIII4s", b"glTF", 2, len(blob) + len(header) + 28, len(header), b"JSON")
        + header
        + struct.pack("<I4s", len(blob), b"BIN\0")
        + blob
    )
    print(OUTPUT, len(mesh.polygons), "triangles")


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(SOURCE))
rig = bpy.data.objects["Raker_Rig"]
torso()
for side in ("_L", "_R"):
    limb(side, True)
    limb(side, False)
    glove(side)
hood()
lenses()
maw()
export(living_filter())
