"""Build the WAYFARER driver's seat, dash, side console and hand controls.

Every number is in DriverSeat space: metres, +X right, +Y up, the vehicle's nose toward -Z.
Pass "-- --draft" to save the shapes without baking or exporting.
"""
from math import cos, exp, pi, radians, sin, tau
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit  # noqa: E402

OUT = ROOT / "assets/models/rv_cockpit"
WORK = ROOT / ".godot/art-work/cockpit"
WEAR = ROOT / "assets/materials/industrial/worn_paint.png"
DRAFT = "--draft" in sys.argv
OUT.mkdir(parents=True, exist_ok=True)
WORK.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)

# Fixed by rv/visuals/cockpit.tscn: the steering, gear and parking pivots.
WHEEL = Vector((0, 1.01, -.43))
TILT = radians(68)
AXIS = Vector((0, cos(TILT), sin(TILT)))  # From the hub toward the driver.
GEAR = Vector((.48, .62, -.5))
PARKING = Vector((.48, .60, .02))

# name: sRGB tint, roughness, metallic, share of the vehicle's worn paint, bare edge colour
FINISHES = {
    "Teal enamel": ((.18, .40, .36), .92, 0, 1, (.30, .33, .31)),
    "Grey enamel": ((.32, .37, .38), .90, 0, 1, (.42, .43, .41)),
    "Bare steel": ((.50, .52, .50), .52, .45, .55, (.66, .67, .64)),
    "Dash vinyl": ((.135, .15, .15), .84, 0, 0, (.23, .24, .23)),
    "Black rubber": ((.095, .105, .105), .88, 0, 0, (.17, .175, .17)),
    "Bolster vinyl": ((.17, .255, .235), .72, 0, 0, (.33, .37, .34)),
    "Seat cloth": ((.50, .48, .40), .97, 0, 0, (.60, .58, .50)),
    "Canvas": ((.33, .35, .27), .97, 0, 0, (.44, .45, .37)),
    "Orange piping": ((.60, .25, .08), .85, 0, .6, (.62, .42, .28)),
    "Orange grip": ((.70, .275, .075), .82, 0, .6, (.60, .42, .30)),
    "Bakelite": ((.085, .085, .08), .38, 0, 0, (.20, .19, .17)),
    "Cream enamel": ((.68, .65, .52), .70, 0, .5, (.45, .44, .40)),
    "Cloth tape": ((.42, .44, .43), .80, 0, 0, (.54, .55, .53)),
    "Slot": ((.03, .034, .034), .95, 0, 0, (.03, .034, .034)),
}
parts = []


def linear(rgb):
    return tuple(c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in rgb)


# ---------------------------------------------------------------- shapes

def blender(p):
    return Vector((p[0], -p[2], p[1]))


