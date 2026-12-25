"""Build the Overprint: printed player bodies fused into one mass, rigged and split into modules.

blender --background --factory-startup --python-exit-code 1 --python art_source/overprint/build.py -- --out <work dir> [--seed 7]
Blender axes: Z up, the front faces -Y, 1 unit = 1 m. animate.py adds the clips and exports the GLB.
"""
import argparse, json, math, random, sys
from pathlib import Path
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
PLAYER = ROOT / "assets/models/player_test_v020/player_export_test_v020.glb"
CORE_AT = Vector((0.0, 0.20, 1.32))
CORE_RADII = Vector((1.12, 1.28, 0.95))
PREY = Vector((0.0, -7.0, 1.5))  # Where the masks look.
HIP = 0.86  # Height of the hips on the standing player.
# Player parts worth their triangles at this size, and the share each keeps.
KEEP = {"PLAYER_Mesh": 0.30, "PLAYER_Skin_Hood": 0.22, "PLAYER_Skin_Mask": 0.6, "PLAYER_Skin_MaskStrap": 0.4,
        "PLAYER_Skin_Collar": 0.35, "PLAYER_Skin_Pockets": 0.25}
# The mass moves as a 3 x 3 grid of sections, so a doorway can press the sides in one row at a time.
GRID_X = (-0.98, 0.0, 0.98)
GRID_Y = (-0.80, 0.20, 1.15)
SUIT, HOOD, BOOT = Vector((0.026, 0.038, 0.027)), Vector((0.17, 0.145, 0.105)), Vector((0.016, 0.017, 0.019))
STOCK, RAW = Vector((0.115, 0.092, 0.068)), Vector((0.042, 0.013, 0.011))

args = argparse.ArgumentParser()
args.add_argument("--out", type=Path, required=True)
args.add_argument("--seed", type=int, default=7)
args = args.parse_args(sys.argv[sys.argv.index("--") + 1:])
rng = random.Random(args.seed)


class Player:
    """The reduced player as arrays, posed by its own rig."""

    def __init__(self):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(PLAYER))
        self.rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
        self.rig.animation_data_clear()
        for side in "LR":  # Stretched limbs must not stretch the hands and feet they carry.
            for name in ("forearm_", "hand_", "shin_", "foot_"):
                self.rig.data.bones[name + side].inherit_scale = "NONE"
        self.names = [b.name for b in self.rig.data.bones]
        rest, faces, uvs, tones, masks, weights = [], [], [], [], [], []
        for part, ratio in KEEP.items():
            o = bpy.data.objects[part]
            for m in list(o.modifiers): o.modifiers.remove(m)
            m = o.modifiers.new("Reduce", "DECIMATE"); m.ratio = ratio; m.use_collapse_triangulate = True
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier="Reduce")
            groups = {g.index: g.name for g in o.vertex_groups}
            base = len(rest)
            for v in o.data.vertices:
                rest.append(o.matrix_world @ v.co)
                row = np.zeros(len(self.names))
                for g in v.groups: row[self.names.index(groups[g.group])] = g.weight
                weights.append(row / max(row.sum(), 1e-6))
            uv = o.data.uv_layers[0].data
            for f in o.data.polygons:
                material = o.data.materials[f.material_index].name
                faces.append([base + i for i in f.vertices])
                uvs.append([tuple(uv[i].uv) for i in f.loop_indices])
                masks.append("Mask_Pure" in material)
                tones.append(HOOD if "Hood" in part or masks[-1] else BOOT if "Leather" in material or "Rubber" in material else SUIT)
        self.rest = np.array(rest)
        self.weights = np.array(weights)
        self.faces, self.uvs, self.tones, self.masks = faces, uvs, tones, masks
        for o in [o for o in bpy.data.objects if o.type == "MESH"]:
            bpy.data.objects.remove(o)

    def share(self, *prefixes):
        return self.weights[:, [i for i, n in enumerate(self.names) if n.startswith(prefixes)]].sum(axis=1)

    def posed(self, place):
        """Linear skinning of the current pose, moved into the mass."""
        rest = np.c_[self.rest, np.ones(len(self.rest))]
        out = np.zeros((len(rest), 3))
        for i, name in enumerate(self.names):
            m = np.array(place @ self.rig.pose.bones[name].matrix @ self.rig.data.bones[name].matrix_local.inverted())
            out += self.weights[:, i:i + 1] * (rest @ m.T)[:, :3]
        return out


