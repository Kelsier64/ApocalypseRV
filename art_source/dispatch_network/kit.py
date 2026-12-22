"""Shared shapes and finishes for the network's wartime devices.

Points are Blender metres: X right, Z up, and the face the player reads toward -Y.
"""

import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
IMAGES = {name: ROOT / "assets/materials/dispatch_network" / file for name, file in (
    ("Network steel", "steel.jpg"), ("Entry plate", "no_entry.png"))}
SHEET = 0.84  # Metres covered by one repeat of the steel sheet, as on the cab speaker.

# name: (colour, roughness, metallic, glow colour or None)
FINISHES = {
    "Network steel": ((0.075, 0.066, 0.058), 0.68, 0.22, None),
    "Worn edge": ((0.19, 0.165, 0.14), 0.5, 0.55, None),
    "Dark fitting": ((0.022, 0.020, 0.018), 0.6, 0.2, None),
    "Screw steel": ((0.24, 0.22, 0.19), 0.42, 0.7, None),
    "Bakelite": ((0.030, 0.020, 0.015), 0.38, 0.0, None),
    "Cable rubber": ((0.017, 0.016, 0.015), 0.82, 0.0, None),
    "Pilot lens": ((0.10, 0.034, 0.004), 0.22, 0.0, (0.95, 0.40, 0.04)),
    "Phosphor glass": ((0.010, 0.022, 0.016), 0.16, 0.0, None),
    "Tube glass": ((0.16, 0.21, 0.18), 0.12, 0.0, None),
    "Entry plate": ((0.2, 0.2, 0.2), 0.55, 0.4, None),
    "Shade lining": ((0.42, 0.40, 0.34), 0.45, 0.0, None),
    "Bulb": ((0.5, 0.45, 0.35), 0.3, 0.0, (1.0, 0.76, 0.45)),
    "Brass": ((0.34, 0.215, 0.075), 0.42, 0.75, None),
    "Cell jacket": ((0.085, 0.052, 0.030), 0.85, 0.0, None),
    "Radome": ((0.19, 0.18, 0.155), 0.8, 0.0, None),
    "Plinth": ((0.26, 0.255, 0.235), 0.92, 0.0, None),
    "Warning lens": ((0.13, 0.008, 0.005), 0.25, 0.0, (1.0, 0.045, 0.02)),
    "Old asphalt": ((0.075, 0.074, 0.070), 0.95, 0.0, None),
    "Subsoil": ((0.115, 0.080, 0.052), 0.98, 0.0, None),
    "Band paint": ((0.17, 0.045, 0.022), 0.75, 0.0, None),
    "Torn steel": ((0.30, 0.285, 0.26), 0.45, 0.65, None),
    "Gap light": ((0.02, 0.02, 0.02), 0.6, 0.0, (0.62, 0.028, 0.012)),
}


def finish(name):
    found = bpy.data.materials.get(name)
    if found:
        return found
    color, roughness, metallic, glow = FINISHES[name]
    result = bpy.data.materials.new(name)
    shader = next(node for node in result.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if glow:
        shader.inputs["Emission Color"].default_value = (*glow, 1)
        shader.inputs["Emission Strength"].default_value = 1
    if name in IMAGES:
        texture = result.node_tree.nodes.new("ShaderNodeTexImage")
        texture.image = bpy.data.images.load(str(IMAGES[name]))
        result.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])
    return result


def rect(cx, cz, width, height, radius, y, steps=4):
    """Rounded rectangle facing the player, starting at the upper right corner."""
    points = []
    for corner, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for step in range(steps + 1):
            angle = math.pi / 2 * (corner + step / steps)
            points.append(Vector((cx + sx * (width / 2 - radius) + radius * math.cos(angle), y,
                                  cz + sz * (height / 2 - radius) + radius * math.sin(angle))))
    return points


def circle(center, axis, radius, steps):
    axis = Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    return [Vector(center) + radius * (u * math.cos(math.tau * i / steps) + v * math.sin(math.tau * i / steps))
            for i in range(steps)]


