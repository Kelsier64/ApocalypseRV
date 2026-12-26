"""Build the lighthouse giant: a 15 m figure whose head is a wartime air-defence searchlight, rigged and animated.

blender --background --factory-startup --python-exit-code 1 --python art_source/lighthouse_giant/build.py

Writes assets/models/lighthouse_giant/lighthouse_giant.glb. Pass "-- --blend <file>" to also keep the scene.
Blender axes: Z up, the front faces -Y, the giant's left side is +X, 1 unit = 1 m.
lighthouse_giant.gd holds the same STRIDES and STOMP_IMPACT.
"""
import argparse, math, random, sys
from pathlib import Path
import bmesh
import bpy
from mathutils import Matrix, Vector, noise
from mathutils.kdtree import KDTree

ROOT = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--glb", type=Path, default=ROOT / "assets/models/lighthouse_giant/lighthouse_giant.glb")
parser.add_argument("--blend", type=Path)
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
bpy.ops.wm.read_factory_settings(use_empty=True)
rng = random.Random(1941)
FPS = 30
TAU = math.tau
# Metres walked per cycle and seconds per cycle of each gait; both feet land once.
STRIDES = {"walk": 7.0, "chase": 12.0}
SECONDS = {"walk": 2.4, "chase": 1.3, "idle": 6.0, "turn": 2.0, "stomp": 3.0}
STOMP_IMPACT = 1.25

# ------------------------------------------------------------------ skeleton
LAMP = Vector((0.0, -0.42, 13.72))
BONES = {}  # name: (head, tail, parent, radius used for skinning)


def bone(name, head, tail, parent, radius):
    BONES[name] = (Vector(head), Vector(tail), parent, radius)


bone("root", (0, 0, 0), (0, 0, 0.6), None, 0.1)
bone("pelvis", (0, 0, 7.55), (0, 0.02, 8.2), "root", 0.5)
bone("spine_01", (0, 0.02, 8.2), (0, 0.12, 9.2), "pelvis", 0.36)
bone("spine_02", (0, 0.12, 9.2), (0, 0.2, 10.2), "spine_01", 0.42)
bone("spine_03", (0, 0.2, 10.2), (0, 0.02, 11.35), "spine_02", 0.55)
bone("neck_01", (0, 0.02, 11.35), (0, -0.3, 11.95), "spine_03", 0.24)
bone("neck_02", (0, -0.3, 11.95), (0, -0.42, 12.5), "neck_01", 0.22)
bone("yoke", (0, -0.42, 12.5), (0, -0.42, 13.1), "neck_02", 0.3)
bone("lamp", LAMP, LAMP + Vector((0, -1, 0)), "yoke", 0.5)  # Its axis is the beam.
FINGERS = {"index": -0.2, "middle": -0.065, "ring": 0.07, "little": 0.19}
for side, s in (("L", 1), ("R", -1)):
    bone("clavicle." + side, (0.18 * s, 0.08, 11.15), (0.92 * s, 0.1, 11.2), "spine_03", 0.24)
    bone("upper_arm." + side, (0.92 * s, 0.1, 11.2), (1.28 * s, 0.32, 7.85), "clavicle." + side, 0.24)
    bone("forearm." + side, (1.28 * s, 0.32, 7.85), (1.22 * s, -0.12, 4.7), "upper_arm." + side, 0.19)
    bone("hand." + side, (1.22 * s, -0.12, 4.7), (1.2 * s, -0.2, 4.05), "forearm." + side, 0.17)
    for finger, across in FINGERS.items():
        a = Vector((1.2 * s, -0.2 + across, 4.05))
        long = {"index": 0.95, "middle": 1.05, "ring": 1.0, "little": 0.8}[finger]
        b = a + Vector((0.05 * s, across * 0.25, -long * 0.5))
        c = b + Vector((-0.1 * s, across * 0.1, -long * 0.5))
        bone("finger_%s_01.%s" % (finger, side), a, b, "hand." + side, 0.07)
        bone("finger_%s_02.%s" % (finger, side), b, c, "finger_%s_01.%s" % (finger, side), 0.05)
    a = Vector((1.17 * s, -0.34, 4.45))
    b = a + Vector((-0.08 * s, -0.26, -0.34))
    bone("finger_thumb_01." + side, a, b, "hand." + side, 0.08)
    bone("finger_thumb_02." + side, b, b + Vector((-0.06 * s, -0.04, -0.4)), "finger_thumb_01." + side, 0.06)
    bone("thigh." + side, (0.46 * s, 0.0, 7.6), (0.56 * s, -0.42, 4.15), "pelvis", 0.34)
    bone("shin." + side, (0.56 * s, -0.42, 4.15), (0.8 * s, 0.1, 0.62), "thigh." + side, 0.24)
    bone("foot." + side, (0.8 * s, 0.1, 0.62), (0.8 * s, 0.1, 0.02), "shin." + side, 0.3)

data = bpy.data.armatures.new("LighthouseRig")
rig = bpy.data.objects.new("LighthouseRig", data)
bpy.context.scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for name, (head, tail, parent, _r) in BONES.items():
    e = data.edit_bones.new(name)
    e.head, e.tail = head, tail
    if parent: e.parent = data.edit_bones[parent]
bpy.ops.object.mode_set(mode="OBJECT")
REST = {b.name: b.matrix_local.copy() for b in data.bones}

