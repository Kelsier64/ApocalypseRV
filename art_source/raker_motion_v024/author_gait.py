"""Raker v024 heavy gaits.

Re-authors idle, walk, chase and sprint and adds the one-shot alert clip on top
of the v022 idle pose: long slow strides, weight that drops onto the planted
leg, shoulders that roll over it, arms that trail behind and a head that stays
level while the body moves under it. The runtime moves the actor, picks and
paces the gait (enemies/raker_visual.gd) and aims the face
(enemies/raker_pose_modifier.gd).
"""
import math

import bpy
from mathutils import Matrix, Quaternion, Vector

FPS = 60
LEGS = (('L', 1), ('R', -1))
X = Vector((1, 0, 0))
Y = Vector((0, 1, 0))
Z = Vector((0, 0, 1))
BALL = Vector((0.0, -0.166, -0.083))   # ball of the foot from the ankle, flat foot
HEEL = Vector((0.0, 0.075, -0.117))    # back of the sole from the ankle

# speed is the ground speed in unscaled rig metres per second that plants the
# feet at normal playback; enemies/raker_visual.gd holds the same numbers.
# duty is the planted share of a cycle and front the ankle at touchdown. The
# left foot swings through at phase 0 and the right at 0.5 in every gait, so
# gait changes keep the step phase.
GAITS = {
    'walk': dict(seconds=1.5, speed=1.13, duty=0.62, front=-0.40, lift=0.085, strike=14.0, toe_off=44.0,
                 drop=0.045, bob=0.062, sway=0.068, hip_yaw=8.0, hip_roll=4.0, chest_yaw=11.0, chest_roll=5.5,
                 lean=3.0, nod=3.5, scapula=11.0, arm=15.0, elbow=9.0, elbow_bend=0.0, head_up=8.0),
    'chase': dict(seconds=0.95, speed=2.3, duty=0.50, front=-0.44, lift=0.15, strike=12.0, toe_off=52.0,
                  drop=0.085, bob=0.066, sway=0.052, hip_yaw=11.0, hip_roll=5.0, chest_yaw=15.0, chest_roll=5.0,
                  lean=13.0, nod=4.5, scapula=13.0, arm=23.0, elbow=13.0, elbow_bend=10.0, head_up=8.0),
    'sprint': dict(seconds=0.7, speed=6.0, duty=0.29, front=-0.38, lift=0.27, strike=6.0, toe_off=58.0,
                   drop=0.125, bob=0.072, sway=0.036, hip_yaw=14.0, hip_roll=5.0, chest_yaw=19.0, chest_roll=5.0,
                   lean=27.0, nod=5.0, scapula=15.0, arm=34.0, elbow=18.0, elbow_bend=22.0, head_up=8.0),
}
IDLE_SECONDS = 4.0
ALERT_SECONDS = 0.6    # enemies/raker.gd ALERT_SECONDS


def ease(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3.0 - 2.0 * x)


def ramp(a, b, x):
    return ease((x - a) / (b - a))


def lerp(a, b, t):
    return a + (b - a) * t


def sink(q):
    """Body height through one step, q 0 at touchdown: the weight drops fast,
    then the planted leg pushes it up slowly. 1 is lowest, 0 highest."""
    q %= 1.0
    if q < 0.24:
        return lerp(0.32, 1.0, ease(q / 0.24))
    if q < 0.80:
        return lerp(1.0, 0.0, ease((q - 0.24) / 0.56))
    return lerp(0.0, 0.32, ((q - 0.80) / 0.20) ** 2)


def foot_offset(pivot, degrees):
    """Ankle shift when the foot turns about a pivot on the sole."""
    return pivot - Quaternion(X, math.radians(degrees)) @ pivot