class Print:
    """One printed body: its surface, the joints of its limbs and which of them stay loose."""

    def __init__(self, name, module, co, joints, loose, age):
        self.name, self.module, self.co, self.joints, self.loose, self.age = name, module, co, joints, loose, age
        self.hold = min(((x, y) for x in range(3) for y in range(3)),
                        key=lambda c: (GRID_X[c[0]] - joints["hip"].x) ** 2 + (GRID_Y[c[1]] - joints["hip"].y) ** 2)


def aim(rig, name, direction, stretch=1.0):
    bone = rig.pose.bones[name]
    m = bone.matrix.copy()
    turn = m.col[1].to_3d().rotation_difference(direction)
    rot = (turn @ m.to_quaternion()).to_matrix().to_4x4()
    bone.matrix = Matrix.Translation(m.translation) @ rot @ Matrix.Diagonal((1, stretch, 1, 1))
    bpy.context.view_layer.update()


def reach(rig, upper, lower, target, bend, longest, slack):
    """Two-bone reach. A limb that is too short is printed longer, up to the given factor."""
    head = rig.pose.bones[upper].head.copy()
    a, b = rig.data.bones[upper].length, rig.data.bones[lower].length
    span = target - head
    stretch = min(max(span.length * slack / (a + b), 1.0), longest)
    a, b = a * stretch, b * stretch
    d = min(max(span.length, 0.12), (a + b) * 0.995)
    along = span.normalized()
    side = bend - along * bend.dot(along)
    side = side.normalized() if side.length > 1e-4 else along.orthogonal().normalized()
    x = (a * a - b * b + d * d) / (2 * d)
    elbow = head + along * x + side * math.sqrt(max(a * a - x * x, 0.0))
    aim(rig, upper, (elbow - head).normalized(), stretch)
    aim(rig, lower, (head + along * d - elbow).normalized(), stretch)


def look(rig, target, limit):
    """Turn the head so the mask faces a point, as far as the neck allows."""
    bone = rig.pose.bones["head"]
    m = bone.matrix.copy()
    rest = rig.data.bones["head"].matrix_local.to_3x3().inverted() @ Vector((0, -1, 0))
    turn = (m.to_3x3() @ rest).rotation_difference((target - m.translation).normalized())
    if turn.angle > limit: turn.angle = limit
    bone.matrix = Matrix.Translation(m.translation) @ (turn @ m.to_quaternion()).to_matrix().to_4x4()
    bpy.context.view_layer.update()


def frame(up, front):
    """The player stands along +Z and faces -Y."""
    z = up.normalized()
    y = -(front - z * front.dot(z)).normalized()
    return Matrix((y.cross(z), y, z)).transposed().to_4x4()


def surface(direction):
    d = direction.normalized()
    p = d / math.sqrt(sum((d[i] / CORE_RADII[i]) ** 2 for i in range(3)))
    n = Vector([p[i] / CORE_RADII[i] ** 2 for i in range(3)]).normalized()
    return CORE_AT + p, n


def jitter(amount):
    return Vector([rng.uniform(-amount, amount) for _ in range(3)])