# ------------------------------------------------------------------ materials
MATERIALS = {}
for name, colour, rough, metal in (("Flesh", (0.5, 0.48, 0.43), 0.82, 0.0), ("Paint", (0.17, 0.2, 0.15), 0.62, 0.35),
                                   ("Steel", (0.2, 0.19, 0.18), 0.5, 0.8), ("Rubber", (0.03, 0.03, 0.032), 0.7, 0.0),
                                   ("LampGlass", (0.9, 0.95, 1.0), 0.15, 0.0)):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    shader = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*colour, 1)
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Metallic"].default_value = metal
    if name == "LampGlass":
        shader.inputs["Emission Color"].default_value = (0.86, 0.94, 1.0, 1)
        shader.inputs["Emission Strength"].default_value = 1.0
    MATERIALS[name] = m


# ------------------------------------------------------------------- meshes
def finish(bm, name, material, smooth=True):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(MATERIALS[material])
    o = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(o)
    for p in mesh.polygons: p.use_smooth = smooth
    return o


def apply(o, modifier):
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def along(a, b):
    """Rotation taking +Z onto a to b."""
    return (Vector(b) - Vector(a)).to_track_quat("Z", "Y").to_matrix().to_4x4()


def blob(bm, at, radii, turn=None):
    m = Matrix.Translation(Vector(at)) @ (turn or Matrix.Identity(4)) @ Matrix.Diagonal((*radii, 1))
    bmesh.ops.create_uvsphere(bm, u_segments=20, v_segments=14, radius=1, matrix=m)


def limb(bm, points):
    """A run of (point, radius) joined by tapered tubes and round joints."""
    for at, r in points: blob(bm, at, (r, r, r))
    for (a, ra), (b, rb) in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        bmesh.ops.create_cone(bm, cap_ends=True, segments=20, radius1=ra, radius2=rb, depth=(b - a).length,
                              matrix=Matrix.Translation((a + b) / 2) @ along(a, b))


def curve(points, count):
    """Catmull-Rom samples through the points."""
    pts = [Vector(p) for p in points]
    pts = [pts[0] * 2 - pts[1]] + pts + [pts[-1] * 2 - pts[-2]]
    out = []
    for i in range(count + 1):
        t = i / count * (len(pts) - 3)
        k = min(int(t), len(pts) - 4); t -= k
        a, b, c, d = pts[k:k + 4]
        out.append(((2 * b) + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3) * 0.5)
    return out


def cable(name, points, radius, count=24, sides=7, material="Rubber"):
    path = curve(points, count)
    bm = bmesh.new()
    rings = []
    for i, p in enumerate(path):
        ahead = path[min(i + 1, count)] - path[max(i - 1, 0)]
        turn = ahead.to_track_quat("Z", "Y").to_matrix()
        rings.append([bm.verts.new(p + turn @ Vector((math.cos(TAU * k / sides) * radius, math.sin(TAU * k / sides) * radius, 0))) for k in range(sides)])
    for r, q in zip(rings, rings[1:]):
        for k in range(sides): bm.faces.new((r[k], r[(k + 1) % sides], q[(k + 1) % sides], q[k]))
    bm.faces.new(rings[0]); bm.faces.new(rings[-1])
    return finish(bm, name, material)


def box(bm, at, size, turn=None, bevel=0.02):
    before = set(bm.verts)
    bmesh.ops.create_cube(bm, size=1, matrix=Matrix.Translation(Vector(at)) @ (turn or Matrix.Identity(4)) @ Matrix.Diagonal((*size, 1)))
    if bevel:
        fresh = set(v for v in bm.verts if v not in before)
        edges = [e for e in bm.edges if e.verts[0] in fresh]
        bmesh.ops.bevel(bm, geom=edges, offset=bevel, segments=1, affect="EDGES")


def tube(bm, a, b, r, r2=None, segments=20):
    a, b = Vector(a), Vector(b)
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=r, radius2=r if r2 is None else r2, depth=(b - a).length,
                          matrix=Matrix.Translation((a + b) / 2) @ along(a, b))


def lathe(bm, axis_at, profile, segments=40):
    """Turn (y, radius) around the lamp's Y axis; returns nothing, open ends stay open."""
    rings = []
    for y, r in profile:
        if r < 1e-4: rings.append([bm.verts.new(axis_at + Vector((0, y, 0)))])
        else: rings.append([bm.verts.new(axis_at + Vector((math.cos(TAU * k / segments) * r, y, math.sin(TAU * k / segments) * r))) for k in range(segments)])
    for a, b in zip(rings, rings[1:]):
        for k in range(segments):
            q = (k + 1) % segments
            if len(a) == 1: bm.faces.new((a[0], b[q], b[k]))
            elif len(b) == 1: bm.faces.new((a[k], a[q], b[0]))
            else: bm.faces.new((a[k], a[q], b[q], b[k]))


# Flesh: overlapping volumes fused by a voxel remesh, then creased along the limbs.
def fuse(bm, name, voxel, triangles, crease):
    o = finish(bm, name, "Flesh")
    m = o.modifiers.new("Fuse", "REMESH"); m.mode = "VOXEL"; m.voxel_size = voxel; m.use_smooth_shade = True
    apply(o, m)
    m = o.modifiers.new("Soften", "SMOOTH"); m.factor = 0.5; m.iterations = 4
    apply(o, m)
    for v in o.data.vertices:
        p = v.co
        sinew = noise.noise(Vector((p.x * 7, p.y * 7, p.z * 0.8))) * 0.6 + noise.noise(p * 2.3) * 0.5
        fold = noise.noise(Vector((p.x * 2, p.y * 2, p.z * 9))) * 0.3
        v.co = p + v.normal * (sinew + fold) * crease
    m = o.modifiers.new("Reduce", "DECIMATE"); m.use_collapse_triangulate = True
    m.ratio = min(1.0, triangles / max(1, sum(len(p.vertices) - 2 for p in o.data.polygons)))
    apply(o, m)
    for p in o.data.polygons: p.use_smooth = True
    return o