def add(name, points, faces, finish, matrix=None, smooth=38, bevel=0, segments=2):
    """One closed shell. finish is a name, or one name per face."""
    points = [Vector(p) for p in points]
    if matrix:
        points = [matrix @ p for p in points]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([blender(p) for p in points], [], faces)
    names = [finish] * len(faces) if isinstance(finish, str) else finish
    slots = list(dict.fromkeys(names))
    for slot in slots:
        mesh.materials.append(material(slot))
    for face, slot in zip(mesh.polygons, names):
        face.material_index = slots.index(slot)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    shape = bmesh.new()
    shape.from_mesh(mesh)
    if bevel:
        edges = [e for e in shape.edges if e.calc_face_angle(0) > radians(28)]
        bmesh.ops.bevel(shape, geom=edges, offset=bevel, segments=segments, profile=.5, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    shape.to_mesh(mesh)
    shape.free()
    for face in mesh.polygons:
        face.use_smooth = True
    mesh.set_sharp_from_angle(angle=radians(smooth))
    parts.append(obj)
    return obj


def loft(name, rings, finish, closed=False, **kwargs):
    sides, count = len(rings[0]), len(rings)
    points = [p for ring in rings for p in ring]
    faces, names = [], []
    for band in range(count if closed else count - 1):
        after = (band + 1) % count
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([band*sides + i, band*sides + j, after*sides + j, after*sides + i])
            names.append(finish if isinstance(finish, str) else finish[band])
    if not closed:
        faces += [list(range(sides))[::-1], [(count - 1)*sides + i for i in range(sides)]]
        names += [names[0], names[-1]]
    return add(name, points, faces, names, **kwargs)


def turn(center, degrees):
    """Rotation about X at a point. Positive tips the top toward the driver."""
    return Matrix.Translation(Vector(center)) @ Matrix.Rotation(radians(degrees), 4, "X")


def box(name, center, size, finish, radius=.006, pitch=0, segments=2):
    x, y, z = (s / 2 for s in size)
    ring = [(-x, -z), (x, -z), (x, z), (-x, z)]
    return loft(name, [[(a, h, b) for a, b in ring] for h in (-y, y)], finish,
                matrix=turn(center, pitch), bevel=radius, segments=segments)


def prism(name, outline, x0, x1, finish, radius=.01, segments=2):
    """Outline in (y, z), extruded across the vehicle."""
    return loft(name, [[(x, y, z) for y, z in outline] for x in (x0, x1)], finish, bevel=radius, segments=segments)


def ring(center, axis, radius, sides):
    axis = Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    return [Vector(center) + radius * (u*cos(tau*i/sides) + v*sin(tau*i/sides)) for i in range(sides)]


def lathe(name, origin, axis, profile, finish, sides=24, **kwargs):
    """Profile lists (travel along the axis, radius)."""
    origin, axis = Vector(origin), Vector(axis).normalized()
    return loft(name, [ring(origin + axis*t, axis, r, sides) for t, r in profile], finish, **kwargs)


def tube(name, path, radius, finish, sides=8, flat=1):
    path = [Vector(p) for p in path]
    rings, side = [], None
    for i, point in enumerate(path):
        along = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        side = Vector((1, 0, 0)) if side is None and abs(along.x) < .5 else (side or along.orthogonal())
        side = (side - along * side.dot(along)).normalized()
        up = along.cross(side)
        rings.append([point + radius*(side*cos(tau*k/sides) + up*sin(tau*k/sides)*flat) for k in range(sides)])
    return loft(name, rings, finish, smooth=50)


def bend(points, radius, steps=4):
    points = [Vector(p) for p in points]
    path = [points[0]]
    for before, corner, after in zip(points, points[1:], points[2:]):
        a = corner + (before - corner).normalized()*radius
        b = corner + (after - corner).normalized()*radius
        path += [a.lerp(corner, i/steps).lerp(corner.lerp(b, i/steps), i/steps) for i in range(steps + 1)]
    return path + [points[-1]]


def bolt(at, axis, radius=.009):
    lathe("Bolt", Vector(at) - Vector(axis).normalized()*.002, axis,
          [(0, radius*1.5), (.004, radius*1.5), (.0045, radius), (.009, radius), (.0105, radius*.75)], "Bare steel", 6, smooth=25)


def smoothstep(a, b, x):
    t = min(max((x - a) / (b - a), 0), 1)
    return t*t*(3 - 2*t)


class Pad:
    """Upholstered block. Local axes: u across, v along, w out of the padded face."""

    def __init__(self, half, radius, relief, matrix):
        self.half, self.radius, self.relief, self.matrix = Vector(half), radius, relief, matrix

    def at(self, point):
        inner = self.half - Vector((self.radius,)*3)
        core = Vector(min(max(p, -i), i) for p, i in zip(point, inner))
        normal = (Vector(point) - core).normalized()
        return self.relief(core + normal*self.radius, normal)

    def lines(self, axis, extra=(), step=.09):
        h, r = self.half[axis], self.radius
        edge = [h, h - r*.29, h - r*.68, h - r]
        inner = max(1, round(2*(h - r)/step))
        found = [-e for e in edge] + edge + list(extra)
        for i in range(1, inner):
            value = -(h - r) + 2*(h - r)*i/inner
            if all(abs(value - e) > step*.3 for e in extra):
                found.append(value)
        return sorted(set(round(f, 5) for f in found))

    def build(self, name, finish, us=(), vs=(), steps=(.09, .09, .09)):
        lines = [self.lines(0, us, steps[0]), self.lines(1, vs, steps[1]), self.lines(2, (), steps[2])]
        index, points, faces, names = {}, [], [], []

        def vertex(p):
            key = tuple(round(c, 5) for c in p)
            if key not in index:
                index[key] = len(points)
                points.append(self.at(p))
            return index[key]
        for axis in range(3):
            a, b = (axis + 1) % 3, (axis + 2) % 3
            for sign in (-1, 1):
                for i in range(len(lines[a]) - 1):
                    for j in range(len(lines[b]) - 1):
                        quad = []
                        for da, db in ((0, 0), (1, 0), (1, 1), (0, 1)):
                            p = [0, 0, 0]
                            p[axis], p[a], p[b] = sign*self.half[axis], lines[a][i + da], lines[b][j + db]
                            quad.append(p)
                        faces.append([vertex(p) for p in quad])
                        middle = [sum(p[k] for p in quad)/4 for k in range(3)]
                        names.append(finish if isinstance(finish, str) else finish(*middle))
        pad = add(name, points, faces, names, matrix=self.matrix, smooth=70)
        # The pleat lines also cross the flat faces nobody sees; merge those back.
        shape = bmesh.new()
        shape.from_mesh(pad.data)
        bmesh.ops.dissolve_limit(shape, angle_limit=radians(1.2), verts=shape.verts, edges=shape.edges, delimit={"MATERIAL"})
        shape.to_mesh(pad.data)
        shape.free()
        pad.data.set_sharp_from_angle(angle=radians(70))
        return pad


# ---------------------------------------------------------------- seat

PANEL, PLEATS = .2, 8


def pleat(x):
    if abs(x) >= PANEL:
        return 0
    t = (x + PANEL) / (2*PANEL/PLEATS) % 1
    return .012 * (1 - abs(2*t - 1)**3)


PLEAT_LINES = sorted({round(s*(-PANEL + 2*PANEL/PLEATS*(i + t)), 5) for i in range(PLEATS) for t in (0, .1, .5, .9) for s in (1, -1)})
SEAMS = [s*x for s in (-1, 1) for x in (PANEL + .012, .255)]


def frame(origin, u, v, w):
    m = Matrix((u, v, w)).transposed().to_4x4()
    m.translation = Vector(origin)
    return m


def cushion_relief(p, n):
    top, front = max(n.z, 0), max(n.y, 0)
    side = smoothstep(PANEL + .002, .262, abs(p.x)) * (1 - smoothstep(.285, .33, abs(p.x))*.55)
    lift = pleat(p.x)*max(top, front) + top*(.036*side)
    # Years of one driver: the left of centre has sunk the most.
    lift -= top*.014*exp(-((p.x + .02)/.16)**2 - ((p.y + .05)/.17)**2)
    q = p + n*lift
    q.z -= .026*smoothstep(.10, .27, p.y)*(1 if p.z > 0 else .2)
    return q


def back_relief(p, n):
    out, top = max(n.z, 0), max(n.y, 0)
    side = smoothstep(PANEL + .002, .258, abs(p.x)) * (1 - smoothstep(.28, .32, abs(p.x))*.55)
    lift = pleat(p.x)*max(out, top) + out*.034*side*(1 - .6*smoothstep(.05, .32, p.y))
    lift += out*.020*exp(-((p.y + .15)/.11)**2)
    q = p + n*lift
    return taper(q)


def taper(q):
    q.x *= 1 - .15*smoothstep(-.02, .34, q.y)
    return q


def piping(pad, face, v0, v1):
    for side in (-1, 1):
        path = [pad.matrix @ (pad.at((side*(PANEL + .003), v0 + (v1 - v0)*i/14, pad.half.z)) + Vector((0, 0, .002))) for i in range(15)]
        tube(face + " piping", path, .0062, "Orange piping", 6)


def cloth(x, v, w):
    return "Seat cloth" if abs(x) < PANEL and w > -.03 else "Bolster vinyl"


def cushion_cloth(x, v, w):
    return cloth(x, v, w) if v > -.25 else "Bolster vinyl"  # The rear edge shows below the back tray.


def seat():
    # Slides bolt to the floor; the riser, bellows and pan stack on top of them.
    box("Floor plate", (0, .014, .085), (.48, .028, .58), "Grey enamel", .006)
    for x in (-.165, .165):
        box("Slide rail", (x, .046, .085), (.052, .038, .60), "Bare steel", .005)
        box("Slide shoe", (x, .068, .085), (.074, .024, .46), "Black rubber", .005)
        for z in (-.165, .335):
            bolt((x + (.052 if x > 0 else -.052), .028, z), (0, 1, 0))
    box("Riser", (0, .125, .085), (.43, .10, .44), "Grey enamel", .012)
    for x in (-.217, .217):
        box("Riser pressing", (x, .125, .085), (.010, .058, .32), "Grey enamel", .004)

    def fold(y, w, d):
        points = []
        r = .055
        for k, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(4):
                a = pi/2*(k + i/3)
                points.append((sx*(w/2 - r) + r*cos(a), y, .085 + sz*(d/2 - r) + r*sin(a)))
        return points
    levels, folds = [], 6
    for i in range(folds*2 + 1):
        wide = i % 2
        levels.append(fold(.170 + .350*i/(folds*2), .40 if wide else .345, .41 if wide else .355))
    loft("Bellows", levels, "Black rubber", smooth=20)
    box("Suspension head", (0, .528, .085), (.44, .022, .45), "Bare steel", .005)
    box("Seat pan", (0, .562, .085), (.625, .058, .515), "Teal enamel", .014)

    base = Pad((.33, .27, .085), .052, cushion_relief,
               frame((0, .672, .085), (1, 0, 0), (0, 0, -1), (0, 1, 0)))
    base.build("Seat cushion", cushion_cloth, PLEAT_LINES + SEAMS, steps=(.09, .055, .08))
    piping(base, "Cushion", -.235, .262)

    lean = radians(8)
    back = frame((0, 1.07, .30), (1, 0, 0), (0, cos(lean), sin(lean)), (0, sin(lean), -cos(lean)))
    rest = Pad((.32, .335, .066), .050, back_relief, back)
    rest.build("Backrest", cloth, PLEAT_LINES + SEAMS, steps=(.09, .055, .08))
    piping(rest, "Backrest", -.300, .325)
    # Pressed steel tray closes the rear, seen by anyone walking up the cab.
    tray = back @ Matrix.Translation((0, 0, -.076))
    Pad((.312, .330, .022), .018, lambda p, n: taper(p.copy()), tray).build("Back tray", "Teal enamel", steps=(.2, .08, .1))
    rim = back @ Matrix.Translation((0, .115, -.099))
    Pad((.215, .155, .007), .006, lambda p, n: p.copy(), rim).build("Tray pressing", "Teal enamel", steps=(.3, .3, .1))
    for x in (-.255, .255):
        for v in (-.27, .02):
            at = back @ Vector((x*(1 if v < 0 else .985), v, -.097))
            bolt(at, back.to_3x3() @ Vector((0, 0, -1)), .008)
    pocket = back @ Matrix.Translation((0, -.17, -.106))
    Pad((.205, .115, .021), .019, lambda p, n: p + Vector((0, 0, -.018*max(-n.z, 0)*smoothstep(.12, -.06, p.y)*cos(p.x*6))), pocket
        ).build("Map pocket", "Canvas", steps=(.06, .06, .1))
    hem = back @ Matrix.Translation((0, -.058, -.113))
    Pad((.208, .012, .019), .007, lambda p, n: p.copy(), hem).build("Pocket hem", "Orange piping", steps=(.2, .2, .1))
    for x in (-.075, .075):
        tube("Headrest post", [back @ Vector((x, v, -.012)) for v in (.29, .42)], .0085, "Bare steel", 10)
        lathe("Post collar", back @ Vector((x*1.0, .335, -.012)), back.to_3x3() @ Vector((0, 1, 0)),
              [(0, .019), (.012, .019), (.016, .014)], "Black rubber", 12)

    def head_relief(p, n):
        q = p.copy()
        q.z += .012*max(n.z, 0)*(p.x/.17)**2
        q.x *= 1 - .06*(p.y/.082)
        return q
    head = back @ Matrix.Translation((0, .462, -.006))
    Pad((.172, .078, .052), .042, head_relief, head).build("Headrest", lambda x, v, w: "Seat cloth" if abs(x) < .118 and w > .03 else "Bolster vinyl",
                                                         (-.118, .118), steps=(.06, .05, .05))

    # Recliner hinges tie the pan to the back tray.
    for side in (-1, 1):
        x = side*.338
        box("Hinge plate", (x, .69, .335), (.010, .27, .060), "Bare steel", .003, 8)
        lathe("Hinge cap", (x + side*.003, .640, .325), (side, 0, 0), [(0, .046), (.008, .046), (.012, .036)], "Grey enamel", 20)
        box("Hinge foot", (side*.327, .565, .30), (.030, .034, .11), "Bare steel", .003)
    # Adjusters on the door side, clear of the side console.
    tube("Recline lever", bend([(-.335, .640, .325), (-.358, .640, .325), (-.362, .655, .235), (-.362, .672, .185)], .02), .007, "Bare steel")
    tube("Recline grip", [(-.362, .652, .245), (-.362, .678, .170)], .0125, "Orange grip", 10)
    tube("Height lever", [(-.29, .560, -.09), (-.352, .566, -.095)], .007, "Bare steel")
    lathe("Height knob", (-.345, .566, -.095), (-1, .06, 0), [(0, .013), (.006, .019), (.020, .019), (.027, .012)], "Bakelite", 14)
    lathe("Weight dial", (.10, .562, -.170), (0, 0, -1), [(0, .030), (.006, .030), (.008, .024), (.024, .022), (.027, .017)], "Bakelite", 16)
    tube("Slide bar", bend([(-.165, .060, -.17), (-.165, .062, -.232), (.165, .062, -.232), (.165, .060, -.17)], .035), .0075, "Bare steel")


# ---------------------------------------------------------------- dash, pedals and side console

KNEE = 10.9  # Degrees the lower panel leans, top toward the driver.


def knee(y):
    return -1.035 + (y - .60)*.05/.26


def dash():
    # The instrument binnacle stands on the crown; the tablet bracket needs it flat at y 1.03.
    prism("Crown pad", [(1.03, -1.555), (1.03, -.990), (1.019, -.960), (.985, -.945), (.93, -.955), (.855, -.975), (.855, -1.555)],
          -.72, .72, "Dash vinyl", .011, 3)
    for side in (-1, 1):
        box("Demister", (side*.33, 1.031, -1.44), (.54, .008, .058), "Slot", .002, segments=1)
        for i in range(13):
            box("Demister rib", (side*.33 + (i - 6)*.041, 1.034, -1.44), (.010, .008, .060), "Black rubber", .0015, segments=1)
    prism("Knee panel", [(.862, knee(.862)), (.60, knee(.60)), (.578, -1.062), (.578, -1.53), (.862, -1.53)], -.675, .675, "Grey enamel", .009)
    prism("Foot well", [(.585, -1.085), (.17, -1.048), (0, -1.0), (0, -1.50), (.585, -1.50)], -.60, .60, "Teal enamel", .010)
    slope = -5.1
    box("Well pressing", (0, .385, -1.0655), (1.02, .27, .016), "Teal enamel", .006, slope)
    for x in (-.545, .545):
        for y in (.30, .52):
            bolt((x, y, -1.085 + (.585 - y)*.0892), (0, .09, 1))
    box("Kick strip", (0, .095, -1.026), (1.10, .10, .010), "Bare steel", .003, -15.7)

    # Glove box on the passenger side.
    y = .728
    box("Glove box gap", (.425, y, knee(y)), (.392, .188, .008), "Slot", .003, KNEE)
    box("Glove box door", (.425, y, knee(y) + .006), (.378, .174, .018), "Grey enamel", .006, KNEE)
    box("Glove box pressing", (.425, y - .020, knee(y - .020) + .015), (.300, .090, .010), "Grey enamel", .004, KNEE)
    box("Latch plate", (.425, y + .058, knee(y + .058) + .017), (.074, .034, .008), "Bare steel", .003, KNEE)
    lathe("Latch", (.425, y + .058, knee(y + .058) + .018), (0, -.19, .98), [(0, .013), (.012, .013), (.015, .010)], "Bakelite", 12)
    for x in (.29, .56):
        tube("Glove box hinge", [(x - .03, .637, knee(.637) + .010), (x + .03, .637, knee(.637) + .010)], .007, "Bare steel", 8)

    # Fresh-air outlet and two pull knobs by the driver's left knee.
    out = Vector((0, -sin(radians(KNEE)), cos(radians(KNEE))))
    centre = Vector((-.47, .728, knee(.728)))
    lathe("Air outlet", centre - out*.002, out, [(0, .078), (.012, .078), (.018, .070), (.018, .061), (.003, .059)],
          ["Black rubber", "Bare steel", "Bare steel", "Slot"], 28)
    for i in range(-2, 3):
        half = (.059**2 - (i*.021)**2)**.5
        box("Air vane", centre + out*.010 + Vector((0, i*.021, i*.021*.19)), (2*half, .004, .017), "Black rubber", .001, KNEE + 32, 1)
    lathe("Vane tab", centre + out*.010, out, [(0, .009), (.014, .009), (.017, .006)], "Orange grip", 10)
    for x, finish in ((-.315, "Bakelite"), (-.235, "Bakelite")):
        at = Vector((x, .755, knee(.755)))
        lathe("Knob escutcheon", at - out*.002, out, [(0, .023), (.005, .023), (.007, .019)], "Bare steel", 18)
        lathe("Pull knob", at, out, [(0, .006), (.018, .006), (.020, .015), (.031, .017), (.036, .012)], finish, 16)
    box("Fuse cover", (-.275, .665, knee(.665) + .003), (.170, .062, .014), "Black rubber", .004, KNEE)
    for x in (-.645, -.13, .13, .645):
        for yy in (.63, .83):
            if abs(x) > .2 or yy < .7:
                bolt((x, yy, knee(yy)), out, .007)

    column()
    pedals()
    side_console()


def column():
    lathe("Column shroud", WHEEL, -AXIS, [(.082, .046), (.088, .054), (.205, .054), (.232, .040), (.62, .039)],
          ["Black rubber", "Black rubber", "Black rubber", "Grey enamel"], 24)
    lathe("Column clamp", WHEEL, -AXIS, [(.300, .043), (.304, .046), (.336, .046), (.340, .043)], "Bare steel", 24)
    lathe("Column gaiter", WHEEL, -AXIS, [(.530, .042), (.536, .049), (.548, .045), (.556, .053), (.570, .048), (.600, .058)], "Black rubber", 24)
    root = WHEEL - AXIS*.150
    tube("Signal stalk", bend([root + Vector((-.045, 0, 0)), root + Vector((-.10, .004, 0)), root + Vector((-.185, .028, .018))], .03), .0058, "Bare steel", 8)
    tip = root + Vector((-.185, .028, .018))
    lathe("Stalk tip", tip + Vector((.028, -.008, -.006)), (-.085, .024, .018), [(0, .007), (.004, .0105), (.040, .0115), (.046, .007)], "Bakelite", 12)
    lathe("Ignition barrel", WHEEL - AXIS*.165 + Vector((.040, -.02, 0)), (.92, -.38, 0), [(0, .019), (.026, .019), (.030, .015)], "Bare steel", 14)


def pedals():
    # The driving pose holds the soles toe-down at these heights.
    for name, x, y, z, w, d in (("Brake", -.18, .308, -.530, .155, .115), ("Throttle", .13, .288, -.550, .088, .205)):
        pitch = -6
        box(name + " plate", (x, y - .010, z), (w - .012, .012, d - .010), "Bare steel", .003, pitch)
        box(name + " tread", (x, y + .003, z), (w, .018, d), "Black rubber", .006, pitch)
        rows = 4 if d < .15 else 7
        for i in range(rows):
            dz = (i - (rows - 1)/2)*d*.86/rows
            box(name + " grip", (x, y + .013 + dz*.105, z + dz), (w - .026, .008, .010), "Black rubber", .002, pitch, 1)
        path = bend([(x, y - .016, z - .010), (x, y - .030, z - .17), (x, y + .055, z - .335), (x, .66, -1.01)], .07, 5)
        tube(name + " arm", path, .0135, "Bare steel", 8, .62)


def side_console():
    x0, x1 = .362, .602
    prism("Console plinth", [(0, -.665), (0, .095), (.07, .095), (.07, -.665)], x0 + .014, x1 - .014, "Black rubber", .004, 1)
    prism("Console body", [(.055, -.690), (.055, .120), (.566, .120), (.592, .094), (.592, -.662), (.566, -.690)], x0, x1, "Teal enamel", .012)
    box("Console deck", (.482, .593, -.284), (.206, .014, .735), "Grey enamel", .005)
    box("Aisle cover", (x1 + .001, .325, -.285), (.012, .345, .600), "Teal enamel", .004)
    for z in (-.555, -.015):
        for y in (.185, .465):
            bolt((x1 + .006, y, z), (1, 0, 0), .008)
    box("Cover grip", (x1 + .008, .458, -.285), (.012, .022, .130), "Slot", .003, segments=1)
    for i in range(5):
        box("Rear louvre", (.482, .43 - i*.032, .121), (.150, .008, .014), "Black rubber", .002, 28, 1)
    # Gear gate: a raised ring traps the boot.
    lathe("Gate ring", (GEAR.x, .598, GEAR.z), (0, 1, 0), [(0, .092), (.018, .092), (.026, .084), (.028, .076), (.027, .070), (.006, .068)],
          ["Bare steel", "Bare steel", "Bare steel", "Bare steel", "Slot"], 28)
    for k in range(4):
        a = pi/4 + k*pi/2
        bolt((GEAR.x + .108*cos(a)*.86, .600, GEAR.z + .118*sin(a)), (0, 1, 0), .006)
    # Parking brake ears and the slot its handle folds into.
    for dx in (-.028, .028):
        prism("Brake ear", [(.592, -.050), (.592, .075), (.612, .070), (.636, .030), (.636, .008), (.612, -.035)],
              PARKING.x + dx - .005, PARKING.x + dx + .005, "Bare steel", .002, 1)
    lathe("Brake pivot", (PARKING.x - .040, .612, PARKING.z), (1, 0, 0), [(0, .009), (.004, .012), (.076, .012), (.080, .009)], "Bare steel", 10)
    box("Brake slot", (PARKING.x, .6005, -.145), (.040, .004, .230), "Slot", .001, segments=1)


# ---------------------------------------------------------------- hand controls, each about its own pivot

def steering_wheel():
    """Local +Y faces the driver and +Z is the lower spoke."""
    major, minor, steps, sides = .2225, .0172, 60, 10
    rings, names = [], []
    for i in range(steps):
        a = tau*i/steps
        taped = 27 <= i <= 33
        r = minor + (.0022 if taped else 0)
        radial = Vector((cos(a), 0, sin(a)))
        section = []
        for k in range(sides):
            b = tau*k/sides
            grip = 1 - .13*max(-sin(b), 0)*(i % 3 == 0)  # Finger notches behind the rim.
            section.append(radial*(major + r*cos(b)) + Vector((0, r*sin(b)*grip, 0)))
        rings.append(section)
        names.append("Cloth tape" if taped and i < 33 else "Black rubber")
    loft("Rim", rings, names, closed=True, smooth=45)
    for spoke in range(3):
        turned = Matrix.Rotation(tau*spoke/3, 4, "Y")
        # Pressed strip: narrow at the rim, wider and lower at the hub.
        def section(z, y, half, thick):
            lip = thick*1.9
            return [Vector(p) for p in ((-half, y - thick, z), (half, y - thick, z), (half, y + lip, z), (half*.72, y + lip, z),
                                        (half*.60, y + thick, z), (-half*.60, y + thick, z), (-half*.72, y + lip, z), (-half, y + lip, z))]
        loft("Spoke", [section(.030, -.036, .030, .0040), section(.075, -.034, .026, .0036), section(.150, -.016, .020, .0034),
                       section(.200, -.002, .018, .0034), section(.216, .000, .018, .0034)], "Bare steel", matrix=turned, smooth=25)
    lathe("Hub", (0, -.074, 0), (0, 1, 0), [(0, .034), (.010, .046), (.030, .060), (.046, .062), (.052, .058)], "Grey enamel", 28)
    lathe("Horn ring", (0, -.023, 0), (0, 1, 0), [(0, .054), (.008, .054), (.012, .049), (.012, .042)], "Bare steel", 28)
    lathe("Horn button", (0, -.022, 0), (0, 1, 0), [(0, .043), (.013, .043), (.020, .036), (.0235, .022), (.0245, .008)],
          ["Black rubber", "Black rubber", "Black rubber", "Orange grip"], 24)


def gear_lever():
    folds = [(-.014, .064), (-.004, .066), (.004, .054), (.014, .057), (.022, .044), (.032, .046), (.040, .033), (.050, .034), (.058, .021), (.074, .017)]
    lathe("Boot", (0, 0, 0), (0, 1, 0), folds, "Black rubber", 20, smooth=20)
    tube("Shaft", bend([(0, .05, 0), (0, .15, .004), (0, .245, 0)], .05), .0095, "Bare steel", 10)
    lathe("Knob collar", (0, .222, 0), (0, 1, 0), [(0, .012), (.004, .0155), (.014, .0155)], "Bare steel", 14)
    lathe("Knob", (0, .232, 0), (0, 1, 0), [(0, .015), (.010, .023), (.024, .032), (.040, .035), (.054, .031), (.064, .021), (.068, .010)],
          ["Bakelite"]*5 + ["Cream enamel"], 20)


def parking_lever():
    lathe("Pivot eye", (-.018, .012, 0), (1, 0, 0), [(0, .021), (.003, .024), (.033, .024), (.036, .021)], "Bare steel", 16)
    tube("Arm", bend([(0, .012, .005), (0, .020, -.06), (0, .024, -.20)], .04), .0125, "Bare steel", 10)
    lathe("Grip", (0, .0235, -.165), (0, .012, -1), [(0, .015), (.006, .0205), (.035, .0215), (.040, .0185), (.047, .0215), (.066, .0215), (.071, .0185),
                                                    (.078, .0215), (.097, .0215), (.102, .0185), (.109, .0215), (.140, .0205), (.150, .016)], "Orange grip", 14)
    lathe("Release button", (0, .0250, -.312), (0, .012, -1), [(0, .009), (.014, .009), (.018, .006)], "Bare steel", 12)


# ---------------------------------------------------------------- finishes

def material(name):
    """Procedural finish. Emission carries the baked colour; the image node receives the bake."""
    found = bpy.data.materials.get(name)
    if found:
        return found
    tint, rough, metal, share, bare = FINISHES[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    tree.nodes.clear()
    link = tree.links.new

    def node(kind, **settings):
        made = tree.nodes.new("ShaderNode" + kind)
        for key, value in settings.items():
            setattr(made, key, value)
        return made

    def math(kind, a, b=None, clamp=False):
        made = node("Math", operation=kind, use_clamp=clamp)
        for socket, value in zip(made.inputs, (a, b)):
            if value is None:
                continue
            if isinstance(value, (int, float)):
                socket.default_value = value
            else:
                link(value, socket)
        return made.outputs[0]

    def mix(factor, a, b, blend="MIX"):
        made = node("Mix", data_type="RGBA", blend_type=blend)
        sockets = [s for s in made.inputs if s.enabled]
        for socket, value in zip(sockets, (factor, a, b)):
            if isinstance(value, (int, float)):
                socket.default_value = value
            elif isinstance(value, tuple):
                socket.default_value = (*value, 1)
            else:
                link(value, socket)
        return next(s for s in made.outputs if s.enabled)

    def noise(scale, detail=4, stretch=None):
        source = place.outputs["Object"]
        if stretch:
            mapping = node("Mapping")
            mapping.inputs["Scale"].default_value = stretch
            link(source, mapping.inputs["Vector"])
            source = mapping.outputs[0]
        made = node("TexNoise")
        made.inputs["Scale"].default_value = scale
        made.inputs["Detail"].default_value = detail
        link(source, made.inputs["Vector"])
        return made.outputs[0]

    def band(value, low, high):
        return math("DIVIDE", math("SUBTRACT", value, low), high - low, True)

    place = node("TexCoord")
    color = linear(tint)
    base = mix(0, color, color)
    if share:
        mapping = node("Mapping")
        mapping.inputs["Scale"].default_value = (.65, .65, .65)
        link(place.outputs["Object"], mapping.inputs["Vector"])
        paint = node("TexImage", projection="BOX", projection_blend=.15)
        paint.image = bpy.data.images.load(str(WEAR), check_existing=True)
        link(mapping.outputs[0], paint.inputs["Vector"])
        base = mix(share, base, mix(1.0, base, paint.outputs[0], "MULTIPLY"))
    if name in ("Seat cloth", "Canvas"):
        weave = node("TexChecker")
        weave.inputs["Scale"].default_value = 190
        weave.inputs["Color1"].default_value = (.80, .80, .80, 1)
        weave.inputs["Color2"].default_value = (1.12, 1.12, 1.12, 1)
        link(place.outputs["Object"], weave.inputs["Vector"])
        base = mix(1.0, base, weave.outputs[0], "MULTIPLY")
        stain = band(noise(5.5, 5), .50, .66)
        base = mix(math("MULTIPLY", stain, .62), base, linear((.27, .225, .16)))
    if name == "Bolster vinyl":
        # Dry vinyl cracks along the bolsters and pales where the driver slides across it.
        crack = node("TexVoronoi", feature="DISTANCE_TO_EDGE")
        crack.inputs["Scale"].default_value = 88
        wander = node("VectorMath", operation="ADD")
        link(place.outputs["Object"], wander.inputs[0])
        link(math("MULTIPLY", noise(26, 3), .05), wander.inputs[1])
        link(wander.outputs[0], crack.inputs["Vector"])
        lines = math("SUBTRACT", 1.0, band(crack.outputs["Distance"], .015, .075))
        base = mix(math("MULTIPLY", band(noise(3.4, 5), .46, .70), .45), base, linear((.27, .335, .30)))
        base = mix(math("MULTIPLY", lines, math("MULTIPLY", band(noise(5.5, 4), .54, .68), .55)), base, linear((.42, .40, .32)))
    base = mix(math("MULTIPLY", band(noise(9, 6), .35, .75), .34), base, mix(1.0, base, (.45, .43, .40), "MULTIPLY"))

    geometry = node("NewGeometry")
    rounded = node("Bevel", samples=6)
    rounded.inputs["Radius"].default_value = .0055
    dot = node("VectorMath", operation="DOT_PRODUCT")
    link(rounded.outputs[0], dot.inputs[0])
    link(geometry.outputs["Normal"], dot.inputs[1])
    occlusion = node("AmbientOcclusion", samples=12)
    occlusion.inputs["Distance"].default_value = .22
    ao = occlusion.outputs["AO"]
    edge = band(math("SUBTRACT", 1.0, dot.outputs["Value"]), .015, .13)
    chips = band(noise(34, 5), .40, .60)
    edge = math("MULTIPLY", math("MULTIPLY", edge, chips), band(ao, .45, .80))
    base = mix(math("MULTIPLY", edge, .85), base, linear(bare))
    # The cab is lit almost only by ambient light, so contact shade and grime are baked in.
    grime = math("MULTIPLY", math("SUBTRACT", 1.0, band(ao, .35, .95)), band(noise(14, 4), .25, .60))
    base = mix(math("MULTIPLY", grime, .55), base, linear((.10, .088, .07)))
    shade = math("ADD", math("MULTIPLY", band(ao, .05, .92), .66), .34)
    shadow = node("CombineColor")
    for socket in shadow.inputs:
        link(shade, socket)
    base = mix(1.0, base, shadow.outputs[0], "MULTIPLY")

    surface = node("CombineColor")
    surface.inputs[0].default_value = 1
    surface.inputs[1].default_value = rough
    surface.inputs[2].default_value = metal
    emission = node("Emission", name="Bake")
    output = node("OutputMaterial")
    link(base, emission.inputs["Color"])
    link(emission.outputs[0], output.inputs["Surface"])
    node("TexImage", name="Target")
    mat["color"] = base.node.name
    mat["surface"] = surface.name
    return mat


def wire(mat, key):
    tree = mat.node_tree
    source = tree.nodes[mat[key]]
    tree.links.new(next(s for s in source.outputs if s.enabled), tree.nodes["Bake"].inputs["Color"])


def bake(obj, name, size):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 6
    images = {}
    for key in ("color", "surface"):
        image = bpy.data.images.new(f"{name}_{key}", size, size)
        if key == "surface":
            image.colorspace_settings.name = "Non-Color"
        for mat in obj.data.materials:
            wire(mat, key)
            target = mat.node_tree.nodes["Target"]
            target.image = image
            mat.node_tree.nodes.active = target
        bpy.ops.object.bake(type="EMIT")
        image.filepath_raw = str(WORK / f"{name}_{key}.png")
        image.file_format = "PNG"
        image.save()
        images[key] = image
    final = bpy.data.materials.new(name.replace("_", " ").capitalize())
    final.use_nodes = True
    tree = final.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    picture = tree.nodes.new("ShaderNodeTexImage")
    picture.image, picture.interpolation = images["color"], "Closest"
    tree.links.new(picture.outputs[0], shader.inputs["Base Color"])
    packed = tree.nodes.new("ShaderNodeTexImage")
    packed.image, packed.interpolation = images["surface"], "Closest"
    split = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(packed.outputs[0], split.inputs[0])
    tree.links.new(split.outputs[1], shader.inputs["Roughness"])
    tree.links.new(split.outputs[2], shader.inputs["Metallic"])
    obj.data.materials.clear()
    obj.data.materials.append(final)
    for face in obj.data.polygons:
        face.material_index = 0


def finish_asset(name, build, size, budget):
    parts.clear()
    bpy.ops.object.select_all(action="DESELECT")
    for other in bpy.context.scene.objects:
        other.hide_render = True  # Earlier assets must not shade this bake.
    build()
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = obj.data.name = name
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=radians(62), island_margin=.003, area_weight=.3)
    bpy.ops.object.mode_set(mode="OBJECT")
    corner = [min((obj.matrix_world @ v.co)[k] for v in obj.data.vertices) for k in range(3)]
    report = audit([obj], budget=budget, ground=corner[2])
    print(f"{name}: {report['triangles']} triangles, size {report['size']}, ground {corner[2]:.4f}, issues {report['issues']}", flush=True)
    assert report["objects"][0]["boundary_edges"] == 0, "open shell"
    if DRAFT:
        return
    bake(obj, name, size)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), use_selection=True, export_image_format="JPEG", export_jpeg_quality=92)


finish_asset("driver_seat", seat, 1024, 14000)
finish_asset("dash", dash, 1024, 14000)
finish_asset("steering_wheel", steering_wheel, 512, 3500)
finish_asset("gear_lever", gear_lever, 256, 1500)
finish_asset("parking_lever", parking_lever, 256, 1500)
bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "cockpit.blend"))
