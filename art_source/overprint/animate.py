"""Author the Overprint's in-place clips on the rig from build.py and export the GLB.

blender --background --factory-startup <work dir>/overprint.blend --python-exit-code 1 --python art_source/overprint/animate.py -- --glb assets/models/overprint/<part>.glb
Planted hands are solved per frame. In crawl_loop and charge_loop a planted hand moves back at exactly the speed the clip is meant for.
"""
import argparse, json, math, random, sys
from pathlib import Path
import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 30
CRAWL_SPEED, CHARGE_SPEED, SQUEEZE_SPEED = 1.6, 8.8, 0.9  # Metres per second.
HALF_DOOR = 1.32  # Loose hands stay inside this half width while squeezing through a 3 m doorway.
args = argparse.ArgumentParser()
args.add_argument("--glb", type=Path, required=True)
args = args.parse_args(sys.argv[sys.argv.index("--") + 1:])
rig = bpy.data.objects["OVERPRINT_Rig"]
bones = rig.data.bones
limbs, heads = json.loads(rig["limbs"]), json.loads(rig["heads"])
rest = {b.name: b.matrix_local.copy() for b in bones}
parent = {b.name: b.parent.name if b.parent else None for b in bones}
order = [b.name for b in bones]  # Parents come first.
MASS = {n: ("rcl".index(n[-1]) - 1, "fmb".index(n[-2]) - 1) for n in order if n.startswith("mass_")}
rng = random.Random(3)
missed = []  # How far planted hands fall short of their mark, for the printed check.
dice = {n: [rng.random() for _ in range(6)] for n in order}
dice.setdefault("reach", [0.0] * 6)  # Only heads have one.
for limb in limbs:
    limb["points"] = [rest[n].translation.copy() for n in limb["bones"]]
    limb["planted"] = limb["points"][2].z < 0.3 and limb["kind"] in ("walker", "front")


def wobble(name, u, k=0, rate=1):
    """Smooth noise in -1..1 that closes over a loop, with u running from 0 to 1."""
    a, b = dice[name][k % 6], dice[name][(k + 1) % 6]
    return 0.65 * math.sin(math.tau * (rate * u + a)) + 0.35 * math.sin(math.tau * (rate * 2 * u + b))


def swing(name, m, euler):
    at = m.translation
    turn = Quaternion((0, 0, 1), euler[2]) @ Quaternion((1, 0, 0), euler[0]) @ Quaternion((0, 1, 0), euler[1])
    return Matrix.Translation(at) @ turn.to_matrix().to_4x4() @ Matrix.Translation(-at) @ m


def toward(m, direction):
    turn = m.col[1].to_3d().rotation_difference(direction)
    return Matrix.Translation(m.translation) @ (turn @ m.to_quaternion()).to_matrix().to_4x4()


def solve(state):
    """state: move {bone: Vector}, turn {bone: euler}, hand {upper bone: wrist target}. Returns basis matrices."""
    pose = {}
    relative = {n: rest[parent[n]].inverted() @ rest[n] if parent[n] else rest[n] for n in order}
    solved = {b: limb for limb in limbs for b in limb["bones"]}
    for n in order:
        m = pose[parent[n]] @ relative[n] if parent[n] else rest[n].copy()
        if n in state["move"]: m = Matrix.Translation(state["move"][n]) @ m
        if n in state["turn"]: m = swing(n, m, state["turn"][n])
        limb = solved.get(n)
        target = state["hand"].get(limb["bones"][0]) if limb else None
        if target is not None:
            upper, fore, hand = limb["bones"]
            if n == upper:
                a, b = (limb["points"][1] - limb["points"][0]).length, (limb["points"][2] - limb["points"][1]).length
                head, span = m.translation.copy(), target - m.translation
                d = min(max(span.length, abs(a - b) + 0.02), (a + b) * 0.998)
                along = span.normalized()
                line = (limb["points"][2] - limb["points"][0]).normalized()
                bend = limb["points"][1] - limb["points"][0]
                bend = bend - line * bend.dot(line) + Vector((0, 0, 0.05))
                bend = (bend - along * bend.dot(along)).normalized()
                x = (a * a - b * b + d * d) / (2 * d)
                limb["elbow"] = head + along * x + bend * math.sqrt(max(a * a - x * x, 0))
                limb["wrist"] = head + along * d
                if limb["planted"]: missed.append((limb["wrist"] - target).length)
                m = toward(m, (limb["elbow"] - head).normalized())
            elif n == fore:
                m = toward(m, (limb["wrist"] - m.translation).normalized())
            elif limb["planted"]:  # The palm keeps its angle to the floor.
                m = Matrix.Translation(m.translation) @ rest[n].to_quaternion().to_matrix().to_4x4()
        pose[n] = m
    return {n: relative[n].inverted() @ (pose[parent[n]].inverted() @ pose[n] if parent[n] else pose[n]) for n in order}