bm = bmesh.new()
blob(bm, (0, 0.02, 7.75), (0.6, 0.4, 0.5))
limb(bm, [((0, 0.02, 8.0), 0.4), ((0, 0.08, 8.8), 0.31), ((0, 0.14, 9.5), 0.38), ((0, 0.2, 10.2), 0.44)])
blob(bm, (0, 0.14, 10.45), (0.7, 0.5, 0.95))
blob(bm, (0, 0.34, 10.95), (0.62, 0.4, 0.5))  # The hunched back carries the generator.
for z in range(12):  # Vertebrae.
    t = z / 11
    blob(bm, (0, 0.38 + 0.36 * math.sin(t * 2.4), 8.1 + t * 3.1), (0.085, 0.12, 0.1))
for i in range(7):  # Ribs.
    z = 9.75 + i * 0.2
    wide = 0.66 - abs(i - 4) * 0.035
    for s in (1, -1):
        rib = [(s * math.sin(a) * wide * 1.02, 0.14 - math.cos(a) * 0.52, z - 0.16 * math.cos(a)) for a in (0.35, 0.8, 1.25, 1.7, 2.2)]
        limb(bm, [(p, 0.05) for p in rib])
limb(bm, [((0, 0.05, 11.2), 0.3), ((0, -0.3, 11.95), 0.2), ((0, -0.42, 12.55), 0.2)])
for s in (1, -1):
    limb(bm, [((0.12 * s, -0.36, 10.9), 0.06), ((0.1 * s, -0.42, 11.9), 0.06), ((0.12 * s, -0.52, 12.5), 0.05)])  # Neck sinews.
    limb(bm, [((0.1 * s, 0.02, 11.15), 0.2), ((0.9 * s, 0.1, 11.2), 0.25)])
    limb(bm, [((0.92 * s, 0.1, 11.2), 0.27), ((1.03 * s, 0.17, 10.2), 0.235), ((1.18 * s, 0.26, 8.8), 0.16), ((1.28 * s, 0.32, 7.85), 0.18),
              ((1.27 * s, 0.22, 7.1), 0.2), ((1.24 * s, 0.03, 5.8), 0.135), ((1.22 * s, -0.12, 4.7), 0.11)])
    blob(bm, (1.29 * s, 0.44, 7.85), (0.12, 0.12, 0.17))  # Elbow.
    limb(bm, [((0.46 * s, 0.0, 7.6), 0.42), ((0.5 * s, -0.1, 6.7), 0.36), ((0.54 * s, -0.3, 5.1), 0.24), ((0.56 * s, -0.42, 4.15), 0.23)])
    blob(bm, (0.56 * s, -0.58, 4.2), (0.19, 0.15, 0.26))  # Kneecap.
    limb(bm, [((0.56 * s, -0.42, 4.15), 0.22), ((0.61 * s, -0.17, 3.2), 0.24), ((0.71 * s, 0.0, 1.8), 0.15), ((0.8 * s, 0.1, 0.5), 0.15)])
    limb(bm, [((0.58 * s, -0.4, 3.8), 0.09), ((0.77 * s, -0.09, 1.0), 0.06)])  # Shinbone.
body = fuse(bm, "Body", 0.05, 17000, 0.05)

hands = []
for side, s in (("L", 1), ("R", -1)):
    bm = bmesh.new()
    limb(bm, [((1.225 * s, -0.08, 5.0), 0.12), ((1.22 * s, -0.12, 4.7), 0.12)])
    blob(bm, (1.21 * s, -0.17, 4.35), (0.1, 0.25, 0.36))
    for finger, across in FINGERS.items():
        a, b, _p, _r = BONES["finger_%s_01.%s" % (finger, side)]
        c = BONES["finger_%s_02.%s" % (finger, side)][1]
        limb(bm, [(Vector((1.21 * s, -0.17 + across * 0.8, 4.4)), 0.075), (a, 0.075), (b, 0.066), (b.lerp(c, 0.6), 0.048), (c, 0.03)])
        blob(bm, b, (0.075, 0.075, 0.08))
        tube(bm, b.lerp(c, 0.85), c + Vector((-0.02 * s, 0, -0.14)), 0.032, 0.006, 8)  # Nail.
    a, b, _p, _r = BONES["finger_thumb_01." + side]
    c = BONES["finger_thumb_02." + side][1]
    limb(bm, [((1.2 * s, -0.2, 4.6), 0.09), (a, 0.09), (b, 0.072), (c, 0.035)])
    hands.append(fuse(bm, "Hand_" + side, 0.022, 3200, 0.012))

parts = []  # (object, bone it is rigidly fixed to, or None to skin it like flesh)
# Head: the searchlight in its fork.
bm = bmesh.new()
tube(bm, (0, -0.42, 12.42), (0, -0.42, 12.62), 0.42, 0.42, 28)
tube(bm, (0, -0.42, 12.6), (0, -0.42, 12.74), 0.3, 0.26, 28)
box(bm, (0, -0.42, 12.36 + 0.42), (2.9, 0.34, 0.2), bevel=0.03)
for s in (1, -1):
    lean = Matrix.Rotation(0.0, 4, "Y")
    box(bm, (1.38 * s, -0.42, 13.26), (0.15, 0.32, 1.1), lean, 0.03)
    tube(bm, (1.2 * s, -0.42, 13.72), (1.54 * s, -0.42, 13.72), 0.24, 0.24, 24)
    tube(bm, (1.54 * s, -0.42, 13.72), (1.62 * s, -0.42, 13.72), 0.13, 0.1, 16)
    box(bm, (0.98 * s, -0.42, 12.9), (0.7, 0.12, 0.12), Matrix.Rotation(-0.6 * s, 4, "Y"), 0.02)