def make_body(player, prints, kind, module, at, up, front, hands=(None, None), feet=(None, None), gaze=0.0, spine=None, echo=(), loose="", age=None):
    """loose names the limbs that get their own bones: h(ead), a(rms), l(egs)."""
    rig = player.rig
    place = Matrix.Translation(at) @ frame(up, front) @ Matrix.Translation((0, -0.05, -HIP))
    back = place.inverted()
    for bone in rig.pose.bones: bone.matrix_basis = Matrix()
    bpy.context.view_layer.update()
    aim(rig, "spine_01", (spine or Vector((rng.uniform(-0.25, 0.25), rng.uniform(-0.35, 0.15), 1))).normalized())
    for side, hand, foot in zip("LR", hands, feet):
        out = 1 if side == "L" else -1
        if hand is not None:
            planted = hand.z < 0.2
            bend = back.to_3x3() @ Vector((0, 0, 1)) + Vector((out * 0.6, 0.2, 0))
            reach(rig, "upper_arm_" + side, "forearm_" + side, back @ hand, bend, 2.7, 1.42 if planted else 1.06)
            if planted:  # A planted palm lies flat with the fingers pointing away from the mass.
                away = Vector((hand.x, hand.y, 0)).normalized() + Vector((0, 0, -0.14))
                aim(rig, "hand_" + side, (back.to_3x3() @ away).normalized())
        if foot is not None:
            reach(rig, "thigh_" + side, "shin_" + side, back @ foot, Vector((out * 0.3, -1, 0.2)), 1.5, 1.06)
    if gaze > 0: look(rig, back @ (PREY + jitter(0.8)), gaze)
    local = {"hip": Vector((0, 0.05, HIP)), "neck": rig.pose.bones["neck_02"].head.copy(), "crown": rig.pose.bones["head"].head + rig.pose.bones["head"].y_axis * 0.2}
    for s in "LR":
        for key, bone in (("shoulder", "upper_arm_"), ("elbow", "forearm_"), ("wrist", "hand_"), ("knuckle", "middle_01_"), ("groin", "thigh_"), ("knee", "shin_"), ("ankle", "foot_")):
            local[key + s] = rig.pose.bones[bone + s].head.copy()
        local["toe" + s] = rig.pose.bones["foot_" + s].tail.copy()
    age = rng.uniform(0.35, 1.0) if age is None else age
    # An echo is the same body printed again after the bed slipped.
    for slip in (Matrix(),) + tuple(echo):
        world = slip @ place
        prints.append(Print("%s%02d" % (kind, len(prints)), module, player.posed(world), {k: world @ v for k, v in local.items()}, loose, age))


