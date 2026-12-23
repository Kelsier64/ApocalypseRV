# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Author the Slender Speaker's locomotion, standing and smash clips.

Reads the approved mesh, skin and clips from SOURCE_COMMIT, replaces the clips
listed in CLIPS and writes the runtime GLB. All other data is copied unchanged,
so the script can be run again after any edit:

    uv run art_source/slender_speaker_motion/build.py

Model space is glTF: Y up, +Z forward, the giant's left side on +X. Every pose
is a set of rotations in those axes on top of the relaxed standing pose. Legs
are solved to ankle targets that roll over the heel and toes.
"""
import argparse
import json
import struct
import subprocess
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
GLB = "assets/models/slender_speaker/slender_speaker_rigged.glb"
SOURCE_COMMIT = "55c0f878"
FPS = 60
TAU = 2 * np.pi

# Metres travelled per cycle. slender_speaker.gd holds the same numbers.
STRIDES = {"walk_short": 4.6, "walk": 9.6, "run": 15.6}
# Degrees turned per cycle of a turn clip, also in slender_speaker.gd.
TURN_DEGREES = 60.0
CLIPS = {"walk_short": 2.6, "walk": 2.4, "run": 1.3, "turn_left": 1.6, "turn_right": 1.6,
         "idle_play": 8.0, "scan": 8.0, "smash": 4.8}
LOOPS = set(CLIPS) - {"smash"}
SMASH_IMPACT = 1.8



# ---------------------------------------------------------------- GLB access

class Glb:
    def __init__(self, data):
        size, = struct.unpack_from("<I", data, 12)
        self.json = json.loads(data[20:20 + size])
        start = 20 + size
        length, = struct.unpack_from("<I", data, start)
        self.bin = data[start + 8:start + 8 + length]

    def read(self, index):
        accessor = self.json["accessors"][index]
        view = self.json["bufferViews"][accessor["bufferView"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[accessor["type"]]
        kind = {5126: "<f4", 5121: "u1", 5123: "<u2", 5125: "<u4"}[accessor["componentType"]]
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        return np.frombuffer(self.bin, kind, accessor["count"] * width, offset).reshape(-1, width)

    def clip(self, name):
        return next(a for a in self.json["animations"] if a["name"] == name)

    def write(self, path):
        """Drop data nothing refers to, then pack views and chunks."""
        j = self.json
        used = set()
        for mesh in j["meshes"]:
            for primitive in mesh["primitives"]:
                used |= set(primitive["attributes"].values()) | {primitive["indices"]}
        for skin in j["skins"]:
            used.add(skin["inverseBindMatrices"])
        for animation in j["animations"]:
            for sampler in animation["samplers"]:
                used |= {sampler["input"], sampler["output"]}
        accessors = sorted(used)
        remap = {old: new for new, old in enumerate(accessors)}
        views = sorted({j["accessors"][a]["bufferView"] for a in accessors}
                       | {i["bufferView"] for i in j["images"] if "bufferView" in i})
        view_map = {old: new for new, old in enumerate(views)}
        blob, new_views = bytearray(), []
        for old in views:
            view = dict(j["bufferViews"][old])
            offset = view.get("byteOffset", 0)
            blob += b"\0" * (-len(blob) % 4)
            chunk = self.bin[offset:offset + view["byteLength"]]
            view["byteOffset"] = len(blob)
            blob += chunk
            new_views.append(view)
        j["accessors"] = [dict(j["accessors"][a], bufferView=view_map[j["accessors"][a]["bufferView"]]) for a in accessors]
        j["bufferViews"] = new_views
        for image in j["images"]:
            if "bufferView" in image:
                image["bufferView"] = view_map[image["bufferView"]]
        for mesh in j["meshes"]:
            for primitive in mesh["primitives"]:
                primitive["attributes"] = {k: remap[v] for k, v in primitive["attributes"].items()}
                primitive["indices"] = remap[primitive["indices"]]
        for skin in j["skins"]:
            skin["inverseBindMatrices"] = remap[skin["inverseBindMatrices"]]
        for animation in j["animations"]:
            for sampler in animation["samplers"]:
                sampler["input"], sampler["output"] = remap[sampler["input"]], remap[sampler["output"]]
        blob += b"\0" * (-len(blob) % 4)
        j["buffers"] = [{"byteLength": len(blob)}]
        text = json.dumps(j, separators=(",", ":"), ensure_ascii=False).encode()
        text += b" " * (-len(text) % 4)
        path.write_bytes(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(blob))
                         + struct.pack("<I4s", len(text), b"JSON") + text
                         + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob))

    def add(self, array, kind):
        array = np.asarray(array, "<f4")
        self.bin += b"\0" * (-len(self.bin) % 4)
        self.json["bufferViews"].append({"buffer": 0, "byteOffset": len(self.bin), "byteLength": array.nbytes})
        self.bin += array.tobytes()
        accessor = {"bufferView": len(self.json["bufferViews"]) - 1, "componentType": 5126,
                    "count": len(array), "type": kind}
        if kind == "SCALAR":
            accessor |= {"min": [float(array.min())], "max": [float(array.max())]}
        self.json["accessors"].append(accessor)
        return len(self.json["accessors"]) - 1


# ----------------------------------------------------------------- rotations

def rx(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    c, s = np.cos(a), np.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def to_matrix(q):
    x, y, z, w = q / np.linalg.norm(q)
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def to_quaternion(m):
    k = np.array([[m[0, 0] - m[1, 1] - m[2, 2], 0, 0, 0],
                  [m[0, 1] + m[1, 0], m[1, 1] - m[0, 0] - m[2, 2], 0, 0],
                  [m[0, 2] + m[2, 0], m[1, 2] + m[2, 1], m[2, 2] - m[0, 0] - m[1, 1], 0],
                  [m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1], np.trace(m)]]) / 3
    values, vectors = np.linalg.eigh(k)
    return vectors[:, np.argmax(values)]


def slerp(a, b, t):
    d = np.dot(a, b)
    if d < 0:
        b, d = -b, -d
    if d > .9995:
        q = a + (b - a) * t
        return q / np.linalg.norm(q)
    angle = np.arccos(d)
    return (np.sin((1 - t) * angle) * a + np.sin(t * angle) * b) / np.sin(angle)


def unit(v):
    return v / np.linalg.norm(v)


def frame(direction, pole):
    y = unit(direction)
    z = unit(pole - y * np.dot(pole, y))
    return np.stack([np.cross(y, z), y, z], axis=1)


# -------------------------------------------------------------------- curves

def wave(phase, peak, harmonic=1):
    """Cosine that peaks at the given phase of the cycle."""
    return np.cos(TAU * harmonic * (phase - peak))


def ease(x):
    x = np.clip(x, 0, 1)
    return x * x * x * (10 + x * (6 * x - 15))


def pulse(t, a, b, c, d):
    """Rises over a..b, holds, falls over c..d."""
    return ease((t - a) / (b - a)) * (1 - ease((t - c) / (d - c)))


class Loop:
    """Periodic monotone cubic through (phase, value) keys."""

    def __init__(self, keys):
        x = np.array([k[0] for k in keys], float)
        y = np.array([k[1] for k in keys], float)
        self.x = np.concatenate([x[-2:] - 1, x, x[:3] + 1])
        self.y = np.concatenate([y[-2:], y, y[:3]])
        h = np.diff(self.x)
        d = np.diff(self.y) / h
        self.m = np.zeros(len(self.x))
        for i in range(1, len(self.x) - 1):
            if d[i - 1] * d[i] > 0:
                w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
                self.m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])

    def __call__(self, phase):
        p = phase % 1
        i = np.searchsorted(self.x, p, side="right") - 1
        h = self.x[i + 1] - self.x[i]
        t = (p - self.x[i]) / h
        return ((1 + 2 * t) * (1 - t) ** 2 * self.y[i] + t * (1 - t) ** 2 * h * self.m[i]
                + t * t * (3 - 2 * t) * self.y[i + 1] + t * t * (t - 1) * h * self.m[i + 1])


class Rocker:
    """Rolls the modelled sole over the ground without slipping. At pitch a
    (toes down positive) the ankle is height(a) up and roll(a) ahead of flat."""

    def fit(self, sole):
        self.pitch = np.radians(np.linspace(-60, 100, 801))
        self.up = np.array([-np.min(sole[:, 1] * np.cos(a) - sole[:, 2] * np.sin(a)) for a in self.pitch])
        self.ahead = np.concatenate([[0], np.cumsum((self.up[1:] + self.up[:-1]) / 2 * np.diff(self.pitch))])
        self.ahead -= np.interp(0, self.pitch, self.ahead)


ROCKER = Rocker()


def height(a):
    return np.interp(a, ROCKER.pitch, ROCKER.up)


def roll(a):
    return np.interp(a, ROCKER.pitch, ROCKER.ahead)


class Stride:
    """Ankle path of one foot; phase 0 is its touchdown."""

    def __init__(self, stride, duty, ahead, pitch, lift, width, toe_out, retract=1.0):
        self.retract = retract  # Share of the ground's speed reached before touchdown.
        self.stride, self.duty, self.ahead, self.width, self.toe_out = stride, duty, ahead, width, toe_out
        self.pitch = Loop([(p, np.radians(a)) for p, a in pitch])
        self.lift = Loop(lift)

    def planted(self, q):
        return self.ahead - self.stride * q + roll(self.pitch(q))

    def __call__(self, q):
        q %= 1
        a = self.pitch(q)
        if q <= self.duty:
            return self.planted(q), height(a), a
        # Leave and meet the ground at the ground's own speed.
        span, e = 1 - self.duty, 1e-4
        z0, z1 = self.planted(self.duty), self.planted(0)
        v0 = (z0 - self.planted(self.duty - e)) / e * span
        v1 = (self.planted(e) - z1) / e * span * self.retract
        u = (q - self.duty) / span
        d = z1 - z0
        c3, c4, c5 = 10 * d - 6 * v0 - 4 * v1, -15 * d + 8 * v0 + 7 * v1, 6 * d - 3 * v0 - 3 * v1
        return z0 + v0 * u + c3 * u ** 3 + c4 * u ** 4 + c5 * u ** 5, height(a) + self.lift(q), a


# ---------------------------------------------------------------------- rig

class Rig:
    def __init__(self, glb):
        self.glb = glb
        nodes = glb.json["nodes"]
        parents = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
        joints = set(glb.json["skins"][0]["joints"])
        order = []

        def visit(i):
            if i in joints:
                order.append(i)
            for c in nodes[i].get("children", []):
                visit(c)

        for i in range(len(nodes)):
            if i not in parents:
                visit(i)
        self.bones = [nodes[i]["name"] for i in order]
        self.node = dict(zip(self.bones, order))
        self.parent = {nodes[i]["name"]: nodes[parents[i]]["name"] if parents[i] in joints else None for i in order}
        self.offset = {nodes[i]["name"]: np.array(nodes[i].get("translation", [0, 0, 0]), float) for i in order}
        self.rest = {nodes[i]["name"]: np.array(nodes[i].get("rotation", [0, 0, 0, 1]), float) for i in order}
        # Relaxed standing pose: the first frame of the grab.
        self.base_local, _ = self.sample("grab", 0)
        self.base_rot, self.base_pos = self.world(self.base_local, self.offset["pelvis"])
        self.open, _ = self.sample("review_hand_open", 0)
        self.fist, _ = self.sample("review_hand_fist", 1)

    def sample(self, clip, t):
        """Local rotations and pelvis position of a source clip."""
        rot, pelvis = dict(self.rest), self.offset["pelvis"]
        animation = self.glb.clip(clip)
        names = {i: b for b, i in self.node.items()}
        for channel in animation["channels"]:
            sampler = animation["samplers"][channel["sampler"]]
            bone, path = names[channel["target"]["node"]], channel["target"]["path"]
            if path == "scale" or (path == "translation" and bone != "pelvis"):
                continue
            times = self.glb.read(sampler["input"])[:, 0]
            values = self.glb.read(sampler["output"]).astype(float)
            i = int(np.clip(np.searchsorted(times, t + 1e-6) - 1, 0, len(times) - 1))
            n = min(i + 1, len(times) - 1)
            f = 0 if n == i or sampler.get("interpolation") == "STEP" else (t - times[i]) / (times[n] - times[i])
            f = float(np.clip(f, 0, 1))
            if path == "rotation":
                rot[bone] = slerp(values[i], values[n], f)
            else:
                pelvis = values[i] * (1 - f) + values[n] * f
        return rot, pelvis

    def world(self, local, pelvis):
        rot, pos = {}, {}
        for bone in self.bones:
            m = to_matrix(local[bone])
            parent = self.parent[bone]
            offset = pelvis if bone == "pelvis" else self.offset[bone]
            rot[bone] = rot[parent] @ m if parent else m
            pos[bone] = pos[parent] + rot[parent] @ offset if parent else offset
        return rot, pos

    def leg(self, rot, pos, side, ankle, foot, knee_out):
        """Two-bone solve. The knee points where the pelvis and foot do."""
        thigh, shin, name = "thigh." + side, "shin." + side, "foot." + side
        sign = 1 if side == "L" else -1
        hip = pos["pelvis"] + rot["pelvis"] @ self.offset[thigh]
        base_hip, base_knee, base_ankle = (self.base_pos[b] for b in (thigh, shin, name))
        upper, lower = np.linalg.norm(base_knee - base_hip), np.linalg.norm(base_ankle - base_knee)
        reach = np.linalg.norm(ankle - hip)
        limit = (upper + lower) * .9985
        self.stretch = max(self.stretch, reach / limit)
        axis = unit(ankle - hip)
        reach = min(reach, limit)
        pole = rot["pelvis"] @ self.base_rot["pelvis"].T @ np.array([0, 0, 1.0]) + foot @ np.array([0, 0, .6])
        pole = pole + np.array([sign * knee_out, 0, 0])
        pole = unit(pole - axis * np.dot(pole, axis))
        along = (upper ** 2 - lower ** 2 + reach ** 2) / (2 * reach)
        knee = hip + axis * along + pole * np.sqrt(max(0, upper ** 2 - along ** 2))
        ankle = hip + axis * reach
        ahead = np.array([0, 0, 1.0])
        rot[thigh] = frame(knee - hip, pole) @ frame(base_knee - base_hip, ahead).T @ self.base_rot[thigh]
        rot[shin] = frame(ankle - knee, pole) @ frame(base_ankle - base_knee, ahead).T @ self.base_rot[shin]
        rot[name] = foot @ self.base_rot[name]
        pos[thigh], pos[shin], pos[name] = hip, knee, ankle

    def pose(self, pelvis, turn, curl, feet, knee_out=.08):
        """pelvis: position. turn: bone -> rotation in model axes, inherited by
        its children. curl: side -> 0 open .. 1 fist. feet: side -> (ankle, rotation)."""
        rot, pos, delta = {}, {}, {}
        for bone in self.bones:
            parent = self.parent[bone]
            if bone.split(".")[0] in ("thigh", "shin", "foot"):
                continue
            inherited = delta[parent] if parent else np.eye(3)
            delta[bone] = inherited @ turn[bone] if bone in turn else inherited
            rot[bone] = delta[bone] @ self.base_rot[bone]
            if bone.startswith("finger_"):
                local = slerp(self.open[bone], self.fist[bone], curl[bone[-1]](bone))
                rot[bone] = rot[parent] @ to_matrix(local)
            pos[bone] = pelvis if bone == "pelvis" else (pos[parent] + rot[parent] @ self.offset[bone] if parent else self.offset[bone])
        for side, (ankle, foot) in feet.items():
            self.leg(rot, pos, side, np.asarray(ankle, float), foot, knee_out)
        return rot, pos

    def local(self, rot):
        return {b: to_quaternion(rot[self.parent[b]].T @ rot[b] if self.parent[b] else rot[b]) for b in self.bones}


# --------------------------------------------------------------- locomotion

def spread(base, sway=0.0, phase=0.0):
    """Fingers curl one after another, little finger first."""
    order = {"little": 0, "ring": .05, "middle": .1, "index": .15, "thumb": .1}

    def curl(bone):
        return float(np.clip(base + sway * wave(phase, order[bone.split("_")[1]]), 0, 1))
    return curl


GAITS = {
    # Half steps for closing the last metres and stopping.
    "walk_short": dict(
        path=Stride(4.6, .68, 1.50, [(0, -8), (.10, 0), (.44, 0), (.58, 12), (.68, 26), (.76, 24), (.88, 2), (.95, -7)],
                    [(0, 0), (.68, 0), (.80, .20), (.92, .10)], .54, .10),
        height=(6.52, .07, .07), sway=.24, list=.040, yaw=.05, chest=.05, lean=.050, nod=.012,
        arm=.10, elbow=(.16, .05), wrist=.04, abduct=.035, bounce=.018),
    # The patrol: vaults over a nearly straight leg, heel first, arms trailing.
    "walk": dict(
        path=Stride(9.6, .62, 2.72, [(0, -20), (.085, 0), (.33, 0), (.48, 17), (.62, 50), (.69, 46), (.80, 10), (.90, -13)],
                    [(0, 0), (.62, 0), (.76, .30), (.90, .16)], .52, .08, .55),
        height=(6.26, .21, .06), sway=.27, list=.070, yaw=.13, chest=.13, lean=.070, nod=.022,
        arm=.27, elbow=(.20, .15), wrist=.11, abduct=.045, bounce=.035),
    # The chase: a real flight phase, body thrown forward, heels kicked up.
    "run": dict(
        path=Stride(15.6, .40, 2.52, [(0, -9), (.05, 0), (.17, 0), (.29, 26), (.40, 62), (.53, 78), (.70, 34), (.86, -6)],
                    [(0, 0), (.40, 0), (.58, 1.15), (.76, .75), (.91, .22)], .34, .05, .45),
        height=(6.00, .25, .19), sway=.13, list=.075, yaw=.20, chest=.24, lean=.32, nod=.035,
        arm=.62, elbow=(.62, .28), wrist=.16, abduct=.10, bounce=.055),
}


def gait(rig, name, phase):
    g = GAITS[name]
    path = g["path"]
    middle = path.duty / 2  # Right foot under the body.
    level, bob, low = g["height"]
    pelvis = np.array([-g["sway"] * wave(phase, middle), level - bob * wave(phase, low, 2),
                       .04 * wave(phase, low + .1, 2)])
    lean = g["lean"] + g["nod"] * wave(phase, low + .06, 2)
    hip_yaw = g["yaw"] * wave(phase, 0)
    hip_list = -g["list"] * wave(phase, middle * .75)
    chest_yaw = -g["chest"] * wave(phase, .03)
    chest_roll = .45 * g["list"] * wave(phase, middle)
    turn = {}
    turn["pelvis"] = ry(hip_yaw) @ rx(lean * .35) @ rz(hip_list)
    whole = {"spine": ry((hip_yaw + chest_yaw) / 2) @ rx(lean * .7) @ rz((hip_list + chest_roll) / 2),
             "chest": ry(chest_yaw) @ rx(lean) @ rz(chest_roll),
             # The heavy cabinets hold their line and dip late after each landing.
             "neck": ry(chest_yaw * .12) @ rx(lean * .22 + g["nod"] * 1.5 * wave(phase, low + .15, 2))
             @ rz(.3 * chest_roll - .35 * hip_list)}
    before = turn["pelvis"]
    for bone in ("spine", "chest", "neck"):
        turn[bone] = before.T @ whole[bone]
        before = whole[bone]
    for side, sign in (("left", -1), ("right", 1)):
        turn["speaker_" + side] = rz(-sign * g["bounce"] * wave(phase, low + .20, 2) + .5 * g["bounce"] * wave(phase, middle + .2)) \
            @ rx(.6 * g["bounce"] * wave(phase, low + .24, 2))
    feet, curl = {}, {}
    for side, sign, shift in (("R", -1, 0.0), ("L", 1, .5)):
        q = (phase + shift) % 1
        z, y, a = path(q)
        foot = ry(sign * path.toe_out) @ rx(a)
        feet[side] = (np.array([sign * path.width, y, z]), foot)
        # Arms follow the opposite leg: shoulder first, then elbow, then wrist.
        amount = g["arm"] * (1.0 if side == "R" else .88)
        swing = lambda lag: wave(q, .5 + .03 + lag)
        base, flex = g["elbow"]
        turn["clavicle." + side] = ry(-sign * .10 * g["arm"] * swing(0)) @ rz(sign * .05 * wave(phase, low + .05, 2) * bob * 4)
        # Undo the torso's lean so the arms hang from it.
        turn["upper_arm." + side] = rx(-lean * .85 + .06 - amount * swing(0)) @ rz(sign * g["abduct"])
        turn["forearm." + side] = rx(-base - flex * swing(.07))
        turn["hand." + side] = rx(.5 * base - g["wrist"] * swing(.17)) @ rz(-sign * .03)
        curl[side] = spread(.16 + (.12 if name == "run" else 0), .05, q - .1)
    return rig.pose(pelvis, turn, curl, feet)


def turning(rig, name, phase):
    way = 1 if name == "turn_left" else -1
    duty, total = .62, np.radians(TURN_DEGREES)
    pitch = Loop([(0, -4), (.08, 0), (.44, 0), (.62, 24), (.70, 22), (.86, 0)])
    lift = Loop([(0, 0), (.62, 0), (.79, .34), (.93, .10)])
    pelvis = np.array([-.30 * wave(phase, duty / 2), 6.42 - .06 * wave(phase, .07, 2), 0])
    lead = way * .10
    turn = {"pelvis": ry(way * .05 * wave(phase, .3, 2)) @ rz(-.045 * wave(phase, .25)),
            "spine": ry(lead * .5) @ rx(.03) @ rz(.03 * wave(phase, .3)),
            "chest": ry(lead) @ rx(.03) @ rz(.035 * wave(phase, .3)),
            "neck": ry(way * (.26 + .03 * wave(phase, .2, 2))) @ rx(-.03 + .02 * wave(phase, .2, 2)) @ rz(-.02 * wave(phase, .35))}
    for side, sign in (("left", -1), ("right", 1)):
        turn["speaker_" + side] = rz(-sign * .025 * wave(phase, .26, 2) - way * .02)
    feet, curl = {}, {}
    for side, sign, shift in (("R", -1, 0.0), ("L", 1, .5)):
        q = (phase + shift) % 1
        if q < duty:
            angle = way * total * (duty / 2 - q)
        else:
            u = (q - duty) / (1 - duty)
            v = -total * (1 - duty)
            d = total * duty
            angle = way * (-total * duty / 2 + v * u + (10 * d - 10 * v) * u ** 3 + (-15 * d + 15 * v) * u ** 4 + (6 * d - 6 * v) * u ** 5)
        a = np.radians(pitch(q))
        foot = ry(angle + sign * .08) @ rx(a)
        flat = ry(angle) @ np.array([sign * .60, 0, 0]) + ry(angle + sign * .08) @ np.array([0, 0, roll(a)])
        feet[side] = (flat + np.array([0, height(a) + (lift(q) if q > duty else 0), 0]), foot)
        # Long arms are left behind by the turn and catch up between steps.
        trail = way * sign * (.10 + .06 * wave(phase, .30, 2))
        turn["upper_arm." + side] = rx(trail) @ rz(sign * (.06 + .02 * wave(phase, .35, 2)))
        turn["forearm." + side] = rx(-.16 + .05 * wave(phase, .42, 2))
        turn["hand." + side] = rx(.06 + way * sign * .06 * wave(phase, .5, 2))
        curl[side] = spread(.16, .04, phase)
    return rig.pose(pelvis, turn, curl, feet)


def standing(rig, name, phase):
    """Eight seconds: two breaths, one slow change of weight, a watching head."""
    scan = name == "scan"
    weight = Loop([(0, -1), (.10, -1), (.34, 1), (.60, 1), (.86, -1)])(phase)
    late = Loop([(0, -1), (.14, -1), (.38, 1), (.64, 1), (.90, -1)])(phase)
    breath = wave(phase, .12, 2)
    if scan:
        look = Loop([(0, -.62), (.16, -.62), (.32, .10), (.38, .10), (.50, .66), (.68, .66), (.78, .18), (.84, .12)])(phase)
        body = Loop([(0, -.17), (.20, -.17), (.54, .20), (.72, .20)])(phase)
        tilt = Loop([(0, .02), (.10, .10), (.20, .03), (.56, -.05), (.64, -.12), (.74, -.02)])(phase)
        nod = Loop([(0, .10), (.12, .03), (.35, -.03), (.52, .11), (.66, .04), (.82, -.03)])(phase)
    else:
        # A sudden tilt of the speakers, held too long, then let go.
        look = .05 * wave(phase, .3) + Loop([(0, 0), (.42, 0), (.47, .13), (.68, .11), (.80, 0)])(phase)
        body = .03 * wave(phase, .35)
        tilt = .015 * wave(phase, .2) + Loop([(0, 0), (.42, 0), (.465, .15), (.69, .13), (.80, 0)])(phase)
        nod = .02 * wave(phase, .3, 2)
    pelvis = np.array([.24 * weight, 6.66 - .04 * (1 - weight ** 2) + .012 * breath, .03 * wave(phase, .4)])
    turn = {"pelvis": ry(body * .35) @ rz(.045 * weight)}
    whole = {"spine": ry(body * .7) @ rx(.035 - .008 * breath) @ rz(-.010 * late),
             "chest": ry(body) @ rx(.055 - .020 * breath) @ rz(-.035 * late),
             "neck": ry(look) @ rx(.04 + nod) @ rz(tilt)}
    before = turn["pelvis"]
    for bone in ("spine", "chest", "neck"):
        turn[bone] = before.T @ whole[bone]
        before = whole[bone]
    for side, sign in (("left", -1), ("right", 1)):
        turn["speaker_" + side] = rz(-sign * .012 * breath + .25 * tilt)
    curl = {}
    for side, sign, lag in (("R", -1, 0.0), ("L", 1, .07)):
        turn["clavicle." + side] = rz(sign * .022 * breath)
        turn["upper_arm." + side] = rx(-.03 + .025 * wave(phase, .3 + lag) + .5 * sign * body * .3) @ rz(sign * .035 - .03 * late)
        turn["forearm." + side] = rx(-.13 + .03 * wave(phase, .4 + lag))
        turn["hand." + side] = rx(.05 + .04 * wave(phase, .5 + lag))
        curl[side] = spread(.17, .07, 2 * phase + lag)
    feet = {"R": (np.array([-.62, height(0), -.10]), ry(-.12)), "L": (np.array([.62, height(0), .16]), ry(.14))}
    return rig.pose(pelvis, turn, curl, feet, .14)


# -------------------------------------------------------------------- smash

def smash(rig, t):
    """The authored fist path stays exactly as it was, and so does the body at
    the impact, because aiming and hits read them. The body now winds up, whips
    through and takes the shock, and the free arm balances the blow."""
    local, pelvis = rig.sample("smash", t)
    rot, pos = rig.world(local, pelvis)
    wind = pulse(t, .10, 1.15, 1.28, SMASH_IMPACT - .06)
    after = max(0.0, t - SMASH_IMPACT)
    shock = np.exp(-3.2 * after) * np.sin(TAU * 1.5 * after) if after else 0.0
    late = np.exp(-2.6 * max(0, after - .10)) * np.sin(TAU * 1.5 * max(0, after - .10))
    drag = pulse(after, .35, 1.2, 1.5, 2.9)
    twist = {"pelvis": ry(-.14 * wind) @ rx(-.03 * wind),
             "spine": ry(-.12 * wind) @ rx(-.09 * wind + .05 * shock + .05 * drag),
             "chest": ry(-.14 * wind) @ rx(-.10 * wind + .07 * shock + .06 * drag) @ rz(.07 * wind),
             "neck": ry(.32 * wind) @ rx(.14 * wind + .12 * late - .05 * drag),
             "speaker_left": rz(.16 * late), "speaker_right": rz(-.16 * late),
             "upper_arm.L": rx(-.42 * wind) @ rz(.22 * wind + .05 * late),
             "forearm.L": rx(-.25 * wind), "hand.L": rx(.18 * wind - .10 * late)}
    shift = np.array([-.22 * wind, .16 * wind - .16 * shock, -.30 * wind + .05 * shock])
    new_rot, new_pos, delta = {}, {}, {}
    for bone in rig.bones:
        parent = rig.parent[bone]
        delta[bone] = (delta[parent] if parent else np.eye(3)) @ twist.get(bone, np.eye(3))
        new_rot[bone] = delta[bone] @ rot[bone]
        new_pos[bone] = (new_pos[parent] + new_rot[parent] @ rig.offset[bone] if parent else rig.offset[bone]) if bone != "pelvis" else pos["pelvis"] + shift
    # At the impact the free arm is flung back and out, then falls to the side.
    fling = pulse(t, 1.32, SMASH_IMPACT, SMASH_IMPACT + .35, 4.2)
    if fling:
        settle = ease((t - SMASH_IMPACT) / 1.8)
        carried = new_rot["chest"] @ rig.base_rot["chest"].T
        for bone, swing in (("upper_arm.L", rx(.62 - .45 * settle + .10 * late) @ rz(.38 - .28 * settle)),
                            ("forearm.L", rx(-.42 + .22 * settle)), ("hand.L", rx(-.20 + .25 * settle + .15 * late))):
            carried = carried @ swing
            wanted = to_quaternion(carried @ rig.base_rot[bone])
            new_rot[bone] = to_matrix(slerp(to_quaternion(new_rot[bone]), wanted, fling))
        for bone in rig.bones:
            if bone.startswith("finger_") and bone.endswith(".L"):
                new_rot[bone] = new_rot[rig.parent[bone]] @ to_matrix(local[bone])
    for upper, lower, end in (("thigh.R", "shin.R", "foot.R"), ("thigh.L", "shin.L", "foot.L"), ("upper_arm.R", "forearm.R", "hand.R")):
        restore(rig, rot, pos, new_rot, new_pos, upper, lower, end)
    carried = new_rot["hand.R"] @ rot["hand.R"].T
    for bone in rig.bones:
        if (bone.startswith("finger_") or bone.startswith("socket_")) and rig.parent[bone] and bone.endswith("R"):
            new_rot[bone] = carried @ rot[bone]
    return new_rot, new_pos


def restore(rig, rot, pos, new_rot, new_pos, upper, lower, end):
    """Bend a limb of the moved body so its end keeps the original transform."""
    start = new_pos[upper]
    target = pos[end]
    a, b = np.linalg.norm(pos[lower] - pos[upper]), np.linalg.norm(pos[end] - pos[lower])
    reach = np.linalg.norm(target - start)
    rig.stretch = max(rig.stretch, reach / (a + b))
    axis, old = unit(target - start), unit(pos[end] - pos[upper])
    pole = pos[lower] - pos[upper]
    pole = pole - old * np.dot(pole, old)
    cross, cosine = np.cross(old, axis), np.dot(old, axis)
    k = np.array([[0, -cross[2], cross[1]], [cross[2], 0, -cross[0]], [-cross[1], cross[0], 0]])
    carry = np.eye(3) + k + k @ k / (1 + cosine)
    new_pole = unit(carry @ pole)
    reach = min(reach, (a + b) * .9999)
    along = (a * a - b * b + reach * reach) / (2 * reach)
    joint = start + axis * along + new_pole * np.sqrt(max(0, a * a - along * along))
    target = start + axis * reach
    new_rot[upper] = frame(joint - start, new_pole) @ frame(pos[lower] - pos[upper], pole).T @ rot[upper]
    new_rot[lower] = frame(target - joint, new_pole) @ frame(pos[end] - pos[lower], pole).T @ rot[lower]
    new_rot[end] = rot[end]
    new_pos[lower], new_pos[end] = joint, target


# -------------------------------------------------------------------- build

def frames(rig, name):
    count = round(CLIPS[name] * FPS)
    for i in range(count + 1):
        t = i / FPS
        phase = (i % count) / count if name in LOOPS else 0
        if name in GAITS:
            yield gait(rig, name, phase)
        elif name.startswith("turn_"):
            yield turning(rig, name, phase)
        elif name == "smash":
            yield smash(rig, t)
        else:
            yield standing(rig, name, phase)


class Soles:
    """Skins the lowest foot vertices to measure real ground contact."""

    def __init__(self, rig):
        j = rig.glb.json
        joints = [j["nodes"][i]["name"] for i in j["skins"][0]["joints"]]
        inverse = rig.glb.read(j["skins"][0]["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
        self.sides = {}
        for mesh in j["meshes"]:
            for primitive in mesh["primitives"]:
                at = primitive["attributes"]
                p, w, idx = (rig.glb.read(at[k]) for k in ("POSITION", "WEIGHTS_0", "JOINTS_0"))
                for side in "RL":
                    f = joints.index("foot." + side)
                    pick = (np.where(idx == f, w, 0).sum(1) > .99) & (p[:, 1] < .25)
                    if pick.any():
                        q = np.c_[p[pick], np.ones(pick.sum())] @ inverse[f].T
                        self.sides.setdefault(side, []).append(q[:, :3])
        self.sides = {k: np.concatenate(v) for k, v in self.sides.items()}

    def __call__(self, rot, pos, side):
        return self.sides[side] @ rot["foot." + side].T + pos["foot." + side]


def report(name, poses, soles):
    lowest = {s: [soles(r, p, s) for r, p in poses] for s in "RL"}
    floor = min(v[:, 1].min() for s in "RL" for v in lowest[s])
    line = f"{name:11s} lowest sole {floor:+.3f} m"
    if name in GAITS:
        path = GAITS[name]["path"]
        step = path.stride / (len(poses) - 1)
        slips, gaps = [], []
        for i in range(len(poses) - 1):
            q = i / (len(poses) - 1)
            if q + 1 / (len(poses) - 1) < path.duty:
                a, b = lowest["R"][i], lowest["R"][i + 1]
                k = np.argmin(a[:, 1] + b[:, 1])
                slips.append(abs(b[k, 2] - a[k, 2] + step) * FPS)
                gaps.append(a[:, 1].min())
        line += f", planted sole {min(gaps):+.3f}..{max(gaps):+.3f} m, worst slip {max(slips):.2f} m/s, mean {np.mean(slips):.2f}"
    knees = [np.degrees(np.arccos(np.clip(np.dot(unit(p["shin.R"] - p["thigh.R"]), unit(p["foot.R"] - p["shin.R"])), -1, 1))) for _, p in poses]
    print(line + f", knee bend {min(knees):.0f}..{max(knees):.0f} deg")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--check", action="store_true", help="print the measurements without writing the GLB")
    args = parser.parse_args()
    data = subprocess.run(["git", "show", f"{SOURCE_COMMIT}:{GLB}"], cwd=ROOT, capture_output=True, check=True).stdout
    glb = Glb(data)
    rig = Rig(glb)
    soles = Soles(rig)
    ROCKER.fit(soles.sides["L"] @ rig.base_rot["foot.L"].T)
    built = {}
    for name in CLIPS:
        rig.stretch = 0.0
        poses = list(frames(rig, name))
        report(name, poses, soles)
        print(f"{'':11s} longest reach {rig.stretch * 100:.1f}% of the limb")
        built[name] = [(rig.local(r), p["pelvis"]) for r, p in poses]
    if args.check:
        return
    glb.json["animations"] = [a for a in glb.json["animations"] if a["name"] not in CLIPS]
    for name, poses in built.items():
        times = glb.add(np.arange(len(poses)) / FPS, "SCALAR")
        samplers, channels = [], []

        def track(bone, path, values, kind):
            samplers.append({"input": times, "output": glb.add(values, kind), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": rig.node[bone], "path": path}})

        track("pelvis", "translation", [p for _, p in poses], "VEC3")
        for bone in rig.bones:
            values = np.array([r[bone] for r, _ in poses])
            for i in range(1, len(values)):
                if np.dot(values[i], values[i - 1]) < 0:
                    values[i] *= -1
            track(bone, "rotation", values, "VEC4")
        glb.json["animations"].append({"name": name, "channels": channels, "samplers": samplers,
                                       "extras": {"loop": name in LOOPS, "duration_seconds": CLIPS[name]}})
    glb.json["animations"].sort(key=lambda a: a["name"])
    glb.write(ROOT / GLB)
    print("Wrote", GLB)


if __name__ == "__main__":
    main()