parts.append((finish(bm, "Fork", "Paint", False), "yoke"))
bm = bmesh.new()
lathe(bm, LAMP, [(-0.7, 1.05), (-0.74, 1.05), (-0.74, 1.17), (-0.6, 1.17), (-0.6, 1.1), (0.1, 1.1), (0.1, 1.14), (0.18, 1.14), (0.18, 1.1), (0.5, 1.08), (0.72, 0.92), (0.88, 0.62), (0.95, 0.3), (0.96, 0.0)], 48)
for k in range(12):  # Clamps on the front rim.
    a = TAU * (k + 0.5) / 12
    box(bm, LAMP + Vector((math.cos(a) * 1.19, -0.66, math.sin(a) * 1.19)), (0.09, 0.2, 0.1), Matrix.Rotation(-a, 4, "Y"), 0)
box(bm, LAMP + Vector((0, -0.12, 1.2)), (0.6, 0.62, 0.22), bevel=0.03)   # Vent housing.
for k in range(4): box(bm, LAMP + Vector((0, -0.32 + k * 0.14, 1.35)), (0.7, 0.07, 0.12), Matrix.Rotation(0.5, 4, "X"), 0)
box(bm, LAMP + Vector((0, -0.05, -1.14)), (0.5, 0.75, 0.24), bevel=0.03)  # Arc feed.
for s in (1, -1): tube(bm, LAMP + Vector((1.05 * s, 0, 0)), LAMP + Vector((1.26 * s, 0, 0)), 0.3, 0.26, 24)
ring = [LAMP + Vector((math.cos(TAU * k / 28) * 0.78, 1.14, math.sin(TAU * k / 28) * 0.78)) for k in range(28)]
for k in range(28): tube(bm, ring[k], ring[(k + 1) % 28], 0.03, 0.03, 6)  # Hand rail behind the drum.
for k in range(4):
    a = TAU * (k + 0.5) / 4
    tube(bm, LAMP + Vector((math.cos(a) * 0.78, 1.14, math.sin(a) * 0.78)), LAMP + Vector((math.cos(a) * 0.74, 0.75, math.sin(a) * 0.74)), 0.03, 0.03, 6)
parts.append((finish(bm, "Drum", "Paint", False), "lamp"))
bm = bmesh.new()
lathe(bm, LAMP, [(-0.66, 0.0), (-0.66, 1.06)], 48)
parts.append((finish(bm, "Lens", "LampGlass", False), "lamp"))
bm = bmesh.new()
for k in range(-4, 5):  # The upright bars of the front door.
    x = k * 0.225
    half = math.sqrt(max(0.0, 1.06 ** 2 - x * x))
    box(bm, LAMP + Vector((x, -0.71, 0)), (0.022, 0.05, half * 2), bevel=0)
box(bm, LAMP + Vector((0, -0.72, 0)), (2.1, 0.03, 0.05), bevel=0)
parts.append((finish(bm, "Bars", "Steel", False), "lamp"))

# Back: the lamp's generator, strapped on.
bm = bmesh.new()
box(bm, (0, 1.02, 10.45), (1.05, 0.62, 1.25), bevel=0.05)
box(bm, (0, 1.02, 11.14), (0.8, 0.46, 0.18), bevel=0.03)
for k in range(6): box(bm, (0, 1.36, 10.1 + k * 0.13), (0.8, 0.09, 0.05), Matrix.Rotation(0.5, 4, "X"), 0)
for s in (1, -1): tube(bm, (0.62 * s, 0.98, 9.95), (0.62 * s, 0.98, 10.85), 0.17, 0.17, 18)
tube(bm, (0.36, 1.2, 11.1), (0.36, 1.3, 11.95), 0.075, 0.075, 12)
parts.append((finish(bm, "Generator", "Paint", False), "spine_03"))
bm = bmesh.new()
for s in (1, -1):
    path = curve([(0.42 * s, 0.72, 11.0), (0.5 * s, 0.3, 11.52), (0.42 * s, -0.32, 11.1), (0.34 * s, -0.46, 10.4), (0.55 * s, 0.05, 9.75), (0.42 * s, 0.72, 9.95)], 26)
    for a, b in zip(path, path[1:]): box(bm, (a + b) / 2, (0.15, 0.035, (b - a).length + 0.03), along(a, b), 0)
parts.append((finish(bm, "Straps", "Rubber", False), "spine_03"))