def layout(player):
    prints = []
    add = lambda *a, **k: make_body(player, prints, *a, **k)
    ground = lambda x, y: Vector((x, y, 0.13))

    def slips(count, step, turn, pivot):
        """Each reprint shifts and turns a little further than the last."""
        spin = lambda k: Matrix.Translation(pivot) @ Matrix.Rotation(turn * k, 4, "Y") @ Matrix.Translation(-pivot)
        return [Matrix.Translation(step * k) @ spin(k) for k in range(1, count + 1)]
    # The crest: one torso printed six times across the top. Its masks fan out towards the prey.
    pivot = Vector((0.0, -1.12, 1.62))
    crest = Matrix.Rotation(-1.0, 4, "Y") @ Vector((0, 0, 1))
    add("crest", "Crest", pivot, crest + Vector((0, -0.25, 0)), Vector((0, -1, -0.15)), spine=Vector((0, -0.2, 1)), gaze=1.3,
        hands=(None, pivot + Vector((-1.10, -0.55, -0.15))), echo=slips(5, Vector((0.0, 0.03, 0)), 0.40, pivot), loose="hr")
    # The reach: an arm printed over and over on its way out of the door.
    p = Vector((0.55, -0.85, 1.02))
    add("reach", "Reach", p, Vector((0.25, -1, 0.0)), Vector((0, -0.3, -1)), gaze=1.3,
        hands=(p + Vector((-0.45, -1.45, 0.25)), p + Vector((0.65, -1.35, 0.1))), echo=slips(3, Vector((-0.03, -0.10, 0.085)), -0.16, p))
    # Front: torsos lean out of the mass, plant their hands and look up.
    for x, z in ((-0.80, 0.98), (-0.20, 0.72), (0.95, 0.80)):
        p, n = surface(Vector((x, -1.2, z - CORE_AT.z)))
        up = Vector((n.x * 0.6, -1, -0.25)) + jitter(0.12)
        hands = [ground(p.x + s * rng.uniform(0.35, 0.6), p.y - rng.uniform(0.75, 1.05)) for s in (1, -1)]
        add("front", "Limbs", p - n * 0.05, up, Vector((0, -0.5, -1)), hands=hands, gaze=1.35, loose="ha")
    # Sides: the walkers. Their arms carry the weight.
    for s in (-1, 1):
        for y in (-0.75, -0.10, 0.55, 1.15):
            p, n = surface(Vector((s * 1.1, y - 0.2, -0.38 + rng.uniform(-0.08, 0.12))))
            up = Vector((s, (y - 0.2) * 0.4, -0.15)) + jitter(0.15)
            a = ground(p.x + s * rng.uniform(0.45, 0.65), p.y - rng.uniform(0.2, 0.45))
            b = ground(p.x + s * rng.uniform(0.45, 0.65), p.y + rng.uniform(0.2, 0.45))
            # Facing down, the left hand of a body leaning to +X lies toward +Y.
            add("walker", "Limbs", p - n * 0.36, up, Vector((0, -0.25, -1)), hands=(b, a) if s > 0 else (a, b), gaze=1.1, loose="ha")
    # Back: legs that never learned to walk drag behind.
    for x, z in ((-0.65, 0.70), (0.45, 0.62), (0.0, 1.15), (0.70, 1.35), (-0.55, 1.55)):
        p, n = surface(Vector((x, 1.2, z - CORE_AT.z)))
        up = Vector((-x * 0.4, -1, 0.25)) + jitter(0.2)
        feet = [Vector((x + s * rng.uniform(0.1, 0.35), p.y + rng.uniform(0.5, 0.85), 0.25 if z < 1 else z - rng.uniform(0.2, 0.6))) for s in (1, -1)]
        add("drag", "Limbs", p + n * 0.02, up, Vector((rng.uniform(-0.3, 0.3), 0, rng.choice((-1, 1)))), feet=feet, loose="l" if z < 1 else "")
    # Shell: bodies printed across the surface until none of the core shows. A hidden group leaves only its melted shape.
    shell = 26
    for i in range(shell):
        angle = i * 2.39996 + rng.uniform(-0.3, 0.3)
        h = -0.45 + 1.42 * (i + 0.5) / shell
        r = math.sqrt(max(1 - h * h, 0))
        p, n = surface(Vector((math.cos(angle) * r * CORE_RADII.x, math.sin(angle) * r * CORE_RADII.y, h * CORE_RADII.z)))
        tangent = n.cross(jitter(1)).normalized()
        if p.y < 0 and tangent.y > 0: tangent = -tangent  # On the front half the heads lead.
        face = n if rng.random() < 0.7 else -n
        side = tangent.cross(n)
        hands = [p + tangent * rng.uniform(0.2, 0.85) + side * s * rng.uniform(0.3, 0.6) + n * rng.uniform(-0.05, 0.28) for s in (1, -1)]
        if side.dot(frame(tangent, face).col[0].to_3d()) < 0: hands.reverse()
        feet = [p - tangent * rng.uniform(0.45, 0.7) + side * s * rng.uniform(0.1, 0.35) - n * 0.12 for s in (1, -1)]
        for limb in hands + feet: limb.z = max(limb.z, 0.25)
        gazes = p.y < 0.3 and rng.random() < 0.75
        add("shell", "Shell%d" % (i % 5), p - n * rng.uniform(0.02, 0.12) - tangent * 0.1, tangent + n * rng.uniform(0.0, 0.35), face, hands=hands, feet=feet,
            gaze=0.9 if gazes else 0.0, loose="h" if gazes else "")
    # Joined: where the player ends up. Hidden until a death puts them there, and still clean. They hang out of
    # the front at eye height, over everything older, so whoever it chases sees them first.
    for i, (at, up, reach) in enumerate((((-0.08, -1.42, 1.02), (0.0, -0.62, 1), 0.62), ((-0.66, -1.40, 0.98), (-0.36, -0.66, 1), 0.55), ((0.58, -1.34, 1.30), (0.40, -0.72, 1), 0.55))):
        at, up = Vector(at), Vector(up).normalized()
        chest = at + up * 0.45
        # Facing the prey, a body's left hand lies toward +X.
        hands = [chest + Vector((s * rng.uniform(0.34, 0.46) + at.x * 0.25, -reach - rng.uniform(0.0, 0.15), rng.uniform(-0.12, 0.22))) for s in (1, -1)]
        add("joined", "Joined%d" % i, at, up, Vector((0, -1, -0.2)), hands=hands, gaze=1.2, spine=Vector((0, -0.1, 1)), loose="ha", age=0.0)
    return prints


