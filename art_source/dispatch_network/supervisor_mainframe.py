"""The machine wall around the supervisor's terminal: two wings of relay drawers and small tubes under a leaning head.

The origin is on the floor at the wall, in the middle of the machine. The wall is Y = 0. Distances named
`out` run from the wall into the room. The terminal hangs in the bay with its origin at (0, -BAY, 1.62).
Tubes and lamps are one mesh each; UV2.x carries the number of the tube or lamp for the shaders.
"""

import math
import random
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from kit import OUT, Part, circle, finish, fuse, louvres, maker_plate, rect, save  # noqa: E402

TURN = math.radians(41)  # Wings turn in towards whoever stands on the dais.
LEAN = math.radians(20)
HINGE = Vector((0.75, 0.82))  # Where a wing meets the middle: X and out.
WING = 1.38
EAVE, TOP = 2.66, 3.50  # The head starts here and stops under the ceiling.
JUT = 0.24  # The head's lower edge hangs this far in front of the drawers.
MITRE = math.tan(TURN / 2)
BAY = 0.56  # Out from the wall to the terminal's back plate.
DAIS, TREAD = 0.15, 0.34
PITCH = 0.46  # Width of a column; HEAD_PITCH in the narrower head.
HEAD_PITCH = 0.415
TUBE = (0.350, 0.2625)  # 4:3
rng = random.Random(4812)

tubes, lamps = [], []  # (points, faces, uvs)


class Panel:
    """A flat front. Drawn geometry has X along it, Z up it and -Y towards the room."""

    def __init__(self, origin, turn, lean=0.0, base=0.0):
        along = Vector((math.cos(turn), -math.sin(turn), 0))
        out = Vector((-math.sin(turn), -math.cos(turn), 0))
        up = Vector((0, 0, 1))
        front = out * math.cos(lean) - up * math.sin(lean)
        rise = up * math.cos(lean) + out * math.sin(lean)
        self.matrix = Matrix.Translation(Vector((origin[0], -origin[1], base))) @ Matrix(
            (along, -front, rise)).transposed().to_4x4()

    def put(self, target, drawn):
        base = len(target.points)
        target.points += [self.matrix @ p for p in drawn.points]
        target.faces += [[base + i for i in face] for face in drawn.faces]
        target.finishes += drawn.finishes

    def at(self, points):
        return [self.matrix @ Vector(p) for p in points]


def fronts():
    """Left wing, middle and right wing, for the upright part and for the leaning head."""
    end = Vector((HINGE.x + WING * math.cos(TURN), HINGE.y + WING * math.sin(TURN)))
    result = {}
    for name, origin, turn in (("left", Vector((-end.x, end.y)), -TURN), ("middle", Vector((-HINGE.x, HINGE.y)), 0.0),
                               ("right", HINGE, TURN)):
        normal = Vector((-math.sin(turn), math.cos(turn)))
        result[name] = (Panel(origin, turn), Panel(origin + normal * JUT, turn, LEAN, EAVE))
    return result


def outline(jut, side=2.2, back=0.0):
    """Plan of the machine's front with every panel moved out by `jut`."""
    right = [Vector((HINGE.x - MITRE * jut, HINGE.y + jut)),
             Vector((HINGE.x + WING * math.cos(TURN), HINGE.y + WING * math.sin(TURN))) + Vector((-math.sin(TURN), math.cos(TURN))) * jut]
    points = [(-side, back), (-side, 1.2), (-right[1].x, right[1].y), (-right[0].x, right[0].y),
              (right[0].x, right[0].y), (right[1].x, right[1].y), (side, 1.2), (side, back)]
    return points


def ring(plan, z):
    return [Vector((x, -out, z)) for x, out in plan]