# Feet: the levelling pads of the lamp's old carriage. Cuffs close the wrists.
for side, s in (("L", 1), ("R", -1)):
    bm = bmesh.new()
    at = Vector((0.8 * s, -0.12, 0))
    tube(bm, at + Vector((0, 0, 0.0)), at + Vector((0, 0, 0.1)), 0.74, 0.74, 32)
    tube(bm, at + Vector((0, 0, 0.1)), at + Vector((0, 0, 0.2)), 0.69, 0.54, 32)
    tube(bm, at + Vector((0, 0.18, 0.18)), (0.8 * s, 0.1, 0.72), 0.34, 0.22, 20)
    for k in range(8):
        a = TAU * k / 8
        out = Vector((math.cos(a), math.sin(a), 0))
        box(bm, at + out * 0.44 + Vector((0, 0.06, 0.25)), (0.5, 0.05, 0.2), Matrix.Rotation(a, 4, "Z") @ Matrix.Rotation(0.28, 4, "Y"), 0)
    parts.append((finish(bm, "Pad_" + side, "Steel", False), "foot." + side))
    bm = bmesh.new()
    a, b = Vector((1.227 * s, -0.09, 5.05)), Vector((1.221 * s, -0.115, 4.75))
    tube(bm, a, b, 0.19, 0.19, 20)
    tube(bm, a.lerp(b, 0.4), a.lerp(b, 0.6), 0.215, 0.215, 20)
    tube(bm, Vector((0.56 * s, -0.42, 4.6)), Vector((0.557 * s, -0.445, 4.45)), 0.3, 0.3, 20)
    cuff = finish(bm, "Cuff_" + side, "Steel", False)
    parts.append((cuff, None))

# Cables feed the lamp, wind round the waist and one forearm, and trail torn ends.
for points, r in (
        ([(-0.4, 0.95, 11.2), (-0.55, 0.75, 11.75), (-0.4, 0.4, 12.25), (-0.25, 0.0, 12.45), (-0.15, -0.2, 12.6)], 0.055),
        ([(0.2, 1.0, 11.2), (0.35, 0.8, 11.9), (0.3, 0.35, 12.3), (0.2, -0.1, 12.4), (0.15, -0.2, 12.6)], 0.045),
        ([(-0.1, 1.1, 11.2), (-0.2, 1.05, 12.0), (-0.1, 0.5, 12.55), (0.0, -0.05, 12.62)], 0.04)):
    parts.append((cable("Feed", points, r), None))
coil = [(math.cos(TAU * t / 10) * (0.45 + 0.02 * (t % 3)), 0.07 + math.sin(TAU * t / 10) * 0.42, 8.35 + t * 0.021 + 0.05 * math.sin(t)) for t in range(41)]
parts.append((cable("Coil", coil, 0.045, 170, 6), None))
wound = []
for t in range(37):
    f = t / 36
    c = Vector((1.28, 0.27, 7.45)).lerp(Vector((1.24, 0.03, 5.8)), f)
    r = 0.27 - 0.08 * f
    wound.append(c + Vector((math.cos(TAU * t / 8) * r, math.sin(TAU * t / 8) * r, 0)))
parts.append((cable("Wound", wound, 0.032, 150, 6), None))
parts.append((cable("TornA", [(0.42, 0.42, 8.4), (0.62, 0.55, 7.9), (0.6, 0.6, 7.0), (0.72, 0.62, 6.1)], 0.04), "pelvis"))
parts.append((cable("TornB", [(-0.35, 0.46, 8.5), (-0.4, 0.62, 7.8), (-0.55, 0.62, 7.0), (-0.5, 0.7, 5.5)], 0.045), "pelvis"))
parts.append((cable("TornC", [(1.4, 0.1, 5.8), (1.5, 0.05, 5.3), (1.46, 0.02, 4.4)], 0.032, 12), "forearm.L"))


# ------------------------------------------------------- UV, colour, weights
def nearest(p, head, tail):
    d = tail - head
    t = max(0.0, min(1.0, (p - head).dot(d) / d.length_squared))
    return (p - head - d * t).length


KIN = {n: {n} | ({b[2]} if b[2] else set()) | {c for c, k in BONES.items() if k[2] == n} for n, b in BONES.items()}
SKINNED = [n for n in BONES if n not in ("root", "lamp")]


def skin(o, only=None):
    groups = {}
    for v in o.data.vertices:
        distance = {n: nearest(v.co, BONES[n][0], BONES[n][1]) for n in SKINNED if only is None or n in only}
        first = min(distance, key=lambda n: distance[n] / BONES[n][3])
        weights = {}
        for n in KIN[first] & distance.keys():
            reach = max(BONES[first][3], 0.04)
            weights[n] = math.exp(-max(0.0, distance[n] ** 2 - distance[first] ** 2) / reach ** 2)
        top = sorted(weights.items(), key=lambda e: -e[1])[:4]
        total = sum(w for _n, w in top)
        for n, w in top:
            if w / total < 0.01: continue
            if n not in groups: groups[n] = o.vertex_groups.new(name=n)
            groups[n].add([v.index], w / total, "REPLACE")


def fix(o, name):
    o.vertex_groups.new(name=name).add(list(range(len(o.data.vertices))), 1.0, "REPLACE")