def blank():
    return {"move": {n: Vector() for n in MASS}, "turn": {}, "hand": {}}


def breathe(s, u, depth, rate=1):
    for n, (x, y) in MASS.items():
        w = math.sin(math.tau * (rate * u + 0.13 * y + 0.07 * x)) * depth
        s["move"][n] += Vector((x * w, y * w * 0.6, w * 0.7))


def walk(s, u, cycles, stroke, duty, lift, rows=0.33):
    """Hands step in a wave from back to front, the two sides half a step apart."""
    for limb in limbs:
        if not limb["planted"]: continue
        name, at = limb["bones"][0], limb["points"][2]
        phase = (u * cycles + (0.5 if at.x > 0 else 0.0) + at.y * rows + dice[name][0] * 0.18) % 1.0
        if phase < duty: y, z = stroke * (phase / duty - 0.5), 0.0
        else:
            k = (phase - duty) / (1 - duty)
            y, z = stroke * (0.5 - k * k * (3 - 2 * k)), lift * math.sin(math.pi * k)
        s["hand"][name] = at + Vector((0, y, z))


def loose(s, u, reach, shift=Vector(), rate=1):
    """The raised arms and trailing legs."""
    for limb in limbs:
        if limb["planted"]: continue
        n = limb["bones"][0]
        k, follow, rise = {"crest": (1, 1, 1), "joined": (0.8, 0.4, 1)}.get(limb["kind"], (0.4, 0, 0.3))
        s["hand"][n] = limb["points"][2] + shift * follow \
            + Vector((wobble(n, u, 0, rate), wobble(n, u, 2, rate), wobble(n, u, 4, rate) * rise)) * reach * k


def sleep(u):
    s = blank(); breathe(s, u, 0.035)
    for n, (x, y) in MASS.items(): s["move"][n] += Vector((x * 0.06, y * 0.05, -0.26 + 0.03 * abs(x)))
    for h in heads: s["turn"][h] = (0.55 + 0.05 * wobble(h, u), 0.25 * (dice[h][1] - 0.5), 0.5 * (dice[h][2] - 0.5))
    walk(s, 0, 1, 0, 0.99, 0)
    loose(s, u, 0.03, Vector((-0.1, -0.35, -0.75)))
    s["turn"]["reach"] = (0.42, 0, 0)
    return s


def listen(u):
    """Dead still, until every mask turns at once."""
    s = blank(); breathe(s, u, 0.012, 2)
    ease = lambda a, b: min(max((u - a) / (b - a), 0), 1) ** 2 * (3 - 2 * min(max((u - a) / (b - a), 0), 1))
    yaw = 0.62 * ease(0.30, 0.335) - 1.15 * ease(0.60, 0.64) + 0.53 * ease(0.90, 0.97)
    for h in heads: s["turn"][h] = (0.03 * wobble(h, u, 1), 0.10 * yaw, yaw)
    walk(s, 0, 1, 0, 0.99, 0); loose(s, u, 0.02)
    s["turn"]["reach"] = (0.03 * wobble("reach", u), 0, 0.05 * wobble("reach", u, 2))
    return s


def feel(u):
    """Lost the sound: the hands search the floor and the air."""
    s = blank(); breathe(s, u, 0.02, 2)
    for h in heads: s["turn"][h] = (0.10 * wobble(h, u, 1), 0.12 * wobble(h, u, 3), 0.30 * wobble(h, u, 0))
    walk(s, 0, 1, 0, 0.99, 0); loose(s, u, 0.30, Vector((0.05, -0.30, -0.25)))
    for limb in limbs:
        n = limb["bones"][0]
        if limb["planted"] and (limb["kind"] == "front" or dice[n][3] > 0.55):  # The rest keep it standing.
            pat = abs(math.sin(math.tau * (3 * u + dice[n][1])))
            s["hand"][n] = limb["points"][2] + Vector((0.24 * wobble(n, u, 0), 0.20 * wobble(n, u, 2), 0.13 * pat))
    s["turn"]["reach"] = (0.20 * wobble("reach", u, 1), 0, 0.42 * math.sin(math.tau * u))
    return s