def plate(part, x, z, w, h, back, front, name="Network steel", edge="Worn edge", bevel=0.004):
    """Folded sheet with a worn front edge, eighteen triangles."""
    def corners(cut, y):
        return [Vector((x + sx * (w / 2 - cut), y, z + sz * (h / 2 - cut))) for sx, sz in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
    part.loft([corners(0, back), corners(0, front + bevel), corners(bevel, front)], [name, edge], (False, True))
    part.finishes[-1] = name


def handle(part, x, z, w, face):
    part.tube([(x - w / 2, face, z), (x - w / 2, face - 0.030, z), (x + w / 2, face - 0.030, z), (x + w / 2, face, z)], 0.0055, "Worn edge", 6)


def small_lamp(panel, x, z, face):
    """A dome in a dark collar. Returns the collar for the caller's part."""
    points, faces = [], []
    for radius, out in ((0.0105, 0.0), (0.0100, 0.006), (0.0055, 0.0105)):
        points += circle((x, face - out, z), OUT, radius, 6)
    for band in (0, 6):
        faces += [[band + i, band + (i + 1) % 6, band + 6 + (i + 1) % 6, band + 6 + i] for i in range(6)]
    faces.append([12 + i for i in range(6)])
    lamps.append((panel.at(points), faces, [(0.5, 0.5)] * len(points)))


def lamp_row(panel, part, x, z, count, face, pitch=0.034):
    plate(part, x + (count - 1) * pitch / 2, z, count * pitch + 0.012, 0.032, face, face - 0.003, "Dark fitting", "Dark fitting", 0.001)
    for i in range(count):
        small_lamp(panel, x + i * pitch, z, face - 0.003)


def relays(part, x, z, w, h, face):
    """Rows of capped relays in an open tray."""
    rows = max(1, int(h / 0.062))
    columns = int(w / 0.040)
    for row in range(rows):
        zz = z + (row - (rows - 1) / 2) * 0.062
        for column in range(columns):
            if rng.random() < 0.10:
                continue
            xx = x + (column - (columns - 1) / 2) * 0.040
            tone = "Worn edge" if rng.random() < 0.12 else "Bakelite"
            plate(part, xx, zz, 0.030, 0.050, face, face - 0.026, tone, tone, 0.004)


def drawer(panel, part, x, z, h, w):
    """One relay unit: tray, switch panel, vent or blank, with lamps on most."""
    face = -0.014
    kind = rng.choices(("relays", "blank", "vent", "switches"), (4, 3, 2, 3))[0]
    if kind == "relays":
        plate(part, x, z, w - 0.012, h - 0.010, 0.02, 0.012, "Dark fitting", "Dark fitting", 0.001)
        for side in (-1, 1):
            plate(part, x + side * (w / 2 - 0.013), z, 0.014, h - 0.010, 0.02, face, bevel=0.002)
        relays(part, x - 0.030, z, w - 0.110, h - 0.018, 0.012)
        if h > 0.10:
            lamp_row(panel, part, x + w / 2 - 0.066, z, 2, 0.012, 0.028)
        return
    plate(part, x, z, w - 0.012, h - 0.010, 0.02, face)
    for sx in (-1, 1):
        part.turned((x + sx * (w / 2 - 0.022), face, z), OUT, [(0, 0.007), (0.004, 0.0055)], "Screw steel", 6)
    if kind == "blank":
        if h > 0.09:
            for sx in (-1, 1):
                handle(part, x + sx * w * 0.27, z, 0.075, face)
        if rng.random() < 0.7:
            lamp_row(panel, part, x - 0.034, z, 3, face)
    elif kind == "vent":
        rows = max(2, int((h - 0.03) / 0.028))
        for row in range(rows):
            zz = z + (row - (rows - 1) / 2) * 0.028
            plate(part, x + 0.045, zz, w * 0.56, 0.011, face, face - 0.0015, "Dark fitting", "Dark fitting", 0.0005)
        lamp_row(panel, part, x - w / 2 + 0.050, z, 1, face)
    else:
        for i in range(4):
            fuse(part, x - w * 0.30 + i * 0.045, z, face, 1.25)
        lamp_row(panel, part, x + 0.030, z, rng.randint(3, 5), face)


def fill(panel, part, x, bottom, top, w=PITCH):
    z = bottom
    while top - z > 0.05:
        h = rng.choice((0.09, 0.115, 0.14, 0.18))
        if top - z - h < 0.07:
            h = top - z
        drawer(panel, part, x, z + h / 2, h, w)
        z += h


def tube(panel, part, x, z, w=PITCH):
    """A small tube in a rubber-lipped steel hood; behind the glass there is a dark socket."""
    number = len(tubes)
    tw, th = TUBE

    def lip(grow, y, radius=0.02):
        return rect(x, z, tw + grow, th + grow, radius, y, 2)
    part.loft([rect(x, z, w - 0.012, 0.385, 0.003, 0.02, 2), rect(x, z, w - 0.012, 0.385, 0.003, -0.007, 2),
               rect(x, z, w - 0.018, 0.379, 0.003, -0.010, 2), lip(0.050, -0.010, 0.034)],
              ["Network steel", "Worn edge", "Network steel"], (False, False))
    part.loft([lip(0.056, -0.008, 0.034), lip(0.056, -0.058, 0.034), lip(0.046, -0.064, 0.030), lip(0.030, -0.064, 0.026),
               lip(0.022, -0.056, 0.024), lip(0.004, -0.018), lip(0.0, 0.016)],
              ["Network steel", "Worn edge", "Cable rubber", "Cable rubber", "Dark fitting", "Dark fitting"], (False, True))
    # What is left when the tube is gone: its neck socket.
    part.turned((x, 0.014, z), OUT, [(0, 0.030), (0.020, 0.030), (0.020, 0.018), (0.006, 0.018)], ["Bakelite", "Screw steel", "Dark fitting"], 10)
    columns, rows = 8, 6
    points, uvs, faces = [], [], []
    for row in range(rows + 1):
        for column in range(columns + 1):
            u, v = column / columns, row / rows
            a, b = u * 2 - 1, v * 2 - 1
            points.append((x + a * tw / 2, -0.020 - 0.012 * (1 - a * a) * (1 - b * b), z + b * th / 2))
            uvs.append((u, v))
    faces = [[row * (columns + 1) + c, row * (columns + 1) + c + 1, (row + 1) * (columns + 1) + c + 1, (row + 1) * (columns + 1) + c]
             for row in range(rows) for c in range(columns)]
    tubes.append((panel.at(points), faces, uvs))
    return number


def bank(name, items, material):
    """Join numbered shapes. The second UV layer holds the number."""
    points, faces, uvs, numbers = [], [], [], []
    for number, (shape, polygons, coordinates) in enumerate(items):
        base = len(points)
        points += shape
        faces += [[base + i for i in face] for face in polygons]
        uvs += coordinates
        numbers += [number] * len(shape)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.materials.append(finish(material))
    picture, index = mesh.uv_layers.new(name="UVMap"), mesh.uv_layers.new(name="Number")
    for loop in mesh.loops:
        picture.data[loop.index].uv = uvs[loop.vertex_index]
        index.data[loop.index].uv = (numbers[loop.vertex_index], 0)
    for face in mesh.polygons:
        face.use_smooth = True
    built = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(built)
    print(name, len(items))


def case(panels):
    part = Part("Case")
    # Carcass: a dark core just behind the drawers, with the bay cut out for the terminal.
    low = outline(-0.03)
    notch = [(-0.665, low[3][1]), (-0.665, BAY), (0.665, BAY), (0.665, low[4][1])]
    plan = low[:4] + notch + low[4:]
    part.loft([ring(plan, 0.0), ring(plan, EAVE)], "Dark fitting", (False, False))
    slope = math.tan(LEAN)
    rise = TOP - EAVE
    head = [ring(outline(-0.03, 2.18, 0.01), EAVE), ring(outline(JUT - 0.03), EAVE), ring(outline(JUT + rise * slope - 0.03), TOP)]
    part.loft(head, ["Network steel", "Dark fitting"], (True, True))
    # Steel cheeks from the wing ends back to the wall.
    for side in (-1, 1):
        x, out = low[5 if side > 0 else 2]
        for z0, z1 in ((0.0, 1.2), (1.215, 2.4), (2.415, TOP)):
            strip = [(x, out + 0.004), (2.2 * side + 0.004 * side, 1.204), (2.2 * side + 0.004 * side, 0.02), (2.17 * side, 0.02), (x - 0.02 * side, out - 0.03)]
            part.loft([ring(strip, z0), ring(strip, z1)], "Network steel")
    middle, crown = panels["middle"]
    # Lip under the head, and a strip above the terminal.
    for name in ("left", "middle", "right"):
        lower, upper = panels[name]
        drawn = Part("")
        length = 1.5 if name == "middle" else WING
        plate(drawn, length / 2, 0.012, length, 0.030, 0.03, -0.030, "Network steel", "Worn edge", 0.006)
        upper.put(part, drawn)
    drawn = Part("")
    plate(drawn, 0.75, 2.605, 1.5, 0.105, 0.05, -0.02)
    maker_plate(drawn, 0.75, 2.605, -0.02, 1.6)
    # Posts beside the terminal.
    for x in (0.045, 1.455):
        plate(drawn, x, 1.40, 0.088, 2.30, 0.26, -0.03, bevel=0.006)
        for i in range(7):
            drawn.turned((x, -0.03, 0.42 + i * 0.34), OUT, [(0, 0.013), (0.006, 0.013), (0.009, 0.009)], "Screw steel", 6)
    # Kick panel and the ledge the terminal stands on.
    plate(drawn, 0.75, 0.40, 1.33, 0.52, 0.26, -0.14, bevel=0.006)
    louvres(drawn, 0.75, 0.52, 0.90, 6, -0.14, 2.0)
    plate(drawn, 0.75, 0.678, 1.42, 0.036, 0.26, -0.20, "Network steel", "Worn edge", 0.008)
    middle.put(part, drawn)
    for side in ("left", "right"):
        lower, upper = panels[side]
        column = (lambda i: 0.23 + i * PITCH) if side == "right" else (lambda i: WING - 0.23 - i * PITCH)
        drawn = Part("")
        for i in range(4):
            x = i * PITCH
            plate(drawn, x, EAVE / 2, 0.032, EAVE - 0.02, 0.03, -0.030, bevel=0.004)
        fill(lower, drawn, column(0), 0.15, 1.005)
        for row in range(4):
            tube(lower, drawn, column(0), 1.2 + row * 0.39)
        fill(lower, drawn, column(0), 2.565, 2.645)
        fill(lower, drawn, column(1), 0.04, 0.805)
        for row in range(3):
            number = tube(lower, drawn, column(1), 1.0 + row * 0.39)
            if side == "right" and row == 1:
                print("YOURS", number)
        fill(lower, drawn, column(1), 1.975, 2.645)
        fill(lower, drawn, column(2), 0.04, 1.225)
        for row in range(2):
            tube(lower, drawn, column(2), 1.42 + row * 0.39)
        fill(lower, drawn, column(2), 2.005, 2.645)
        lower.put(part, drawn)
        drawn = Part("")
        # The head narrows upwards at the mitre, so its units start from the open end.
        outer = (lambda i: WING - 0.018 - HEAD_PITCH * (i + 0.5)) if side == "right" else (lambda i: 0.018 + HEAD_PITCH * (i + 0.5))
        for i in range(3):
            if i == (1 if side == "right" else 0):
                fill(upper, drawn, outer(i), 0.04, 0.86, HEAD_PITCH)
            else:
                tube(upper, drawn, outer(i), 0.235, HEAD_PITCH)
                fill(upper, drawn, outer(i), 0.44, 0.86, HEAD_PITCH - (0.06 if i == 2 else 0.0))
        upper.put(part, drawn)
    drawn = Part("")
    for i in range(3):
        tube(crown, drawn, 0.75 + (i - 1) * HEAD_PITCH, 0.235, HEAD_PITCH)
    for i in range(2):
        fill(crown, drawn, 0.75 + (i - 0.5) * 0.52, 0.44, 0.86, 0.52)
    crown.put(part, drawn)
    return part.build()


def dais():
    """Welded step with a worn lip and a tread plate the boots walk up."""
    part = Part("Dais")
    plan = [(-0.74, 0.70), (-1.30, 1.22), (-1.30, 1.78), (1.30, 1.78), (1.30, 1.22), (0.74, 0.70)]
    inset = [(-0.74, 0.70), (-1.292, 1.22), (-1.292, 1.772), (1.292, 1.772), (1.292, 1.22), (0.74, 0.70)]
    part.loft([ring(plan, 0.0), ring(plan, DAIS - 0.008), ring(inset, DAIS)], ["Network steel", "Worn edge"], (False, True))
    part.finishes[-1] = "Network steel"
    wedge = [(1.77, DAIS - 0.004), (1.77 + TREAD, 0.006), (1.77 + TREAD, 0.0), (1.77, 0.0)]
    part.loft([[Vector((x, -out, z)) for out, z in wedge] for x in (-0.95, 0.95)], "Network steel")
    for i in range(7):
        t = (i + 0.6) / 7.4
        out, z = 1.77 + TREAD * t, (DAIS - 0.004) * (1 - t) + 0.006 * t
        bar = [(out - 0.010, z), (out - 0.004, z + 0.008), (out + 0.006, z + 0.005), (out + 0.010, z - 0.004)]
        part.loft([[Vector((x, -o, zz)) for o, zz in bar] for x in (-0.93, 0.93)], "Worn edge")
    return part.build()


def cables(name, torn):
    """Trunks from the ceiling into the crown. The torn set has let go of the ceiling and hangs over the front."""
    part = Part(name)
    pick = random.Random(31)
    for i in range(16):
        side = -1 if i % 2 else 1
        radius = pick.uniform(0.013, 0.034)
        foot = Vector((side * pick.uniform(0.12, 1.25), -pick.uniform(1.05, 1.30), TOP - 0.03))
        if torn and i % 3:
            reach = pick.uniform(0.7, 1.9)
            lip = Vector((foot.x, -1.52 - abs(foot.x) * 0.42, TOP + radius))
            path = [foot, foot.lerp(lip, 0.5) + Vector((0, 0, 0.07)), lip]
            for step in range(1, 7):
                t = step / 6
                path.append(lip + Vector((0.10 * math.sin(t * 5 + i), -0.05 - 0.05 * math.sin(t * 3 + i), -reach * t)))
        else:
            head = Vector((foot.x * 1.35 + side * pick.uniform(0.0, 0.25), -pick.uniform(2.0, 2.8), 3.60))
            path = []
            for step in range(10):
                t = step / 9
                sag = math.sin(t * math.pi) * 0.16 * (1 - t * 0.4)
                path.append(foot.lerp(head, t) + Vector((0, 0, max(-sag, TOP + radius * 0.6 - foot.lerp(head, t).z) if t > 0.05 and t < 0.35 else -sag * 0.6)))
            part.turned(head, (0, 0, -1), [(0, radius * 2.0), (0.012, radius * 2.0), (0.030, radius * 1.3)], "Screw steel", 10)
        part.tube(path, radius, "Cable rubber", 6)
        part.turned(foot + Vector((0, 0, -0.01)), (0, 0, 1), [(0, radius * 1.9), (0.045, radius * 1.9), (0.055, radius * 1.3)], "Dark fitting", 10)
    return part.build(smooth=60)


bpy.ops.wm.read_factory_settings(use_empty=True)
fronts_ = fronts()
case(fronts_)
dais()
cables("Cables", False)
cables("CablesTorn", True)
bank("Tubes", tubes, "Phosphor glass")
bank("Lamps", lamps, "Pilot lens")
for item in bpy.context.collection.objects:
    print("TRIS", item.name, sum(len(p.vertices) - 2 for p in item.data.polygons))
save("supervisor_mainframe")