class Part:
    """One exported node. Its pivot is where the game moves or lights it."""

    scale = 1.0  # Final size over the drawn size. Steel keeps its real-world grain.

    def __init__(self, name, pivot=(0, 0, 0)):
        self.name, self.pivot = name, Vector(pivot)
        self.points, self.faces, self.finishes = [], [], []

    def add(self, points, faces, name):
        base = len(self.points)
        self.points += [Vector(p) for p in points]
        self.faces += [[base + i for i in face] for face in faces]
        self.finishes += [name] * len(faces)

    def loft(self, rings, finishes, ends=(True, True), closed=False):
        """Bridge rings of equal length. One finish per band; the end caps take the nearest."""
        if isinstance(finishes, str):
            finishes = [finishes] * (len(rings) - (0 if closed else 1))
        base, sides = len(self.points), len(rings[0])
        self.points += [Vector(p) for ring in rings for p in ring]
        for band, name in enumerate(finishes):
            following = (band + 1) % len(rings)
            for i in range(sides):
                j = (i + 1) % sides
                self.faces.append([base + band * sides + i, base + band * sides + j,
                                   base + following * sides + j, base + following * sides + i])
                self.finishes.append(name)
        if closed:
            return
        for wanted, ring, name in ((ends[0], 0, finishes[0]), (ends[1], len(rings) - 1, finishes[-1])):
            if wanted:
                self.faces.append([base + ring * sides + i for i in range(sides)])
                self.finishes.append(name)

    def slab(self, cx, cz, width, height, radius, back, front, name, edge=None, bevel=0.002):
        """Sheet or casting parallel to the wall; `front` is the smaller Y."""
        self.loft([rect(cx, cz, width - 2 * bevel, height - 2 * bevel, max(radius - bevel, 0.0005), back),
                   rect(cx, cz, width, height, radius, back - bevel),
                   rect(cx, cz, width, height, radius, front + bevel),
                   rect(cx, cz, width - 2 * bevel, height - 2 * bevel, max(radius - bevel, 0.0005), front)],
                  [name, name, edge or name])
        self.finishes[-1] = name

    def turned(self, origin, axis, profile, finishes, steps=24, ends=(True, True)):
        origin, axis = Vector(origin), Vector(axis).normalized()
        self.loft([circle(origin + axis * travel, axis, radius, steps) for travel, radius in profile], finishes, ends)

    def tube(self, path, radius, name, steps=12):
        path = [Vector(p) for p in path]
        rings, side = [], None
        for i, point in enumerate(path):
            along = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            side = along.orthogonal().normalized() if side is None else (side - along * side.dot(along)).normalized()
            up = along.cross(side)
            rings.append([point + radius * (side * math.cos(math.tau * k / steps) + up * math.sin(math.tau * k / steps))
                          for k in range(steps)])
        self.loft(rings, name)

    def screw(self, at, axis, radius=0.006):
        """Slotted cheese head on a washer."""
        at, axis = Vector(at), Vector(axis).normalized()
        self.turned(at - axis * 0.001, axis, [(0, radius * 1.4), (0.002, radius * 1.4), (0.0025, radius * 1.25)],
                    "Dark fitting", 16)
        self.turned(at + axis * 0.001, axis, [(0, radius), (0.003, radius), (0.004, radius * 0.75)], "Screw steel", 14)
        side = Matrix.Rotation(at.x * 90 + at.z * 57, 3, axis) @ axis.orthogonal().normalized()
        across = axis.cross(side)
        top = at + axis * 0.0052
        half, thin = side * radius * 0.7, across * radius * 0.13
        ring = [top + half + thin, top - half + thin, top - half - thin, top + half - thin]
        self.loft([[p - axis * 0.001 for p in ring], ring], "Dark fitting")

    def build(self, screen=None, smooth=35):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata([(p - self.pivot) * self.scale for p in self.points], [], self.faces)
        slots = list(dict.fromkeys(self.finishes))
        for slot in slots:
            mesh.materials.append(finish(slot))
        for face, name in zip(mesh.polygons, self.finishes):
            face.material_index = slots.index(name)
        shape = bmesh.new()
        shape.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
        shape.to_mesh(mesh)
        shape.free()
        uv = mesh.uv_layers.new(name="UVMap")
        for face in mesh.polygons:
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for loop in face.loop_indices:
                p = mesh.vertices[mesh.loops[loop].vertex_index].co + self.pivot * self.scale
                if screen:
                    cx, cz, width, height = (value * self.scale for value in screen)
                    uv.data[loop].uv = ((p.x - cx) / width + 0.5, (p.z - cz) / height + 0.5)
                else:
                    # Rust runs follow gravity on every upright face.
                    u, v = ((p.y + 0.31, p.z), (p.x, p.z), (p.x, p.y + 0.57))[axis]
                    uv.data[loop].uv = (u / SHEET + 0.13, v / SHEET + 0.29)
        for face in mesh.polygons:
            face.use_smooth = True
        mesh.set_sharp_from_angle(angle=math.radians(smooth))
        built = bpy.data.objects.new(self.name, mesh)
        built.location = self.pivot * self.scale
        bpy.context.collection.objects.link(built)
        return built