def dress(o, kind):
    """Box-projected UVs in metres and a vertex colour that multiplies the material."""
    mesh = o.data
    uv = mesh.uv_layers.new(name="UVMap")
    for p in mesh.polygons:
        n = p.normal
        axis = max(range(3), key=lambda i: abs(n[i]))
        for i in p.loop_indices:
            c = mesh.vertices[mesh.loops[i].vertex_index].co
            uv.data[i].uv = ((c.y, c.z), (c.x, c.z), (c.x, c.y))[axis]
    near = [[] for _ in mesh.vertices]
    for e in mesh.edges:
        a, b = e.vertices
        near[a].append(b); near[b].append(a)
    shade = mesh.color_attributes.new("Col", "BYTE_COLOR", "POINT")
    mesh.color_attributes.active_color = shade
    mesh.color_attributes.render_color_index = 0
    for v in mesh.vertices:
        p = v.co
        hollow = sum((mesh.vertices[k].co - p).normalized().dot(v.normal) for k in near[v.index]) / max(1, len(near[v.index]))
        blotch = noise.noise(p * 1.1 + Vector((3, 1, 7))) * 0.5 + noise.noise(p * 4.7) * 0.3
        if kind == "Flesh":
            tone = 0.74 + blotch * 0.28 - max(0.0, hollow) * 1.7 + max(0.0, -hollow) * 0.35
            soot = max(0.0, 1.0 - p.z / 3.2) * 0.5 + (max(0.0, 1.0 - (p.z - 3.0) / 2.2) * 0.75 if abs(p.x) > 0.95 else 0.0)
            tone *= 1.0 - min(0.72, soot)
            c = Vector((tone, tone * 0.985, tone * 0.95)).lerp(Vector((tone * 0.62, tone * 0.5, tone * 0.45)), max(0.0, noise.noise(p * 1.9)) * 0.55)
        elif kind in ("Paint", "Steel"):
            rust = max(0.0, noise.noise(p * 2.6) + noise.noise(p * 8) * 0.45 - 0.12)
            streak = max(0.0, noise.noise(Vector((p.x * 9, p.y * 9, p.z * 0.9))))
            tone = 0.95 + blotch * 0.3
            c = Vector((tone, tone, tone)).lerp(Vector((1.25, 0.62, 0.32)) * 0.62, min(1.0, rust * 1.7 + streak * 0.35))
        else:
            c = Vector((1, 1, 1)) * (0.8 + blotch * 0.3)
        shade.data[v.index].color = (*(max(0.02, min(1.0, x)) for x in c), 1)


skin(body, [n for n in SKINNED if not n.startswith(("finger", "hand"))])
for o, side in zip(hands, "LR"): skin(o, [n for n in SKINNED if n.endswith("." + side) and n.startswith(("finger", "hand", "forearm"))])
for o, name in parts:
    if name: fix(o, name)
    elif o.name.startswith("Cuff"): skin(o, [n for n in SKINNED if n.startswith(("forearm", "thigh"))])
    else: skin(o, [n for n in SKINNED if not n.startswith(("finger", "hand", "thigh"))])
flesh = [body] + hands
for o in flesh: dress(o, "Flesh")
for o, _name in parts: dress(o, o.data.materials[0].name)