def crawl(u):
    s = blank(); breathe(s, u, 0.02, 4)
    for n, (x, y) in MASS.items(): s["move"][n] += Vector((0.05 * math.sin(math.tau * 2 * u + y), 0, 0.03 * math.sin(math.tau * (4 * u + 0.2 * y))))
    for h in heads: s["turn"][h] = (0.06 * wobble(h, u, 1, 2), 0.06 * wobble(h, u, 3, 2), 0.16 * wobble(h, u, 0))
    walk(s, u, CRAWL["cycles"], CRAWL["stroke"], CRAWL["duty"], 0.16); loose(s, u, 0.10, Vector((0, -0.15, -0.1)), 2)
    s["turn"]["reach"] = (0.07 * wobble("reach", u), 0, 0.12 * wobble("reach", u, 2))
    return s


def charge(u):
    s = blank()
    for n, (x, y) in MASS.items():
        s["move"][n] += Vector((0.05 * math.sin(math.tau * (2 * u + 0.15 * y)), -0.10 * (1 - abs(y)) - 0.05, -0.06 + 0.055 * math.sin(math.tau * (4 * u + 0.25 * y))))
    for h in heads: s["turn"][h] = (0.13 * wobble(h, u, 1, 4), 0.16 * wobble(h, u, 3, 4), 0.14 * wobble(h, u, 0, 4))
    walk(s, u, CHARGE["cycles"], CHARGE["stroke"], CHARGE["duty"], 0.24)
    loose(s, u, 0.17, Vector((0.25, -0.62, -0.30)), 4)
    s["turn"]["reach"] = (-0.10 + 0.10 * wobble("reach", u, 0, 4), 0, 0.12 * wobble("reach", u, 2, 4))
    return s


def squeeze(u):
    """Sides pressed in, the mass drawn long, hands hauling it through."""
    s = blank(); breathe(s, u, 0.02, 2)
    for n, (x, y) in MASS.items():
        surge = 0.06 * math.sin(math.tau * (2 * u + 0.2 * y))
        s["move"][n] += Vector((-0.58 * x, 0.30 * y - 0.06 + surge, 0.05 + 0.05 * (1 - abs(x))))
    for h in heads: s["turn"][h] = (0.10 * wobble(h, u, 1, 2), 0.14 * wobble(h, u, 3), 0.14 * wobble(h, u, 0, 2))
    walk(s, u, SQUEEZE["cycles"], SQUEEZE["stroke"], SQUEEZE["duty"], 0.20); loose(s, u, 0.13, Vector((0.35, -0.75, -0.35)), 2)
    for limb in limbs:
        t = s["hand"].get(limb["bones"][0])
        if t is not None:
            side, row = MASS.get(limb["hold"], (0, 0))
            t.x = min(max(t.x - 0.42 * side, -HALF_DOOR), HALF_DOOR)
            t.y += 0.30 * row
            t.z = min(t.z, 2.55)
    s["turn"]["reach"] = (-0.05 + 0.08 * wobble("reach", u, 0, 2), 0, -0.10 + 0.06 * wobble("reach", u, 2))
    s["move"]["reach"] = Vector((-0.12, 0, 0))
    return s


def strike(u):
    """Coil for a third of the clip, then everything in front goes forward and closes."""
    s = blank()
    coil = math.sin(math.pi * min(u / 0.34, 1) / 1) if u < 0.34 else 0
    k = min(max((u - 0.26) / 0.16, 0), 1); hit = k * k * (3 - 2 * k)
    settle = min(max((u - 0.72) / 0.28, 0), 1); hit *= 1 - settle * settle * (3 - 2 * settle)
    for n, (x, y) in MASS.items():
        front = (1 - y) * 0.5
        s["move"][n] += Vector((0, 0.22 * coil * front - 0.55 * hit * front, -0.05 * coil + 0.10 * hit * front))
    for h in heads: s["turn"][h] = (0.25 * coil - 0.18 * hit, 0, 0.12 * hit * (dice[h][0] - 0.5))
    walk(s, 0, 1, 0, 0.99, 0); loose(s, u, 0.02, Vector((0.45, -1.05, -0.75)) * hit + Vector((-0.1, 0.3, 0.1)) * coil)
    s["turn"]["reach"] = (-0.35 * coil + 0.10 * hit, 0, -0.10 * coil + 0.12 * hit)
    s["move"]["reach"] = Vector((-0.10, -0.25, 0.10)) * hit + Vector((0, 0.18, 0)) * coil
    return s