# The parts every device in the family repeats. `face` is the Y of the sheet they sit on, `k` their
# size over the cab screen's, and `screen` the tube as centre X, centre Z, width and height.

OUT = (0, -1, 0)


def louvres(part, x, top, width, rows, face, k=1.0):
    """Pressed louvres shed drips and shade their slots."""
    for row in range(rows):
        z = top - row * 0.0165 * k
        part.slab(x, z - 0.0065 * k, width - 0.012 * k, 0.0055 * k, 0.002 * k, face + 0.002, face - 0.0008, "Dark fitting", bevel=0.0004)
        profile = [(face + 0.001, z + 0.004 * k), (face - 0.0068 * k, z - 0.0036 * k), (face - 0.0060 * k, z - 0.0050 * k),
                   (face + 0.001, z - 0.0036 * k)]
        part.loft([[Vector((x + end * width / 2, y, zz)) for y, zz in profile] for end in (-1, 1)], "Network steel")


def maker_plate(part, x, z, face, k=1.0):
    """Stamped plate with nothing on it."""
    part.slab(x, z, 0.076 * k, 0.034 * k, 0.003 * k, face + 0.001, face - 0.0018 * k, "Screw steel", "Worn edge", 0.0006 * k)
    part.slab(x, z, 0.060 * k, 0.020 * k, 0.002 * k, face, face - 0.0024 * k, "Worn edge", bevel=0.0004 * k)
    for sx in (-1, 1):
        part.turned((x + sx * 0.0338 * k, face - 0.0015 * k, z), OUT,
                    [(0, 0.0024 * k), (0.0012 * k, 0.0024 * k), (0.002 * k, 0.0014 * k)], "Dark fitting", 10)


def lamp_socket(part, x, z, face, k=1.0):
    part.turned((x, face + 0.001 * k, z), OUT,
                [(0, 0.0165 * k), (0.004 * k, 0.0165 * k), (0.0055 * k, 0.0150 * k), (0.0055 * k, 0.0118 * k), (0.002 * k, 0.0115 * k)],
                ["Dark fitting", "Worn edge", "Screw steel", "Dark fitting"], 24)


def key_guard(part, x, z, face, k=1.0):
    def ring(size, radius, out):
        return rect(x, z, size * k, size * k, radius * k, face - out * k)
    part.loft([ring(0.050, 0.007, -0.001), ring(0.050, 0.007, 0.007), ring(0.047, 0.006, 0.0085), ring(0.041, 0.005, 0.0085),
               ring(0.040, 0.005, 0.0005)], ["Dark fitting", "Worn edge", "Worn edge", "Dark fitting"])