def mesh_object(name, verts, faces):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(v) for v in verts], [], faces)
    o = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(o)
    return o


def loose_share(player, p):
    """How much of each vertex belongs to a limb that moves on its own."""
    share = np.zeros(len(player.rest))
    if "h" in p.loose: share += player.share("head", "neck_02")
    for flag, side in (("a", "LR"), ("r", "R")):
        if flag in p.loose:
            for s in side: share += player.share(*[n for n in player.names if n.endswith("_" + s) and n.startswith(("upper_arm", "forearm", "hand", "index", "middle", "ring", "pinky", "thumb"))])
    if "l" in p.loose: share += player.share("thigh", "shin", "foot")
    return share


def melt(player, prints):
    """One continuous skin over the bodies: the same silhouettes, smoothed by decades of reprinting. Loose limbs stay out."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, location=(0, 0, 0))
    ball = bpy.context.object
    verts, faces = [], [list(f.vertices) for f in ball.data.polygons]
    for v in ball.data.vertices:
        c = Vector([v.co[i] * CORE_RADII[i] * 0.94 for i in range(3)])
        verts.append(CORE_AT + c * (1 + 0.16 * noise.noise(c * 1.7 + Vector((args.seed, 0, 0)))))
    bpy.data.objects.remove(ball)
    for p in prints:
        if p.module.startswith("Joined"): continue
        loose = loose_share(player, p) > 0.5
        base = len(verts)
        verts += [tuple(c) for c in p.co]
        faces += [[base + i for i in f] for f in player.faces if not all(loose[i] for i in f)]
    core = mesh_object("OVERPRINT_Core", verts, faces)
    m = core.modifiers.new("Melt", "REMESH"); m.mode = "VOXEL"; m.voxel_size = 0.035
    m = core.modifiers.new("Relax", "SMOOTH"); m.factor = 0.5; m.iterations = 14
    m = core.modifiers.new("Reduce", "DECIMATE"); m.ratio = 0.17
    bpy.context.view_layer.objects.active = core
    for name in ("Melt", "Relax", "Reduce"): bpy.ops.object.modifier_apply(modifier=name)
    # Bubbles inside the remesh and slivers from the reduction are not part of the skin.
    mesh = bmesh.new(); mesh.from_mesh(core.data)
    left, parts = set(mesh.verts), []
    while left:
        stack, part = [left.pop()], []
        while stack:
            v = stack.pop(); part.append(v)
            for e in v.link_edges:
                other = e.other_vert(v)
                if other in left: left.remove(other); stack.append(other)
        parts.append(part)
    largest = max(parts, key=len)
    bmesh.ops.delete(mesh, geom=[v for part in parts if part is not largest for v in part], context="VERTS")
    bmesh.ops.dissolve_degenerate(mesh, dist=1e-4, edges=mesh.edges[:])
    bmesh.ops.triangulate(mesh, faces=mesh.faces[:])
    mesh.to_mesh(core.data); mesh.free()
    core.data.validate()
    return core


def finish(o, colors, extra, uv=None):
    """Smooth shading, colour, and a second UV with the age of the print and the height it was printed at."""
    mesh = o.data
    if "Color" not in mesh.color_attributes: mesh.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    mesh.color_attributes["Color"].data.foreach_set("color", np.c_[colors, np.ones(len(colors))].ravel())
    first = mesh.uv_layers.new(name="Atlas")
    second = mesh.uv_layers.new(name="Print")
    loops = np.empty(len(mesh.loops), dtype=int); mesh.loops.foreach_get("vertex_index", loops)
    if uv is not None: first.data.foreach_set("uv", np.array(uv).ravel())
    second.data.foreach_set("uv", extra[loops].ravel())
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.color_attributes.active_color = mesh.color_attributes["Color"]


def stain(player, prints, core):
    """The melted skin takes the colour of whatever was printed there, thinning to bare stock and raw seams."""
    verts, faces, tones = [], [], []
    for p in prints:
        if p.module.startswith("Joined"): continue
        base = len(verts)
        verts += [tuple(c) for c in p.co]
        faces += [[base + i for i in f] for f in player.faces]
        tones += player.tones
    tree = BVHTree.FromPolygons(verts, faces)
    count = len(core.data.vertices)
    mean, near = [Vector() for _ in range(count)], [0] * count
    for e in core.data.edges:
        a, b = e.vertices
        for i, j in ((a, b), (b, a)): mean[i] += core.data.vertices[j].co; near[i] += 1
    colors, extra = np.zeros((count, 3)), np.zeros((count, 2))
    for v in core.data.vertices:
        _, _, face, gap = tree.find_nearest(v.co)
        n = noise.fractal(v.co * 2.6 + Vector((3.1, args.seed, 0)), 1.0, 2.0, 4)
        bare = min(max((gap - 0.03) / 0.06 + n * 0.8, 0), 1)
        seam = (mean[v.index] / max(near[v.index], 1) - v.co).dot(v.normal)  # Positive in a crease.
        raw = min(max(seam * 90 + n * 0.5 - 0.1, 0), 1)
        c = tones[face].lerp(STOCK, bare).lerp(RAW, raw)
        colors[v.index] = [math.sqrt(x) for x in c]  # Dark tones survive 8 bits as square roots; the shader squares them.
        extra[v.index] = (1.0, v.co.z)
    finish(core, colors, extra)


def grid_weights(co):
    """Bilinear shares of the nine sections: four at most, as glTF allows."""
    def split(value, stops):
        i = 0 if value < stops[1] else 1
        t = min(max((value - stops[i]) / (stops[i + 1] - stops[i]), 0), 1)
        t = t * t * (3 - 2 * t)
        return ((i, 1 - t), (i + 1, t))
    return {section(x, y): a * b for x, a in split(co.x, GRID_X) for y, b in split(co.y, GRID_Y) if a * b > 0.001}


def section(x, y):
    return "mass_" + "fmb"[y] + "rcl"[x]  # The mass faces -Y, so its own left is +X.


def bind(o, rows):
    groups = {}
    for i, row in enumerate(rows):
        top = sorted(row.items(), key=lambda r: -r[1])[:4]
        total = sum(w for _, w in top)
        for name, w in top:
            if w / total > 0.004: groups.setdefault(name, []).append((i, w / total))
    for name, entries in groups.items():
        g = o.vertex_groups.new(name=name)
        for i, w in entries: g.add([i], w, "REPLACE")


def holder(p):
    return {"Crest": "crest", "Reach": "reach"}.get(p.module) or section(*p.hold)


def rows_for(player, p):
    """Player weights folded onto the bones this print has."""
    index = {}
    for n in player.names:
        bone = holder(p)
        if "h" in p.loose and n in ("head", "neck_02"): bone = p.name + "_head"
        side = n[-1]
        if n[-2:] in ("_L", "_R"):
            arm = "a" in p.loose or ("r" in p.loose and side == "R")
            if arm and n.startswith("upper_arm"): bone = p.name + "_upper_" + side
            elif arm and n.startswith("forearm"): bone = p.name + "_fore_" + side
            elif arm and not n.startswith(("clavicle", "thigh", "shin", "foot")): bone = p.name + "_hand_" + side
            elif "l" in p.loose and n.startswith("thigh"): bone = p.name + "_thigh_" + side
            elif "l" in p.loose and n.startswith("shin"): bone = p.name + "_shin_" + side
            elif "l" in p.loose and n.startswith("foot"): bone = p.name + "_foot_" + side
        index[n] = bone
    rows = []
    for w in player.weights:
        row = {}
        for i in np.nonzero(w > 0.002)[0]: row[index[player.names[i]]] = row.get(index[player.names[i]], 0) + w[i]
        rows.append(row)
    return rows


def inside(tree, at):
    """Odd crossings in most directions. The nearest normal alone misjudges points beside thin folds."""
    votes = 0
    for way in (Vector((0.31, 0.17, 0.94)), Vector((-0.87, 0.41, 0.27)), Vector((0.23, -0.93, 0.29))):
        way, start, hits = way.normalized(), at.copy(), 0
        while hits < 64:
            hit = tree.ray_cast(start, way)[0]
            if hit is None: break
            hits += 1
            start = hit + way * 1e-4
        votes += hits % 2
    return votes >= 2


def modules(player, prints, core):
    """Joins the visible part of every print into one mesh per module."""
    tree = BVHTree.FromPolygons([v.co.copy() for v in core.data.vertices], [list(f.vertices) for f in core.data.polygons])
    out = {}
    for p in prints:
        group = out.setdefault(p.module, {"co": [], "faces": [], "uv": [], "mask": [], "color": [], "extra": [], "rows": []})
        depth = np.zeros(len(p.co))
        for i, c in enumerate(p.co):
            gap = tree.find_nearest(Vector(c))[3]
            depth[i] = -gap if inside(tree, Vector(c)) else gap
        faces = [k for k, f in enumerate(player.faces) if not all(depth[i] < -0.012 for i in f)]
        used = sorted({i for k in faces for i in player.faces[k]})
        remap = {i: len(group["co"]) + j for j, i in enumerate(used)}
        rows = rows_for(player, p)
        for i in used:
            c = Vector(p.co[i])
            n = noise.fractal(c * 4.0 + Vector((args.seed, 7.7, 0)), 1.0, 2.0, 4)
            close = min(max(1 - depth[i] / 0.14, 0), 1)
            fresh = 0.25 if p.age == 0 else 1.0
            grime = (0.22 + n * 0.55 + close * 0.45 + max(0.45 - c.z, 0) * 1.1) * fresh
            wet = (close ** 3 * 0.9 + n * 0.5 - 0.35) * (0.6 if p.age == 0 else 1.0)
            wax = (min(max(1 - depth[i] / 0.05, 0), 1) + n * 0.9 - 0.35) * fresh
            group["co"].append(c)
            group["color"].append([min(max(x, 0), 1) for x in (grime, wet, wax)])
            group["extra"].append((p.age, player.rest[i][2]))
            group["rows"].append(rows[i])
        for k in faces:
            group["faces"].append([remap[i] for i in player.faces[k]])
            group["uv"] += player.uvs[k]
            group["mask"].append(player.masks[k])
    body = bpy.data.materials.new("OVERPRINT_Body")
    mask = bpy.data.materials.new("OVERPRINT_Mask")
    objects = []
    for name, g in sorted(out.items()):
        o = mesh_object("OVERPRINT_" + name, g["co"], g["faces"])
        o.data.materials.append(body); o.data.materials.append(mask)
        o.data.polygons.foreach_set("material_index", [int(m) for m in g["mask"]])
        finish(o, np.array(g["color"]), np.array(g["extra"]), g["uv"])
        bind(o, g["rows"])
        objects.append(o)
    return objects


def skeleton(prints):
    """Bones start where the joints ended up, so the built pose is the rest pose. Limb records drive animate.py."""
    data = bpy.data.armatures.new("OVERPRINT_Rig")
    rig = bpy.data.objects.new("OVERPRINT_Rig", data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")

    def bone(name, head, tail, parent=None):
        b = data.edit_bones.new(name)
        b.head, b.tail = head, tail if (tail - head).length > 0.01 else head + Vector((0, 0, 0.05))
        b.parent = data.edit_bones[parent] if parent else None
    up = Vector((0, 0, 0.3))
    bone("root", Vector(), up)
    for x in range(3):
        for y in range(3):
            at = Vector((GRID_X[x], GRID_Y[y], 1.2))
            bone(section(x, y), at, at + up, "root")
    bone("crest", Vector((0, -0.7, 1.7)), Vector((0, -0.7, 2.1)), "mass_fc")
    bone("reach", Vector((0.55, -0.8, 1.05)), Vector((0.55, -1.2, 1.1)), "mass_fc")
    limbs, heads = [], []
    for p in prints:
        j, hold = p.joints, holder(p)
        if "h" in p.loose:
            bone(p.name + "_head", j["neck"], j["crown"], hold)
            heads.append(p.name + "_head")
        for s in "LR":
            if "a" in p.loose or ("r" in p.loose and s == "R"):
                names = [p.name + k + s for k in ("_upper_", "_fore_", "_hand_")]
                points = [j[k + s] for k in ("shoulder", "elbow", "wrist", "knuckle")]
            elif "l" in p.loose:
                names = [p.name + k + s for k in ("_thigh_", "_shin_", "_foot_")]
                points = [j[k + s] for k in ("groin", "knee", "ankle", "toe")]
            else: continue
            parent = hold
            for i, name in enumerate(names):
                bone(name, points[i], points[i + 1], parent)
                parent = name
            limbs.append({"kind": p.name[:-2], "bones": names, "hold": hold})
    bpy.ops.object.mode_set(mode="OBJECT")
    rig["limbs"] = json.dumps(limbs)
    rig["heads"] = json.dumps(heads)
    return rig


args.out = args.out.resolve()
args.out.mkdir(parents=True, exist_ok=True)
player = Player()
prints = layout(player)
core = melt(player, prints)
stain(player, prints, core)
core.data.materials.append(bpy.data.materials.new("OVERPRINT_Core"))
fan = [p for p in prints if p.module == "Reach"]
rows = []
for v in core.data.vertices:
    row = grid_weights(v.co)
    # The web between the repeated arms belongs to the reach, fading into the mass at its root.
    away = min(max((-0.95 - v.co.y) / 0.45, 0), 1)
    gap = min(np.abs(p.co - np.array(v.co)).sum(axis=1).min() for p in fan) if away > 0 else 1
    pull = away * min(max(1.6 - gap / 0.12, 0), 1)
    if pull > 0: row = {k: w * (1 - pull) for k, w in row.items()} | {"reach": pull}
    rows.append(row)
bind(core, rows)
objects = [core] + modules(player, prints, core)
bpy.data.objects.remove(player.rig)
rig = skeleton(prints)
for o in objects:
    o.parent = rig
    m = o.modifiers.new("Rig", "ARMATURE"); m.object = rig
total = 0
for o in objects:
    n = sum(len(f.vertices) - 2 for f in o.data.polygons); total += n
    print("OVERPRINT", o.name, n)
print("OVERPRINT prints", len(prints), "triangles", total, "bones", len(rig.data.bones))
bpy.ops.wm.save_as_mainfile(filepath=str(args.out / "overprint.blend"))