def foot_pose(gait, phase):
    """Ankle (y, z above flat), foot pitch with the heel up positive, and the
    share of that pitch the toes follow. The planted sole moves back at a
    constant speed, so it stays put in the world."""
    stride = gait['speed'] * gait['seconds']
    touchdown = (1.0 - gait['duty']) * 0.5
    phase %= 1.0

    def planted(u):
        y = gait['front'] + stride * gait['duty'] * u
        strike = -gait['strike'] * (1.0 - ease(u / 0.14))
        push = gait['toe_off'] * ease((u - 0.52) / 0.48) ** 1.3
        offset = foot_offset(HEEL, strike) if strike < 0.0 else foot_offset(BALL, push)
        return y + offset.y, offset.z, strike + push, 0.0

    if touchdown <= phase <= 1.0 - touchdown:
        return planted((phase - touchdown) / gait['duty'])
    v = ((phase - (1.0 - touchdown)) % 1.0) / (1.0 - gait['duty'])
    (y0, z0, a0, _), (y1, z1, a1, _) = planted(1.0), planted(0.0)
    # Leave and meet the ground at ground speed, so neither end skids.
    tangent = stride * (1.0 - gait['duty'])
    v2, v3 = v * v, v * v * v
    y = ((2 * v3 - 3 * v2 + 1) * y0 + (v3 - 2 * v2 + v) * tangent
         + (3 * v2 - 2 * v3) * y1 + (v3 - v2) * tangent)
    z = lerp(z0, z1, ease(v)) + gait['lift'] * math.sin(math.pi * v ** 0.9)
    return y, z, lerp(a0, a1, ease(v / 0.85)), 0.6 * ease(v / 0.4)


def gait_stance(gait, p):
    """Body offsets at cycle phase p. support is 1 over the planted left leg,
    left_fwd 1 with the left leg reaching."""
    def support(lag):
        return -math.cos(math.tau * (p - lag))

    def left_fwd(lag):
        return math.sin(math.tau * (p - lag))

    touchdown = (1.0 - gait['duty']) * 0.5
    low = sink((p - touchdown) * 2.0)
    arm = gait['arm']
    return {'sway': gait['sway'] * support(0.03),
            'drop': gait['drop'] + gait['bob'] * (low - 0.5),
            'hip_yaw': -gait['hip_yaw'] * left_fwd(0.0),
            'hip_roll': -gait['hip_roll'] * support(0.0),
            'chest_yaw': gait['chest_yaw'] * left_fwd(0.05),
            'chest_roll': gait['chest_roll'] * support(0.07),
            'lean': gait['lean'] + gait['nod'] * (sink((p - touchdown) * 2.0 - 0.12) - 0.5),
            'scapula_L': gait['scapula'] * (support(0.05) * 0.5 + 0.35),
            'scapula_R': gait['scapula'] * (-support(0.05) * 0.5 + 0.35),
            'arm_L': -arm * left_fwd(0.10), 'arm_R': arm * left_fwd(0.10),
            'elbow_L': gait['elbow_bend'] - gait['elbow'] * left_fwd(0.20),
            'elbow_R': gait['elbow_bend'] + gait['elbow'] * left_fwd(0.20),
            'head_up': gait['head_up'], 'head_roll': 2.5 * support(0.12)}


def idle_stance(u):
    """One weight shift and two deep breaths. The head holds still."""
    breath = 0.5 - 0.5 * math.cos(math.tau * 2.0 * u)
    late = 0.5 - 0.5 * math.cos(math.tau * (2.0 * u - 0.12))
    shift = math.sin(math.tau * u)
    return {'sway': 0.022 * shift, 'drop': 0.012 - 0.010 * breath, 'hip_roll': -1.4 * shift,
            'chest_roll': 1.8 * math.sin(math.tau * (u - 0.06)),
            'lean': 2.0 - 4.5 * breath, 'scapula_L': 8.0 * late, 'scapula_R': 8.0 * late,
            'arm_L': 2.5 * late, 'arm_R': 2.5 * late, 'elbow_L': 3.0 * late, 'elbow_R': 3.0 * late,
            'head_up': 6.0, 'head_roll': 3.0 * math.sin(math.tau * (u - 0.1))}