def fuse(part, x, z, face, k=1.0):
    """Slotted bakelite fuse cap."""
    part.turned((x, face + 0.001 * k, z), OUT,
                [(0, 0.0112 * k), (0.003 * k, 0.0112 * k), (0.0035 * k, 0.0090 * k), (0.012 * k, 0.0086 * k), (0.0135 * k, 0.0072 * k)],
                ["Screw steel", "Screw steel", "Bakelite", "Bakelite"], 18)
    part.loft([[Vector((x + a * 0.0058 * k, face - out * k, z + b * 0.0011 * k)) for a, b in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
               for out in (0.012, 0.0131)], "Screw steel")


def hood(screen, face, k=1.0):
    """Node: rolled steel visor around the tube with a rubber viewing lip and a deep dark throat."""
    part = Part("Hood")
    x, z, w, h = screen
    top = z + h / 2 + 0.025 * k
    bottom = z - h / 2 - 0.025 * k

    def ring(grow, deep, shallow):
        """The visor projects fully at the top and tapers toward the bottom."""
        points = rect(x, z, w + grow * k, h + grow * k, (0.012 + grow * 0.4) * k, 0)
        return [Vector((p.x, face - k * (shallow + (deep - shallow) * min(max((p.z - bottom) / (top - bottom), 0), 1) ** 0.8), p.z))
                for p in points]

    part.loft([rect(x, z, w + 0.050 * k, h + 0.050 * k, 0.032 * k, face + 0.002),
               ring(0.050, 0.0325, 0.0080), ring(0.0535, 0.0330, 0.0085), ring(0.0535, 0.0390, 0.0145),
               ring(0.0490, 0.0400, 0.0155), ring(0.0410, 0.0400, 0.0155), ring(0.0370, 0.0380, 0.0135),
               ring(0.0370, 0.0300, 0.0060), rect(x, z, w + 0.006 * k, h + 0.006 * k, 0.0150 * k, face + 0.014 * k),
               rect(x, z, w - 0.004 * k, h - 0.004 * k, 0.0130 * k, face + 0.024 * k)],
              ["Network steel"] + ["Cable rubber"] * 5 + ["Dark fitting"] * 3, (False, False))
    return part.build()


def tube_glass(screen, face, k=1.0):
    """Node: bulged glass whose UV covers the picture once."""
    part = Part("Screen")
    x, z, w, h = screen
    columns, rows = 16, 12
    points = []
    for row in range(rows + 1):
        for column in range(columns + 1):
            u, v = column / columns * 2 - 1, row / rows * 2 - 1
            points.append((x + u * w / 2, face + k * (0.0205 - 0.0085 * (1 - u * u) * (1 - v * v) ** 0.9), z + v * h / 2))
    faces = [[row * (columns + 1) + c, row * (columns + 1) + c + 1, (row + 1) * (columns + 1) + c + 1,
              (row + 1) * (columns + 1) + c] for row in range(rows) for c in range(columns)]
    part.add(points, faces, "Phosphor glass")
    built = part.build(screen)
    if built.data.polygons[0].normal.y > 0:
        built.data.flip_normals()
    return built


def pilot_lens(x, z, face, k=1.0):
    pivot = (x, face, z)
    part = Part("PilotLens", pivot)
    part.turned(pivot, OUT, [(0, 0.0117 * k), (0.004 * k, 0.0117 * k), (0.0085 * k, 0.0092 * k), (0.0105 * k, 0.0045 * k)], "Pilot lens", 8)
    return part.build(smooth=5)


def repeat_button(x, z, face, k=1.0):
    pivot = (x, face, z)
    part = Part("RepeatButton", pivot)
    part.slab(x, z, 0.0375 * k, 0.0375 * k, 0.0045 * k, face, face - 0.0125 * k, "Bakelite", bevel=0.0018 * k)
    # Three finger ribs.
    for step in (-1, 0, 1):
        part.slab(x, z + step * 0.008 * k, 0.022 * k, 0.0028 * k, 0.0012 * k, face - 0.012 * k, face - 0.0138 * k, "Bakelite", bevel=0.0005 * k)
    return part.build()


TUBE = 0.25  # Outer radius of the pneumatic tube.


def flange(part, at, axis, bolts=12):
    """Bolted joint ring of the pneumatic tube, 4 cm thick and centred on `at`."""
    at, axis = Vector(at), Vector(axis).normalized()
    part.turned(at - axis * 0.020, axis, [(0, 0.292), (0.004, 0.297), (0.017, 0.297), (0.018, 0.286), (0.022, 0.286), (0.023, 0.297),
                                          (0.036, 0.297), (0.040, 0.292)],
                ["Worn edge", "Network steel", "Dark fitting", "Dark fitting", "Dark fitting", "Network steel", "Worn edge"], 32, (True, True))
    for seat in circle(at, axis, 0.274, bolts):
        part.turned(seat - axis * 0.031, axis, [(0, 0.0095), (0.062, 0.0095)], "Screw steel", 6)


def save(name):
    """Write the editable file for review and the runtime GLB without the shared images."""
    work = ROOT / ".godot/art-work/dispatch_network"
    work.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(work / f"{name}.blend"))
    target = ROOT / f"assets/models/dispatch_network/{name}.glb"
    bpy.ops.export_scene.gltf(filepath=str(target), export_format="GLB", export_yup=True,
                              export_apply=True, export_image_format="NONE")
    print("EXPORTED", target)
