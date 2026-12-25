"""Build the Overprint: printed player bodies fused into one mass.

blender --background --factory-startup --python-exit-code 1 --python art_source/overprint/build.py -- --out <dir> [--seed 7] [--render]
Blender axes: Z up, the front faces -Y, 1 unit = 1 m.
"""
import argparse, math, random, sys
from pathlib import Path
import bpy
from mathutils import Matrix, Vector, noise

ROOT = Path(__file__).resolve().parents[2]
PLAYER = ROOT / "assets/models/player_test_v020/player_export_test_v020.glb"
CORE_AT = Vector((0.0, 0.20, 1.32))
CORE_RADII = Vector((1.12, 1.28, 0.95))
PREY = Vector((0.0, -7.0, 1.5))  # Where the masks look.
HIP = 0.86  # Height of the hips on the standing player.

args = argparse.ArgumentParser()
args.add_argument("--out", type=Path, required=True)
args.add_argument("--seed", type=int, default=7)
args.add_argument("--render", action="store_true")
args = args.parse_args(sys.argv[sys.argv.index("--") + 1:])
rng = random.Random(args.seed)


def load_player():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(PLAYER))
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    rig.animation_data_clear()
    for bone in rig.pose.bones:
        bone.custom_shape = None
        bone.matrix_basis = Matrix()
    # Stretched limbs must not stretch the hands and feet they carry.
    for side in "LR":
        for name in ("forearm_", "hand_", "shin_", "foot_"):
            rig.data.bones[name + side].inherit_scale = "NONE"
    parts = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("PLAYER_")]
    for o in [o for o in bpy.data.objects if o.type == "MESH" and o not in parts]:
        bpy.data.objects.remove(o)
    return rig, parts


def aim(rig, name, direction, stretch=1.0):
    bone = rig.pose.bones[name]
    m = bone.matrix.copy()
    turn = m.col[1].to_3d().rotation_difference(direction)
    rot = (turn @ m.to_quaternion()).to_matrix().to_4x4()
    bone.matrix = Matrix.Translation(m.translation) @ rot @ Matrix.Diagonal((1, stretch, 1, 1))
    bpy.context.view_layer.update()


def reach(rig, upper, lower, target, bend, longest):
    """Two-bone reach. A limb that is too short is printed longer, up to the given factor."""
    head = rig.pose.bones[upper].head.copy()
    a, b = rig.data.bones[upper].length, rig.data.bones[lower].length
    span = target - head
    stretch = min(max(span.length * 1.06 / (a + b), 1.0), longest)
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
    k = 1.0 / math.sqrt(sum((d[i] / CORE_RADII[i]) ** 2 for i in range(3)))
    p = d * k
    n = Vector([p[i] / CORE_RADII[i] ** 2 for i in range(3)]).normalized()
    return CORE_AT + p, n


def jitter(amount):
    return Vector([rng.uniform(-amount, amount) for _ in range(3)])


def make_body(rig, parts, name, at, up, front, anchor=HIP, hands=(None, None), feet=(None, None), nod=(0, 0, 0), gaze=0.0, spine=None, echo=()):
    place = Matrix.Translation(at) @ frame(up, front) @ Matrix.Translation((0, -0.05, -anchor))
    back = place.inverted()
    for bone in rig.pose.bones:
        bone.matrix_basis = Matrix()
    bpy.context.view_layer.update()
    spine = (spine or Vector((rng.uniform(-0.25, 0.25), rng.uniform(-0.35, 0.15), 1))).normalized()
    aim(rig, "spine_01", spine)
    aim(rig, "neck_01", (Vector(nod) + Vector((0, 0, 1))).normalized())
    for side, hand, foot in zip("LR", hands, feet):
        out = 1 if side == "L" else -1
        if hand is not None:
            target = back @ hand
            reach(rig, "upper_arm_" + side, "forearm_" + side, target, back.to_3x3() @ Vector((0, 0, 1)) + Vector((out * 0.6, 0.2, 0)), 1.9)
            if hand.z < 0.2:  # A planted palm lies flat with the fingers pointing away from the mass.
                away = Vector((hand.x, hand.y, 0)).normalized() + Vector((0, 0, -0.25))
                aim(rig, "hand_" + side, (back.to_3x3() @ away).normalized())
        if foot is not None:
            reach(rig, "thigh_" + side, "shin_" + side, back @ foot, Vector((out * 0.3, -1, 0.2)), 1.5)
    if gaze > 0: look(rig, back @ (PREY + jitter(0.8)), gaze)
    graph = bpy.context.evaluated_depsgraph_get()
    copies = []
    # An echo is the same body printed again after the bed slipped.
    for slip in (Matrix(),) + tuple(echo):
        for part in parts:
            mesh = bpy.data.meshes.new_from_object(part.evaluated_get(graph))
            copy = bpy.data.objects.new(name + "_" + part.name, mesh)
            copy.matrix_world = slip @ place @ part.matrix_world
            bpy.context.scene.collection.objects.link(copy)
            copies.append(copy)
    with bpy.context.temp_override(active_object=copies[0], object=copies[0], selected_objects=copies, selected_editable_objects=copies):
        bpy.ops.object.join()
    copies[0].name = name
    return copies[0]