def seize(u):
    """Something is in its arms: they stay closed round it and haul it in."""
    s = blank(); breathe(s, u, 0.03, 3)
    haul = 0.5 - 0.5 * math.cos(math.tau * 2 * u)
    for n, (x, y) in MASS.items(): s["move"][n] += Vector((-0.10 * x, -0.10 * (1 - y) * (1 - haul), -0.04 * haul))
    for h in heads: s["turn"][h] = (0.22 + 0.08 * wobble(h, u, 1, 2), 0.10 * wobble(h, u, 3), 0.12 * wobble(h, u, 0, 2))
    walk(s, 0, 1, 0, 0.99, 0); loose(s, u, 0.10, Vector((0.50, -0.55 + 0.45 * haul, -0.85)), 3)
    s["turn"]["reach"] = (0.10 + 0.10 * haul, 0, -0.30 + 0.12 * haul)
    return s


def gait(speed, step_frames, duty, cycles):
    """A planted hand covers its stroke at the clip's speed."""
    return {"stroke": speed * duty * step_frames / FPS, "duty": duty, "cycles": cycles, "frames": step_frames * cycles}


CRAWL, CHARGE, SQUEEZE = gait(CRAWL_SPEED, 17, 0.62, 4), gait(CHARGE_SPEED, 8, 0.40, 4), gait(SQUEEZE_SPEED, 24, 0.65, 3)
CLIPS = {"sleep_loop": (sleep, 150), "listen_loop": (listen, 210), "feel_loop": (feel, 120), "crawl_loop": (crawl, CRAWL["frames"]),
         "charge_loop": (charge, CHARGE["frames"]), "squeeze_loop": (squeeze, SQUEEZE["frames"]), "strike": (strike, 32), "seize_loop": (seize, 40)}


def bake(name, clip, frames):
    action = bpy.data.actions.new(name)
    action.use_fake_user = True
    slot = action.slots.new("OBJECT", rig.name)
    rig.animation_data_create()
    rig.animation_data.action = action
    rig.animation_data.action_slot = slot
    bag = action.layers.new("Base").strips.new(type="KEYFRAME").channelbag(slot, ensure=True)
    tracks = {n: [] for n in order}
    for f in range(frames + 1):
        for n, m in solve(clip(f / frames)).items():
            q = m.to_quaternion()
            if tracks[n] and q.dot(tracks[n][-1][1]) < 0: q.negate()
            tracks[n].append((m.translation.copy(), q))
    for n, keys in tracks.items():
        for path, part, size in (("location", 0, 3), ("rotation_quaternion", 1, 4)):
            for i in range(size):
                curve = bag.fcurves.new('pose.bones["%s"].%s' % (n, path), index=i)
                curve.keyframe_points.add(frames + 1)
                curve.keyframe_points.foreach_set("co", [v for f, k in enumerate(keys) for v in (f, k[part][i])])
                curve.keyframe_points.foreach_set("interpolation", [1] * (frames + 1))
                curve.update()
    return action


def extent():
    graph = bpy.context.evaluated_depsgraph_get()
    low, high = Vector((9, 9, 9)), Vector((-9, -9, -9))
    for o in bpy.data.objects:
        if o.type != "MESH" or "Joined" in o.name: continue
        e = o.evaluated_get(graph); mesh = e.to_mesh()
        for v in mesh.vertices:
            for i in range(3): low[i] = min(low[i], v.co[i]); high[i] = max(high[i], v.co[i])
        e.to_mesh_clear()
    return [(round(low[i], 2), round(high[i], 2)) for i in range(3)]


scene = bpy.context.scene
scene.render.fps = FPS
for b in rig.pose.bones: b.rotation_mode = "QUATERNION"
print("CLIP rest", extent())
for name, (clip, frames) in CLIPS.items():
    missed.clear()
    bake(name, clip, frames)
    print("CLIP", name, "planted hands short by at most %.3f m, over 2 cm in %.1f%%" % (max(missed), 100 * sum(m > 0.02 for m in missed) / len(missed)))
    for f in (0, int(frames * 0.45)):
        scene.frame_set(f)
        print("CLIP", name, frames, "frame", f, extent())
print("CLIP strokes", CRAWL, CHARGE, SQUEEZE)
rig.animation_data.action = bpy.data.actions["listen_loop"]
rig.animation_data.action_slot = bpy.data.actions["listen_loop"].slots[0]
scene.frame_set(0)
args.glb = args.glb.resolve()
args.glb.parent.mkdir(parents=True, exist_ok=True)
for o in bpy.data.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=str(args.glb), export_format="GLB", use_selection=True, export_yup=True, export_animations=True,
    export_animation_mode="ACTIONS", export_force_sampling=True, export_optimize_animation_size=True, export_vertex_color="ACTIVE",
    export_skins=True, export_influence_nb=4, export_def_bones=False, export_extras=False, export_materials="EXPORT", export_image_format="NONE")
bpy.ops.wm.save_as_mainfile(filepath=bpy.data.filepath)