def join(objects, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects: o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    objects[0].name = objects[0].data.name = name
    return objects[0]


lamp_glass = [o for o, _n in parts if o.name.startswith("Lens")]
machine = [o for o, _n in parts if o not in lamp_glass]
meshes = [join(flesh, "Flesh"), join(machine, "Machine"), join(lamp_glass, "LampGlass")]
for o in meshes:
    m = o.modifiers.new("Rig", "ARMATURE"); m.object = rig
    o.parent = rig
    print("MESH", o.name, sum(len(p.vertices) - 2 for p in o.data.polygons), "triangles")

# ----------------------------------------------------------------- animation
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
ORDER = list(BONES)
short = []


def turn(axis, degrees): return Matrix.Rotation(math.radians(degrees), 3, axis)


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def keyed(t, keys):
    """Smooth steps between (time, value) keys; values are floats or Vectors."""
    if t <= keys[0][0]: return keys[0][1]
    for (a, va), (b, vb) in zip(keys, keys[1:]):
        if t <= b: return va + (vb - va) * smooth((t - a) / (b - a))
    return keys[-1][1]


def hinge(direction, pole):
    d = direction.normalized()
    side = d.cross(pole).normalized()
    m = Matrix((side, d, side.cross(d)))
    return m.transposed()


def two_bone(G, H, upper, lower, end, target, pole):
    """Point the two bones so the end joint reaches the target, bending toward the pole."""
    a, b = BONES[lower][0] - BONES[upper][0], BONES[end][0] - BONES[lower][0]
    la, lb = a.length, b.length
    reach = target - H[upper]
    far = la + lb - 0.004
    if reach.length > far:
        short.append(reach.length - far)
        reach = reach.normalized() * far
    d = reach.length
    axis = reach / d
    pole = (pole - axis * pole.dot(axis)).normalized()
    along_axis = (la * la - lb * lb + d * d) / (2 * d)
    knee = H[upper] + axis * along_axis + pole * math.sqrt(max(0.0, la * la - along_axis ** 2))
    rest_axis = (a + b).normalized()
    rest_pole = (a - rest_axis * a.dot(rest_axis)).normalized()
    G[upper] = hinge(knee - H[upper], pole) @ hinge(a, rest_pole).transposed()
    H[lower] = knee
    G[lower] = hinge(H[upper] + reach - knee, pole) @ hinge(b, rest_pole).transposed()
    H[end] = H[upper] + reach


def solve(pose):
    """pose: hip (offset), turns {bone: 3x3 in model axes on top of its parent}, feet {side: (ankle offset, 3x3, knee direction)}."""
    G, H = {}, {}
    for name in ORDER:
        head, _tail, parent, _r = BONES[name]
        part, _dot, side = name.partition(".")
        if part == "thigh":
            offset, tilt, pole = pose["feet"][side]
            H[name] = H[parent] + G[parent] @ (head - BONES[parent][0])
            two_bone(G, H, name, "shin." + side, "foot." + side, BONES["foot." + side][0] + offset, pole)
            G["foot." + side] = tilt
        elif part in ("shin", "foot"): continue
        elif parent is None:
            G[name], H[name] = Matrix.Identity(3), Vector(head)
        else:
            H[name] = H[parent] + G[parent] @ (head - BONES[parent][0])
            if name == "pelvis": H[name] += pose.get("hip", Vector())
            G[name] = G[parent] @ pose["turns"].get(name, Matrix.Identity(3))
    out = {}
    world = {}
    for name in ORDER:
        world[name] = Matrix.Translation(H[name]) @ (G[name] @ REST[name].to_3x3()).to_4x4()
        parent = BONES[name][2]
        base = (world[parent] @ REST[parent].inverted() if parent else Matrix.Identity(4)) @ REST[name]
        out[name] = base.inverted() @ world[name]
    return out


def curl(turns, side, amount, spread=0.0):
    """Fingers close toward the thigh; negative opens them. amount in degrees."""
    s = 1 if side == "L" else -1
    for i, finger in enumerate(FINGERS):
        turns["finger_%s_01.%s" % (finger, side)] = turn(X, spread * (i - 1.5)) @ turn(Y, amount * s)
        turns["finger_%s_02.%s" % (finger, side)] = turn(Y, amount * 1.25 * s)
    turns["finger_thumb_01." + side] = turn(X, amount * 0.4) @ turn(Y, amount * 0.5 * s)
    turns["finger_thumb_02." + side] = turn(X, amount * 0.5)


def step(phase, stride, stance, lift, roll):
    """Ankle offset and tilt of one foot. It lands flat at phase 0 and keeps the ground's pace until it leaves."""
    phase %= 1.0
    front, back = stride * stance * 0.5, -stride * stance * 0.5
    if phase < stance:
        t = phase / stance
        heel = smooth((t - 0.72) / 0.28)
        forward = front + (back - front) * t
        up, tilt = heel * roll * 0.55, heel * roll * 32
    else:
        t = (phase - stance) / (1 - stance)
        # Hermite swing: leaves and lands at the ground's own speed, so nothing skids.
        pace = -stride * (1 - stance)
        h = lambda u: ((2 * u ** 3 - 3 * u ** 2 + 1) * back + (u ** 3 - 2 * u ** 2 + u) * pace + (3 * u ** 2 - 2 * u ** 3) * front + (u ** 3 - u ** 2) * pace)
        forward = h(t)
        up = lift * math.sin(math.pi * t) ** 1.5 + (1 - smooth(t / 0.45)) * roll * 0.55
        tilt = (1 - smooth(t / 0.5)) * roll * 32 - 12 * roll * math.sin(math.pi * smooth((t - 0.4) / 0.6))
    return Vector((0, -forward, up)), tilt


def gait(p, stride, stance, lift, roll, drop, lean, sway, swing, hands_open):
    feet, turns = {}, {}
    for side, offset, s in (("R", 0.0, -1), ("L", 0.5, 1)):
        place, tilt = step(p + offset, stride, stance, lift, roll)
        place.x = -0.1 * s
        feet[side] = (place, turn(X, tilt), Vector((0.05 * s, -1, 0)))
    c = math.cos(TAU * p)  # +1 when the right foot lands in front.
    hip = Vector((-sway * math.sin(TAU * (p + 0.02)), 0, -drop + 0.14 * drop * math.cos(TAU * 2 * (p - 0.18))))
    turns["pelvis"] = turn(X, lean * 0.35) @ turn(Z, 7 * c) @ turn(Y, 3.0 * math.sin(TAU * p))
    turns["spine_01"] = turn(X, lean * 0.3) @ turn(Z, -4 * c)
    turns["spine_02"] = turn(X, lean * 0.25) @ turn(Z, -5 * c) @ turn(Y, -2 * math.sin(TAU * p))
    turns["spine_03"] = turn(X, lean * 0.1) @ turn(Z, -4 * c)
    turns["neck_01"] = turn(X, -lean * 0.45) @ turn(Z, 3 * c)
    turns["neck_02"] = turn(X, -lean * 0.55) @ turn(Z, 3 * c)
    for side, s in (("R", -1), ("L", 1)):
        back = c * s * -1  # An arm swings against its own leg.
        lag = math.cos(TAU * (p - 0.06)) * s * -1
        turns["upper_arm." + side] = turn(X, swing * back - (30 if hands_open else 0) - lean * 0.6) @ turn(Y, -s * (7 if hands_open else 2))
        turns["forearm." + side] = turn(X, -(38 if hands_open else 7) - swing * 0.6 * max(0.0, -lag))
        turns["hand." + side] = turn(X, (26 if hands_open else 4) + 5 * lag)
        curl(turns, side, -10 if hands_open else 14, 9 if hands_open else 2)
    return {"hip": hip, "feet": feet, "turns": turns}


def walk(p): return gait(p, STRIDES["walk"], 0.62, 0.75, 0.6, 0.42, 9, 0.24, 13, False)
def chase(p): return gait(p, STRIDES["chase"], 0.44, 1.25, 1.0, 0.75, 24, 0.16, 20, True)


def stand(breath=0.0, sway=0.0):
    turns = {"spine_01": turn(X, 2.0), "spine_02": turn(X, 2 + breath), "spine_03": turn(X, 2 + breath * 1.4), "neck_01": turn(X, -3 - breath * 1.4), "neck_02": turn(X, -3 - breath), "pelvis": turn(Y, sway * 1.2)}
    for side, s in (("R", -1), ("L", 1)):
        turns["upper_arm." + side] = turn(X, 2 + breath) @ turn(Y, -s * 2.5)
        turns["forearm." + side] = turn(X, -6 - breath)
        turns["hand." + side] = turn(X, 5)
        curl(turns, side, 13 + breath * 2, 1)
    feet = {side: (Vector((0, 0, 0)), Matrix.Identity(3), Vector((0.05 * s, -1, 0))) for side, s in (("R", -1), ("L", 1))}
    return {"hip": Vector((sway * 0.07, 0, -0.12 - 0.02 * breath)), "feet": feet, "turns": turns}


def idle(p): return stand(math.sin(TAU * 2 * p), math.sin(TAU * p))


def shuffle(p):
    pose = stand(0.0, math.sin(TAU * p))
    pose["hip"] = Vector((-0.3 * math.sin(TAU * p), 0, -0.2))
    for side, offset, s in (("R", 0.0, -1), ("L", 0.5, 1)):
        t = (p + offset) % 1.0
        up = 0.45 * math.sin(math.pi * (t - 0.55) / 0.4) ** 2 if 0.55 < t < 0.95 else 0.0
        pose["feet"][side] = (Vector((0, 0, up)), turn(X, 8 * up), Vector((0.05 * s, -1, 0)))
    return pose


def stomp(p):
    """The right foot rises, hangs over the target and comes down; contact is at STOMP_IMPACT."""
    t = p * SECONDS["stomp"]
    pose = stand()
    turns = pose["turns"]
    hit = STOMP_IMPACT
    raised = keyed(t, [(0, 0.0), (hit - 0.35, 1.0), (hit - 0.17, 1.0), (hit, 0.0), (2.0, 0.0)])
    planted = keyed(t, [(hit - 0.2, 0.0), (hit, 1.0), (1.85, 1.0), (2.75, 0.0)])
    forward = keyed(t, [(0.1, 0.0), (hit - 0.3, 2.2), (hit, 2.5), (1.85, 2.5), (2.7, 0.0)])
    back_step = keyed(t, [(1.85, 0.0), (2.28, 0.6), (2.7, 0.0)])
    pose["hip"] = Vector((0.5 * keyed(t, [(0, 0.0), (0.5, 1.0), (hit - 0.1, 1.0), (hit + 0.1, 0.1), (2.2, 0.6), (2.9, 0.0)]),
                          -0.55 * planted + 0.1 * raised, -0.12 - 0.25 * raised - 0.62 * planted))
    pose["feet"]["R"] = (Vector((0.1 * (raised + planted), -forward, 4.3 * raised + back_step)), turn(X, -22 * raised + 14 * back_step), Vector((-0.08, -1, 0.15)))
    pose["feet"]["L"] = (Vector((0, 0, 0)), Matrix.Identity(3), Vector((0.12, -1, 0)))
    lean = -9 * raised + 26 * planted
    turns["pelvis"] = turn(X, lean * 0.3) @ turn(Y, 5 * raised) @ turn(Z, 6 * raised)
    turns["spine_01"] = turn(X, 2 + lean * 0.3)
    turns["spine_02"] = turn(X, 2 + lean * 0.35) @ turn(Z, -5 * raised)
    turns["spine_03"] = turn(X, 2 + lean * 0.3)
    turns["neck_01"] = turn(X, 10 * raised - 4 * planted)
    turns["neck_02"] = turn(X, 12 * raised - 4 * planted)
    for side, s in (("R", -1), ("L", 1)):
        turns["upper_arm." + side] = turn(X, 20 * raised * s + 26 * planted) @ turn(Y, -s * (2.5 + 24 * raised + 9 * planted))
        turns["forearm." + side] = turn(X, -6 - 30 * raised - 16 * planted)
        curl(turns, side, 13 - 26 * raised + 22 * planted, 8 * raised)
    return pose


CLIPS = {"idle": idle, "walk": walk, "chase": chase, "turn": shuffle, "stomp": stomp}
bpy.context.scene.render.fps = FPS
for b in rig.pose.bones: b.rotation_mode = "QUATERNION"
rig.animation_data_create()
for name, clip in CLIPS.items():
    frames = round(SECONDS[name] * FPS)
    short.clear()
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    slot = action.slots.new("OBJECT", rig.name)
    bag = action.layers.new("Base").strips.new(type="KEYFRAME").channelbag(slot, ensure=True)
    tracks = {n: [] for n in ORDER}
    for f in range(frames + 1):
        for n, m in solve(clip(f / frames)).items():
            q = m.to_quaternion()
            if tracks[n] and q.dot(tracks[n][-1][1]) < 0: q.negate()
            tracks[n].append((m.translation.copy(), q))
    for n, keys in tracks.items():
        for path, part, size in (("location", 0, 3), ("rotation_quaternion", 1, 4)):
            for i in range(size):
                c = bag.fcurves.new('pose.bones["%s"].%s' % (n, path), index=i)
                c.keyframe_points.add(frames + 1)
                c.keyframe_points.foreach_set("co", [v for f, k in enumerate(keys) for v in (f, k[part][i])])
                c.keyframe_points.foreach_set("interpolation", [1] * (frames + 1))
                c.update()
    print("CLIP %s %.2f s, legs short by at most %.3f m" % (name, frames / FPS, max(short, default=0.0)))
    rig.animation_data.action = action
    rig.animation_data.action_slot = slot
bpy.context.scene.frame_set(0)

args.glb = args.glb.resolve()
args.glb.parent.mkdir(parents=True, exist_ok=True)
for o in bpy.data.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(args.glb), export_format="GLB", use_selection=True, export_yup=True, export_animations=True,
    export_animation_mode="ACTIONS", export_force_sampling=True, export_optimize_animation_size=False, export_vertex_color="ACTIVE",
    export_skins=True, export_influence_nb=4, export_def_bones=False, export_extras=False, export_materials="EXPORT", export_image_format="NONE")
if args.blend: bpy.ops.wm.save_as_mainfile(filepath=str(args.blend.resolve()))