def alert_stance(t):
    """Drop into a low coil with the face on the victim, sink a little further,
    then roll forward into the first step. The arms stay close to the body."""
    snap = ramp(0.0, 0.18, t)
    coil = ramp(0.14, 0.46, t)
    load = ramp(0.44, ALERT_SECONDS, t)
    return {'drop': 0.012 + 0.125 * snap + 0.03 * coil - 0.065 * load,
            'lean': 2.0 + 20.0 * snap + 5.0 * coil - 9.0 * load,
            'chest_yaw': 9.0 * snap - 4.0 * load, 'hip_yaw': -4.0 * snap,
            'scapula_L': 4.0 + 4.0 * snap, 'scapula_R': 4.0 + 7.0 * snap,
            'arm_L': -20.0 * snap - 5.0 * coil + 15.0 * load, 'arm_R': -13.0 * snap - 5.0 * coil + 10.0 * load,
            'tuck': 8.0 * snap - 3.0 * load,
            'elbow_L': 20.0 * snap + 5.0 * coil - 9.0 * load, 'elbow_R': 16.0 * snap + 5.0 * coil - 7.0 * load,
            'jaw': 9.0 * ramp(0.10, 0.30, t) * (1.0 - load), 'head_up': 6.0}


def author(scene, rig, report):
    pb = rig.pose.bones
    deform = [b.name for b in rig.data.bones if b.use_deform]
    constrained = [b.name for b in pb if b.name in deform and any(not c.mute for c in b.constraints)]
    assert not constrained, ('deform bones must be free of live constraints', constrained)
    tracks = {t.name: t for t in rig.animation_data.nla_tracks}
    for track in tracks.values():
        track.mute = True

    def update():
        bpy.context.view_layer.update()

    def turn(name, rotation, degrees=None):
        if degrees is not None:
            if abs(degrees) < 1e-6:
                return
            rotation = Quaternion(rotation, math.radians(degrees))
        m = pb[name].matrix.copy()
        at = Matrix.Translation(m.translation)
        pb[name].matrix = at @ rotation.to_matrix().to_4x4() @ at.inverted() @ m
        update()

    def solve_leg(side, sign, target):
        a, b, c = 'thigh_' + side, 'shin_' + side, 'foot_' + side
        hip = pb[a].matrix.translation.copy()
        l1 = (pb[b].matrix.translation - hip).length
        l2 = (pb[c].matrix.translation - pb[b].matrix.translation).length
        v = target.translation - hip
        distance = min(v.length, l1 + l2 - 0.003)
        axis = v.normalized()
        across = Vector((sign * 0.18, -1.0, 0.25))
        across = (across - axis * across.dot(axis)).normalized()
        along = (l1 * l1 - l2 * l2 + distance * distance) / (2 * distance)
        knee = hip + axis * along + across * math.sqrt(max(0.0, l1 * l1 - along * along))
        for name, child, destination in ((a, b, knee), (b, c, hip + axis * distance)):
            at = pb[name].matrix.translation.copy()
            turn(name, (pb[child].matrix.translation - at).rotation_difference(destination - at))
        m = target.copy()
        m.translation = pb[c].matrix.translation
        pb[c].matrix = m
        update()
        return (pb[c].matrix.translation - target.translation).length

    source = tracks['idle'].strips[0].action
    rig.animation_data.action = source
    rig.animation_data.action_slot = source.slots[0]
    scene.frame_set(0)
    update()
    base = {b.name: b.matrix_basis.copy() for b in pb}
    base_feet = {side: pb['foot_' + side].matrix.copy() for side, _ in LEGS}
    base_toes = {side: pb['toe_' + side].matrix.to_quaternion() for side, _ in LEGS}
    base_head = pb['head'].matrix.to_quaternion()
    rig.animation_data.action = None

    def pose(stance, feet):
        for name, matrix in base.items():
            pb[name].matrix_basis = matrix
        update()
        get = stance.get
        m = pb['pelvis'].matrix.copy()
        m.translation += Vector((get('sway', 0.0), 0.0, -get('drop', 0.0)))
        pb['pelvis'].matrix = m
        update()
        lean = get('lean', 0.0)
        turn('pelvis', Z, get('hip_yaw', 0.0))
        turn('pelvis', Y, get('hip_roll', 0.0))
        turn('pelvis', X, lean * 0.2)
        # The chest undoes the hips, then carries its own turn and lean.
        for name, share in (('spine_01', 0.4), ('spine_02', 0.35), ('spine_03', 0.25)):
            turn(name, Z, (get('chest_yaw', 0.0) - get('hip_yaw', 0.0)) * share)
            turn(name, Y, (get('chest_roll', 0.0) - get('hip_roll', 0.0)) * share)
            turn(name, X, lean * 0.8 * share)
        for side, sign in LEGS:
            turn('clavicle_' + side, Y, -sign * get('scapula_' + side, 0.0))
            # Arms keep hanging under a leaning chest.
            turn('upper_arm_' + side, X, -lean * 0.75 - get('arm_' + side, 0.0))
            turn('upper_arm_' + side, Y, sign * get('tuck', 0.0))
            turn('forearm_' + side, X, -get('elbow_' + side, 0.0))
            turn('hand_' + side, X, get('elbow_' + side, 0.0) * 0.4)
        # Level the head: whatever the body does, the face holds its line.
        goal = (Quaternion(Y, math.radians(get('head_roll', 0.0)))
                @ Quaternion(X, math.radians(-get('head_up', 0.0))) @ base_head)
        for name, share in (('neck_01', 0.35), ('neck_02', 0.55), ('head', 1.0)):
            correction = goal @ pb['head'].matrix.to_quaternion().inverted()
            turn(name, Quaternion().slerp(correction, share))
        pb['jaw'].rotation_quaternion = Quaternion(X, math.radians(get('jaw', 0.0)))
        update()
        error = 0.0
        for side, sign in LEGS:
            target = base_feet[side].copy()
            pitch = toe_share = 0.0
            if feet is not None:
                y, z, pitch, toe_share = feet[side]
                target = (Quaternion(X, math.radians(pitch)).to_matrix().to_4x4()
                          @ Matrix.Translation(-target.translation) @ target)
                target.translation = Vector((base_feet[side].translation.x, y, base_feet[side].translation.z + z))
            error = max(error, solve_leg(side, sign, target))
            if pitch > 0.0:
                # The toes stay on the ground under a lifted heel and trail in the swing.
                toe = pb['toe_' + side].matrix.copy()
                flat = Quaternion(X, math.radians(pitch * toe_share)) @ base_toes[side]
                pb['toe_' + side].matrix = Matrix.Translation(toe.translation) @ flat.to_matrix().to_4x4()
                update()
        return {n: pb[n].matrix_basis.copy() for n in deform}, error

    def bake(name, frames, sample):
        output, worst = [], 0.0
        for f in range(frames + 1):
            result, error = sample(f / frames)
            output.append(result)
            worst = max(worst, error)
        action = source.copy()
        action.name = 'raker_v024_' + name
        bag = action.layers[0].strips[0].channelbag(action.slots[0])
        for curve in list(bag.fcurves):
            bag.fcurves.remove(curve)
        rig.animation_data.action = action
        rig.animation_data.action_slot = action.slots[0]
        previous = {}
        for f, values in enumerate(output):
            for n, m in values.items():
                bone = pb[n]
                bone.matrix_basis = m
                if n in previous and bone.rotation_quaternion.dot(previous[n]) < 0.0:
                    bone.rotation_quaternion.negate()
                previous[n] = bone.rotation_quaternion.copy()
                bone.keyframe_insert('location', frame=f, group=n)
                bone.keyframe_insert('rotation_quaternion', frame=f, group=n)
        for curve in action.layers[0].strips[0].channelbag(action.slots[0]).fcurves:
            for point in curve.keyframe_points:
                point.interpolation = 'LINEAR'
        rig.animation_data.action = None
        track = tracks.get(name)
        if track is None:
            track = rig.animation_data.nla_tracks.new()
            track.name = name
            track.mute = True
        else:
            track.strips.remove(track.strips[0])
        strip = track.strips.new(name, 0, action)
        strip.action_slot = action.slots[0]
        report[name] = {'seconds': round(frames / FPS, 4), 'max_ankle_error_m': round(worst, 5)}
        print('CLIP', name, report[name])

    for name, gait in GAITS.items():
        bake(name, round(gait['seconds'] * FPS), lambda u, g=gait: pose(
            gait_stance(g, u), {'L': foot_pose(g, u), 'R': foot_pose(g, u + 0.5)}))
    bake('idle', round(IDLE_SECONDS * FPS), lambda u: pose(idle_stance(u), None))
    bake('alert', round(ALERT_SECONDS * FPS), lambda u: pose(alert_stance(u * ALERT_SECONDS), None))