def layout(rig, parts):
    bodies = []
    def add(kind, *a, **k):
        bodies.append(make_body(rig, parts, "%s_%02d" % (kind, len(bodies)), *a, **k))
    ground = lambda x, y: Vector((x, y, 0.09))
    def slips(count, step, turn, pivot):
        """Each reprint shifts and turns a little further than the last."""
        spin = lambda k: Matrix.Translation(pivot) @ Matrix.Rotation(turn * k, 4, "Y") @ Matrix.Translation(-pivot)
        return [Matrix.Translation(step * k) @ spin(k) for k in range(1, count + 1)]
    # The crest: one torso printed six times across the top. Its masks fan out towards the prey.
    pivot = Vector((0.0, -1.12, 1.62))
    crest = Matrix.Rotation(-1.0, 4, "Y") @ Vector((0, 0, 1))
    add("Crest", pivot, crest + Vector((0, -0.25, 0)), Vector((0, -1, -0.15)), spine=Vector((0, -0.2, 1)), gaze=1.3,
        hands=(None, pivot + Vector((-1.15, -0.55, -0.15))), echo=slips(5, Vector((0.0, 0.03, 0)), 0.40, pivot))
    # The reach: an arm printed over and over on its way out of the door.
    p = Vector((0.55, -0.85, 1.02))
    add("Reach", p, Vector((0.25, -1, 0.0)), Vector((0, -0.3, -1)), gaze=1.3,
        hands=(p + Vector((-0.45, -1.45, 0.25)), p + Vector((0.65, -1.35, 0.1))), echo=slips(3, Vector((-0.03, -0.10, 0.085)), -0.16, p))
    # Front: torsos lean out of the mass, plant their hands and look up.
    for x, z in ((-0.80, 0.98), (-0.20, 0.72), (0.95, 0.80)):
        p, n = surface(Vector((x, -1.2, z - CORE_AT.z)))
        up = Vector((n.x * 0.6, -1, -0.25)) + jitter(0.12)
        hands = [ground(p.x + s * rng.uniform(0.35, 0.6), p.y - rng.uniform(0.75, 1.05)) for s in (1, -1)]
        add("Front", p - n * 0.05, up, Vector((0, -0.5, -1)), hands=hands, gaze=1.35)
    # Sides: the walkers. Their arms carry the weight.
    for s in (-1, 1):
        for y in (-0.75, -0.10, 0.55, 1.15):
            p, n = surface(Vector((s * 1.1, y - 0.2, -0.38 + rng.uniform(-0.08, 0.12))))
            up = Vector((s, (y - 0.2) * 0.4, -0.15)) + jitter(0.15)
            a = ground(p.x + s * rng.uniform(0.45, 0.65), p.y - rng.uniform(0.2, 0.45))
            b = ground(p.x + s * rng.uniform(0.45, 0.65), p.y + rng.uniform(0.2, 0.45))
            # Facing down, the left hand of a body leaning to +X lies toward +Y.
            add("Walker", p - n * 0.36, up, Vector((0, -0.25, -1)), hands=(b, a) if s > 0 else (a, b), gaze=1.1)
    # Back: legs that never learned to walk drag behind.
    for x, z in ((-0.65, 0.70), (0.45, 0.62), (0.0, 1.15), (0.70, 1.35), (-0.55, 1.55)):
        p, n = surface(Vector((x, 1.2, z - CORE_AT.z)))
        up = Vector((-x * 0.4, -1, 0.25)) + jitter(0.2)
        feet = [Vector((x + s * rng.uniform(0.1, 0.35), p.y + rng.uniform(0.5, 0.85), 0.16 if z < 1 else z - rng.uniform(0.2, 0.6))) for s in (1, -1)]
        add("Drag", p + n * 0.02, up, Vector((rng.uniform(-0.3, 0.3), 0, rng.choice((-1, 1)))), feet=feet)
    # Shell: bodies printed across the surface until none of the core shows.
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
        for limb in hands + feet: limb.z = max(limb.z, 0.12)
        add("Shell", p - n * rng.uniform(0.02, 0.12) - tangent * 0.1, tangent + n * rng.uniform(0.0, 0.35), face, hands=hands, feet=feet,
            gaze=0.9 if p.y < 0.3 and rng.random() < 0.75 else 0.0)
    return bodies


def melt(bodies):
    """One continuous skin over the bodies: the same silhouettes, smoothed by decades of reprinting."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, location=CORE_AT)
    core = bpy.context.object
    core.scale = CORE_RADII * 0.94
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for v in core.data.vertices:
        v.co *= 1 + 0.16 * noise.noise(v.co * 1.7 + Vector((args.seed, 0, 0)))
    copies = [core]
    for body in bodies:
        c = body.copy()
        c.data = body.data.copy()
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    with bpy.context.temp_override(active_object=core, object=core, selected_objects=copies, selected_editable_objects=copies):
        bpy.ops.object.join()
    core.name = "Core"
    core.data.materials.clear()
    m = core.modifiers.new("Melt", "REMESH"); m.mode = "VOXEL"; m.voxel_size = 0.035
    m = core.modifiers.new("Relax", "SMOOTH"); m.factor = 0.5; m.iterations = 14
    m = core.modifiers.new("Reduce", "DECIMATE"); m.ratio = 0.22
    bpy.context.view_layer.objects.active = core
    for name in ("Melt", "Relax", "Reduce"):
        bpy.ops.object.modifier_apply(modifier=name)
    core.data.polygons.foreach_set("use_smooth", [True] * len(core.data.polygons))
    core.data.materials.append(wax())
    stain(core, bodies)
    return core


SUIT = Vector((0.026, 0.066, 0.040))
HOOD = Vector((0.33, 0.29, 0.22))
BOOT = Vector((0.018, 0.019, 0.021))
STOCK = Vector((0.19, 0.155, 0.115))
RAW = Vector((0.085, 0.022, 0.018))


def stain(core, bodies):
    """The melted skin takes the colour of whatever was printed there, thinning to bare stock and raw seams."""
    verts, polys, tones = [], [], []
    for body in bodies:
        base = len(verts)
        verts += [v.co.copy() for v in body.data.vertices] if body.matrix_world == Matrix() else [body.matrix_world @ v.co for v in body.data.vertices]
        names = [m.name for m in body.data.materials]
        for f in body.data.polygons:
            polys.append([base + i for i in f.vertices])
            name = names[f.material_index]
            high = "Mask" in name
            tones.append(HOOD if high else BOOT if "Leather" in name or "Rubber" in name else SUIT)
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromPolygons(verts, polys)
    layer = core.data.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    mean = [Vector() for _ in core.data.vertices]
    count = [0] * len(mean)
    for e in core.data.edges:
        a, b = e.vertices
        for i, j in ((a, b), (b, a)):
            mean[i] += core.data.vertices[j].co; count[i] += 1
    for v in core.data.vertices:
        _, _, face, gap = tree.find_nearest(v.co)
        tone = tones[face]
        n = noise.fractal(v.co * 2.6 + Vector((3.1, args.seed, 0)), 1.0, 2.0, 4)
        bare = min(max((gap - 0.03) / 0.06 + n * 0.8, 0), 1)
        seam = (mean[v.index] / max(count[v.index], 1) - v.co).dot(v.normal)  # Positive in a crease.
        raw = min(max(seam * 90 + n * 0.5 - 0.1, 0), 1)
        c = tone.lerp(STOCK, bare).lerp(RAW, raw)
        layer.data[v.index].color = (*c, 1)


def wax():
    """Print stock: pale, slightly translucent, laid down in horizontal lines."""
    mat = bpy.data.materials.new("OVERPRINT_Stock")
    mat.use_nodes = True
    n, l = mat.node_tree.nodes, mat.node_tree.links
    p = next(x for x in n if x.type == "BSDF_PRINCIPLED")
    p.inputs["Roughness"].default_value = 0.42
    pos = n.new("ShaderNodeNewGeometry")
    wave = n.new("ShaderNodeTexWave"); wave.bands_direction = "Z"; wave.inputs["Scale"].default_value = 34; wave.inputs["Distortion"].default_value = 1.2
    tint = n.new("ShaderNodeVertexColor"); tint.layer_name = "Color"
    bump = n.new("ShaderNodeBump"); bump.inputs["Strength"].default_value = 0.35; bump.inputs["Distance"].default_value = 0.005
    l.new(pos.outputs["Position"], wave.inputs["Vector"])
    l.new(tint.outputs[0], p.inputs["Base Color"])
    l.new(wave.outputs[0], bump.inputs["Height"]); l.new(bump.outputs[0], p.inputs["Normal"])
    return mat


def preview(rig, parts, objects):
    """What the player sees: a flashlight at eye height, a 3 x 3.5 m doorway behind, a player for scale."""
    scene = bpy.context.scene
    scale = make_body(rig, parts, "ScalePlayer", Vector((2.75, -0.6, HIP)), Vector((0, 0, 1)), Vector((-0.4, -1, 0)))
    concrete = bpy.data.materials.new("Concrete"); concrete.use_nodes = True
    next(x for x in concrete.node_tree.nodes if x.type == "BSDF_PRINCIPLED").inputs["Base Color"].default_value = (0.2, 0.2, 0.19, 1)
    for at, size in (((0, 0, -0.05), (14, 14, 0.1)), ((-4.25, 2.6, 2), (5.5, 0.3, 4)), ((4.25, 2.6, 2), (5.5, 0.3, 4)), ((0, 2.6, 3.75), (3, 0.3, 0.5))):
        bpy.ops.mesh.primitive_cube_add(size=1, location=at)
        o = bpy.context.object; o.scale = size; o.data.materials.append(concrete)
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1280, 800
    scene.view_settings.view_transform = "AgX"
    world = bpy.data.worlds.new("W"); scene.world = world; world.use_nodes = True
    sky = next(x for x in world.node_tree.nodes if x.type == "BACKGROUND")
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam")); scene.collection.objects.link(cam); scene.camera = cam
    torch = bpy.data.objects.new("Torch", bpy.data.lights.new("Torch", "SPOT")); scene.collection.objects.link(torch)
    torch.data.spot_size = math.radians(55); torch.data.spot_blend = 0.6; torch.data.shadow_soft_size = 0.05
    key = bpy.data.objects.new("Key", bpy.data.lights.new("Key", "AREA")); scene.collection.objects.link(key)
    key.data.size = 4; key.location = (-3, -5, 6); key.rotation_euler = (Vector((0, 0, 1)) - key.location).to_track_quat("-Z", "Y").to_euler()
    shots = (("front", (0.0, -6.8, 1.6), (0, 0, 1.25), 28, False), ("three_quarter", (-4.6, -4.8, 2.1), (0, 0, 1.1), 28, False),
             ("back", (4.4, 5.2, 2.6), (0, 0, 1.1), 28, False), ("torch", (0.4, -5.0, 1.6), (0, 0, 1.3), 24, True))
    for name, eye, look, lens, dark in shots:
        cam.location = eye; cam.data.lens = lens
        cam.rotation_euler = (Vector(look) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        torch.location = Vector(eye) + Vector((0.25, 0, -0.25)); torch.rotation_euler = cam.rotation_euler
        torch.data.energy = 420 if dark else 0
        key.location.y = 5 if name == "back" else -5
        key.rotation_euler = (Vector((0, 0, 1)) - key.location).to_track_quat("-Z", "Y").to_euler()
        key.data.energy = 0 if dark else 700
        sky.inputs[1].default_value = 0.0 if dark else 0.35
        scale.hide_render = dark
        for o in bpy.data.objects:
            if o.type == "MESH" and o.data.materials and o.data.materials[0] == concrete and o.location.y > 2:
                o.hide_render = name == "back"
        scene.render.filepath = str(args.out / (name + ".png"))
        bpy.ops.render.render(write_still=True)


args.out = args.out.resolve()
args.out.mkdir(parents=True, exist_ok=True)
rig, parts = load_player()
bodies = layout(rig, parts)
core = melt(bodies)
low = [min(v.co.z for v in o.data.vertices) for o in (core,)]
corners = [o.matrix_world @ v.co for o in bodies + [core] for v in o.data.vertices]
size = [(round(min(c[i] for c in corners), 2), round(max(c[i] for c in corners), 2)) for i in range(3)]
print("OVERPRINT bodies", len(bodies), "core triangles", sum(len(p.vertices) - 2 for p in core.data.polygons), "bounds", size)
bpy.ops.wm.save_as_mainfile(filepath=str(args.out / "overprint.blend"))
if args.render:
    preview(rig, parts, bodies + [core])
