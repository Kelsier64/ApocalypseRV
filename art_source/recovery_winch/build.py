"""Build the recovery winch: housing, hook and tree strap.

Dimensions are in the item's own space: metres, +X right, +Y up, cable exit toward -Z.
The hook hangs from its eye at the origin. The strap circles the origin and its
shackle points toward -Z. Pass "-- --draft" to check the shapes without baking or exporting.
"""
from math import cos, pi, radians, sin, tau
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit  # noqa: E402

OUT = ROOT / "assets/models/recovery_winch"
WORK = ROOT / ".godot/art-work/recovery_winch"
WEAR = ROOT / "assets/materials/industrial/worn_paint.png"
DRAFT = "--draft" in sys.argv
OUT.mkdir(parents=True, exist_ok=True)
WORK.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)

X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
# Fixed by equipment/recovery_winch.tscn: the box collider and the cable exit.
FLOOR, REAR = -.235, .235
EXIT = Vector((0, -.05, -.19))
AXLE = Vector((0, -.05, .02))  # Drum, motor and gearbox share this line.
CABLE = .0135

# name: sRGB tint, roughness, metallic, share of the vehicle's worn paint, bare edge colour
FINISHES = {
    "Grey paint": ((.36, .39, .395), .80, 0, 1, (.47, .48, .46)),
    "Dark paint": ((.235, .25, .255), .84, 0, 1, (.36, .37, .36)),
    "Cast housing": ((.46, .48, .475), .72, .1, .8, (.55, .56, .54)),
    "Bare steel": ((.50, .52, .50), .50, .45, .55, (.66, .67, .64)),
    "Wire rope": ((.52, .53, .51), .55, .4, .3, (.60, .61, .58)),
    "Black rubber": ((.095, .105, .105), .88, 0, 0, (.17, .175, .17)),
    "Faded orange": ((.66, .335, .165), .80, 0, .7, (.55, .42, .33)),
    "Webbing": ((.50, .47, .36), .96, 0, 0, (.60, .57, .46)),
}
parts = []


def linear(rgb):
    return tuple(c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in rgb)


# ---------------------------------------------------------------- shapes

def loft(name, rings, finish, closed=False, smooth=38, bevel=0, segments=2):
    """One closed shell through equal rings of points."""
    sides, count = len(rings[0]), len(rings)
    points = [(p[0], -p[2], p[1]) for ring in rings for p in ring]  # Godot to Blender axes.
    faces = []
    for band in range(count if closed else count - 1):
        after = (band + 1) % count
        for i in range(sides):
            j = (i + 1) % sides
            faces.append([band*sides + i, band*sides + j, after*sides + j, after*sides + i])
    if not closed:
        faces += [list(range(sides))[::-1], [(count - 1)*sides + i for i in range(sides)]]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points, [], faces)
    mesh.materials.append(material(finish))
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


def box(name, low, high, finish, bevel=.004, segments=2):
    (x0, y0, z0), (x1, y1, z1) = low, high
    ring = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    return loft(name, [[(x, y, z) for x, z in ring] for y in (y0, y1)], finish, bevel=bevel, segments=segments)


def prism(name, outline, x0, x1, finish, bevel=.004, segments=2):
    """Outline in (y, z), extruded along the drum."""
    return loft(name, [[(x, y, z) for y, z in outline] for x in (x0, x1)], finish, bevel=bevel, segments=segments)


def lathe(name, origin, axis, profile, finish, sides=28, **kwargs):
    """Profile lists (travel along the axis, radius)."""
    origin, axis = Vector(origin), Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    return loft(name, [[origin + axis*t + r*(u*cos(tau*i/sides) + v*sin(tau*i/sides)) for i in range(sides)]
                       for t, r in profile], finish, **kwargs)


def tube(name, path, radius, finish, sides=8, closed=False, flat=1, side=X):
    """radius is one number or one per point; flat squeezes the section across the plane of the path."""
    path = [Vector(p) for p in path]
    radii = radius if isinstance(radius, (list, tuple)) else [radius]*len(path)
    count, rings, across = len(path), [], Vector(side)
    for i, point in enumerate(path):
        before = path[i - 1] if i or closed else path[0]
        after = path[(i + 1) % count] if i < count - 1 or closed else path[-1]
        along = (after - before).normalized()
        if abs(along.dot(across)) > .95:
            across = along.orthogonal()
        across = (across - along*across.dot(along)).normalized()
        up = along.cross(across)
        rings.append([point + radii[i]*(across*cos(tau*k/sides)*flat + up*sin(tau*k/sides)) for k in range(sides)])
    return loft(name, rings, finish, closed=closed, smooth=55)


def bend(points, radius, steps=4):
    points = [Vector(p) for p in points]
    path = [points[0]]
    for before, corner, after in zip(points, points[1:], points[2:]):
        a = corner + (before - corner).normalized()*radius
        b = corner + (after - corner).normalized()*radius
        path += [a.lerp(corner, i/steps).lerp(corner.lerp(b, i/steps), i/steps) for i in range(steps + 1)]
    return path + [points[-1]]


def bolt(at, axis, radius=.009, finish="Bare steel"):
    lathe("Bolt", Vector(at) - Vector(axis)*.002, axis,
          [(0, radius*1.5), (.004, radius*1.5), (.0045, radius), (.010, radius), (.0115, radius*.75)], finish, 6, smooth=25)


def around(radius, count, phase=0):
    """Points round the drum line, as offsets in the YZ plane."""
    return [Vector((0, sin(phase + tau*i/count), cos(phase + tau*i/count)))*radius for i in range(count)]


# ---------------------------------------------------------------- housing

def winch():
    base()
    supports()
    drum()
    motor()
    gearbox()
    fairlead()
    controls()


def base():
    """A folded cradle: it stands on its floor and bolts to a bumper through its back."""
    t = .014
    outline = [(FLOOR, -.150), (FLOOR, REAR), (.015, REAR), (.015, REAR - t), (FLOOR + t, REAR - t),
               (FLOOR + t, -.150 + t), (-.165, -.150 + t), (-.165, -.150)]
    prism("Cradle", outline, -.50, .50, "Dark paint", .003)
    for x in (-.485, -.17, .17, .485):  # Gussets tie the floor to the back.
        gusset = [(FLOOR + t - .002, .10), (FLOOR + t - .002, REAR - t + .002), (-.03, REAR - t + .002)]
        prism("Gusset", gusset, x - .005, x + .005, "Dark paint", .0015, 1)
    for x in (-.42, -.09, .09, .42):
        bolt((x, -.022, REAR - t), -Z, .010)
    for x in (-.44, .44):
        bolt((x, FLOOR + t, -.09), Y, .010)


def supports():
    """Cast end housings carry the drum and stand on the cradle floor."""
    top, foot = .078, FLOOR + .014
    y, z = AXLE.y, AXLE.z
    outline = [(foot, z - .125), (foot, z + .125), (foot + .03, z + .125), (y - .07, z + .118), (y + .07, z + .118),
               (top, z + .070), (top, z - .070), (y + .07, z - .118), (y - .07, z - .118), (foot + .03, z - .125)]
    for side in (-1, 1):
        a, b = sorted((side*.160, side*.200))
        prism("End housing", outline, a, b, "Cast housing", .006)
        for dz in (-.095, .095):
            bolt((side*.180, top - .022 if abs(dz) < .07 else y + .096, z + dz*.985), Vector((0, .72, dz/.095*.69)).normalized(), .007)
    for dy, dz in ((.098, .075), (-.10, .085), (-.10, -.085)):
        lathe("Tie rod", (-.165, y + dy, z + dz), X, [(0, .011), (.33, .011)], "Bare steel", 12)


def drum():
    lathe("Drum core", (-.163, *AXLE.yz), X, [(0, .058), (.326, .058)], "Bare steel", 24)
    for side in (-1, 1):
        lathe("Flange", (side*.158, *AXLE.yz), -side*X, [(0, .108), (.010, .108), (.013, .104), (.013, .060)], "Bare steel", 32)
    # Parallel wraps read as wound cable. The top layer stops short, as spooled line does.
    wraps("Lower layer", -.143, 11, .072)
    wraps("Upper layer", -.143, 7, .072 + CABLE*1.72, CABLE)
    # The live end leaves the upper layer, crosses the fairlead and meets the hook's eye.
    start = AXLE + Vector((.055, .072 + CABLE*1.72, 0))
    path = [start + Vector((0, -.004, .035)), start, start + Vector((-.010, -.012, -.055)), Vector((.006, -.046, -.115)), Vector((0, EXIT.y, -.150)), EXIT]
    tube("Live end", bend(path, .018, 3), CABLE, "Wire rope", 10)


def wraps(name, x0, count, radius, shift=0):
    profile = [(0, .050)]
    for i in range(count):
        for k in range(5):
            a = pi*(k + .15)/4.3
            profile.append((CABLE*(1 + 2*i - cos(a)), radius + CABLE*sin(a)))
    profile.append((CABLE*2*count, .050))
    lathe(name, (x0 + shift, *AXLE.yz), X, profile, "Wire rope", 28, smooth=70)


def motor():
    x, y, z = -.198, AXLE.y, AXLE.z
    can = [(0, .092), (.014, .092), (.016, .106), (.205, .106), (.208, .112), (.232, .112), (.236, .108), (.262, .100), (.270, .088), (.272, .040), (.284, .036), (.286, .026)]
    lathe("Motor", (x, y, z), -X, can, "Grey paint", 32)
    for t in (.040, .186):  # Straps clamp the can to its saddle.
        lathe("Motor band", (x - t, y, z), -X, [(0, .104), (0, .110), (.016, .110), (.016, .104)], "Bare steel", 32)
    saddle = [(FLOOR + .012, z - .085), (FLOOR + .012, z + .085), (y - .080, z + .072), (y - .100, z + .030), (y - .104, z), (y - .100, z - .030), (y - .080, z - .072)]
    prism("Motor saddle", saddle, x - .200, x - .034, "Dark paint", .003)
    for at in around(.074, 4, pi/4):
        bolt(Vector((x - .266, y, z)) + at, -X, .0065)
    # Two terminal studs under rubber boots, wired to the control box.
    for t, dz, end in ((.085, .030, -.055), (.135, .030, -.025)):
        foot = Vector((x - t, y + .098, z + dz))
        lathe("Terminal", foot, Y, [(0, .015), (.014, .015), (.018, .011), (.030, .010), (.034, .006)], "Black rubber", 14)
        lead = [foot + Vector((0, .024, 0)), foot + Vector((0, .050, .012)), Vector((-.165, .108 + (end + .055)*.4, .150 + (end + .055)*.7)), Vector((-.125, .100, .150 + (end + .055)*.7))]
        tube("Motor lead", bend(lead, .022), .0075, "Black rubber", 8)


def gearbox():
    x, y, z = .198, AXLE.y, AXLE.z
    case = [(0, .096), (.012, .096), (.015, .118), (.080, .118), (.084, .112), (.150, .112), (.154, .118), (.176, .118), (.180, .112), (.206, .102), (.212, .084), (.214, .052), (.240, .048), (.244, .040)]
    lathe("Gearbox", (x, y, z), X, case, "Grey paint", 36)
    for i in range(12):  # Cast ribs over the ring gear.
        at = around(.111, 12)[i]
        n = at.normalized()
        s = n.cross(X)*.005
        loft("Rib", [[Vector((px, y, z)) + n*r + s*k for px, k in ((x + .082, -1), (x + .152, -1), (x + .152, 1), (x + .082, 1))]
                     for r in (.106, .1185)], "Grey paint")
    for at in around(.099, 8, pi/8):
        bolt(Vector((x + .203, y, z)) + at*.93, X, .0065)
    saddle = [(FLOOR + .012, z - .085), (FLOOR + .012, z + .085), (y - .086, z + .072), (y - .106, z + .030), (y - .110, z), (y - .106, z - .030), (y - .086, z - .072)]
    prism("Gearbox saddle", saddle, x + .020, x + .175, "Dark paint", .003)
    # Free-spool clutch lever on top of the case, leaning forward for a gloved hand.
    foot = Vector((x + .118, y + .106, z))
    lathe("Clutch boss", foot, Y, [(0, .030), (.014, .030), (.018, .026), (.026, .026), (.029, .020)], "Bare steel", 20)
    lever = [foot + Vector((0, .020, .008)), foot + Vector((.004, .034, -.030)), foot + Vector((.010, .046, -.078))]
    tube("Clutch lever", bend(lever, .015), [.010]*6 + [.0085], "Faded orange", 10)
    tip = foot + Vector((.010, .046, -.078))
    way = Vector((.10, .24, -.96)).normalized()
    lathe("Clutch grip", tip - way*.012, way, [(0, .010), (.004, .014), (.030, .015), (.040, .012), (.044, .006)], "Faded orange", 14, smooth=60)


def fairlead():
    """Four rollers in a frame bolted to the cradle's front lip."""
    x, y, z = .165, EXIT.y, -.150
    for side in (-1, 1):
        cheek = [(-.215, z - .020), (-.215, z + .020), (y + .075, z + .020), (y + .075, z - .020)]
        prism("Fairlead cheek", cheek, side*x - .008, side*x + .008, "Dark paint", .003)
        lathe("Side roller", (side*.128, y - .058, z - .013), Y, [(0, .014), (.004, .018), (.112, .018), (.116, .014)], "Bare steel", 18)
    for side in (-1, 1):
        a, b = sorted((side*.060, side*.074))
        box("Fairlead bar", (-x - .004, y + a, z - .030), (x + .004, y + b, z + .022), "Dark paint", .003)
        lathe("Cross roller", (-.158, y + side*.036, z + .010), X, [(0, .014), (.005, .0185), (.311, .0185), (.316, .014)], "Bare steel", 18)
    for px in (-.128, .128):
        bolt((px, y + .074, z - .010), Y, .008)
    for px in (-.155, .155):
        prism("Fairlead foot", [(-.222, -.166), (-.222, -.120), (-.165, -.120), (-.165, -.166)], px - .040, px + .040, "Dark paint", .003)
        bolt((px + (.018 if px > 0 else -.018)*1.2, -.195, -.166), -Z, .008)


def controls():
    """Solenoid box over the back of the drum, on two straps from the end housings."""
    outline = [(.066, .108), (.066, .222), (.142, .222), (.158, .206), (.158, .138), (.134, .108)]
    prism("Control box", outline, -.140, .140, "Grey paint", .006)
    lid = [(.088, .1035), (.088, .112), (.128, .112), (.128, .1035)]
    prism("Control lid", lid, -.118, .118, "Dark paint", .002, 1)
    for side in (-1, 1):
        a, b = sorted((side*.134, side*.188))
        box("Box strap", (a, .058, .120), (b, .068, .205), "Dark paint", .002, 1)
        box("Strap leg", (side*.180 - .006, -.040, .125), (side*.180 + .006, .064, .200), "Dark paint", .002, 1)
        for z in (.136, .190):
            bolt((side*.166, .068, z), Y, .006)
    # Remote socket with its rubber cap, and the supply lead out through the cradle's back.
    lathe("Remote socket", (.070, .108, .108), -Z, [(0, .018), (.010, .018), (.012, .0155), (.018, .0155), (.020, .012)], "Black rubber", 16)
    tube("Supply lead", bend([(.130, .098, .190), (.215, .098, .190), (.232, .020, .205), (.232, -.060, .224)], .025), .0085, "Black rubber", 8)


# ---------------------------------------------------------------- hook and strap, each about its own origin

def hook():
    """Forged clevis hook. The cable ends in its eye at the origin; it pulls along -Y."""
    lathe("Ferrule", (0, .010, 0), -Y, [(0, .0165), (.004, .0185), (.034, .0185), (.038, .015)], "Bare steel", 14)
    lathe("Clevis pin", (-.027, -.040, 0), X, [(0, .010), (.006, .010), (.007, .0065), (.047, .0065), (.048, .010), (.054, .010)], "Bare steel", 12)
    for side in (-1, 1):
        a, b = sorted((side*.011, side*.018))
        box("Clevis cheek", (a, -.056, -.012), (b, -.020, .012), "Bare steel", .003)
    # Shank, bowl and a tip turned back up; the section swells where the load sits.
    center, r = Vector((0, -.118, 0)), .034
    path, radii = [Vector((0, -.032, 0)), Vector((0, -.050, 0)), Vector((-.010, -.068, 0)), Vector((-.026, -.088, 0))], [.010, .0105, .0115, .0125]
    for i in range(11):
        a = radians(170 + i*19)
        path.append(center + Vector((cos(a), sin(a), 0))*r)
        radii.append(.0125 + .003*sin(pi*min(i, 8)/8) - max(0, i - 7)*.0018)
    path.append(path[-1] + Vector((.007, .012, 0)))
    radii.append(.005)
    tube("Hook", path, radii, "Faded orange", 12, flat=.85, side=Z)
    tube("Latch", [(-.014, -.070, 0), (.008, -.082, 0), (.0275, -.099, 0)], .0042, "Bare steel", 8, side=Z)


STRAP, SHACKLE = .25, .40


def strap():
    """Webbing round a trunk of radius STRAP, closed by a bow shackle SHACKLE ahead of it."""
    reach, half, thick = SHACKLE - .035, .036, .006
    spread = radians(48)  # The loop leaves the trunk here and runs straight to the shackle.
    path = [Vector((.012, 0, -reach))]
    for i in range(33):
        a = spread + (tau - 2*spread)*i/32
        path.append(Vector((sin(a), 0, -cos(a)))*STRAP)
    path.append(Vector((-.012, 0, -reach)))
    rings = []
    for i, p in enumerate(path):
        along = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        out = along.cross(Y)
        h = half if 0 < i < len(path) - 1 else half*.55  # Folded where the shackle gathers it.
        rings.append([p + out*o*thick/2 + Y*v for o, v in ((-1, -h), (1, -h), (1, h), (-1, h))])
    loft("Webbing", rings, "Webbing", smooth=50, bevel=.0012, segments=1)
    for side in (-1, 1):  # Stitched eye reinforcement.
        a, b = path[0 if side > 0 else -1], path[1 if side > 0 else -2]
        along = (b - a).normalized()
        out = along.cross(Y)
        rings = [[a + along*t + out*o*.0075 + Y*v*h for o, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))] for t, h in ((-.004, .021), (.05, .027), (.13, .033))]
        loft("Stitched eye", rings, "Black rubber", bevel=.0012, segments=1)
    lathe("Shackle pin", (0, -.044, -reach), Y, [(0, .013), (.007, .013), (.008, .009), (.084, .009), (.085, .012), (.094, .012)], "Bare steel", 12)
    bow = [Vector((0, .034, -reach)), Vector((0, .032, -reach - .020))]
    bow += [Vector((0, sin(a)*.032, -reach - .024 - cos(a)*.022)) for a in (radians(60 - 20*i) for i in range(7))]
    bow += [Vector((0, -.032, -reach - .020)), Vector((0, -.034, -reach))]
    tube("Shackle bow", bow, .0085, "Bare steel", 10)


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

    def put(socket, value):
        if isinstance(value, (int, float)):
            socket.default_value = value
        elif isinstance(value, tuple):
            socket.default_value = (*value, 1)
        else:
            link(value, socket)

    def math(kind, a, b=0, clamp=False):
        made = node("Math", operation=kind, use_clamp=clamp)
        put(made.inputs[0], a)
        put(made.inputs[1], b)
        return made.outputs[0]

    def mix(factor, a, b, blend="MIX"):
        made = node("Mix", data_type="RGBA", blend_type=blend)
        for socket, value in zip([s for s in made.inputs if s.enabled], (factor, a, b)):
            put(socket, value)
        return next(s for s in made.outputs if s.enabled)

    def noise(scale, detail=4):
        made = node("TexNoise")
        made.inputs["Scale"].default_value = scale
        made.inputs["Detail"].default_value = detail
        link(place.outputs["Object"], made.inputs["Vector"])
        return made.outputs[0]

    def band(value, low, high):
        return math("DIVIDE", math("SUBTRACT", value, low), high - low, True)

    place = node("TexCoord")
    color = linear(tint)
    base = mix(0, color, color)
    if share:
        mapping = node("Mapping")
        mapping.inputs["Scale"].default_value = (.9, .9, .9)
        link(place.outputs["Object"], mapping.inputs["Vector"])
        paint = node("TexImage", projection="BOX", projection_blend=.15)
        paint.image = bpy.data.images.load(str(WEAR), check_existing=True)
        link(mapping.outputs[0], paint.inputs["Vector"])
        base = mix(share, base, mix(1.0, base, paint.outputs[0], "MULTIPLY"))
    if name == "Wire rope":
        # Strands: slanted stripes round the drum line, which Blender sees as X with Z up.
        split = node("SeparateXYZ")
        link(place.outputs["Object"], split.inputs[0])
        angle = math("ARCTAN2", math("SUBTRACT", split.outputs[2], AXLE.y), math("ADD", split.outputs[1], AXLE.z))
        slant = math("ADD", math("MULTIPLY", angle, 46), math("MULTIPLY", split.outputs[0], pi/CABLE))
        groove = band(math("SINE", slant), -.9, .1)
        base = mix(math("SUBTRACT", 1.0, groove), base, mix(1.0, base, (.30, .29, .27), "MULTIPLY"))
        base = mix(math("MULTIPLY", band(noise(11, 5), .50, .68), .55), base, linear((.36, .25, .17)))
    if name == "Webbing":
        weave = node("TexChecker")
        weave.inputs["Scale"].default_value = 170
        weave.inputs["Color1"].default_value = (.78, .78, .78, 1)
        weave.inputs["Color2"].default_value = (1.10, 1.10, 1.10, 1)
        link(place.outputs["Object"], weave.inputs["Vector"])
        base = mix(1.0, base, weave.outputs[0], "MULTIPLY")
        base = mix(math("MULTIPLY", band(noise(7, 5), .48, .66), .6), base, linear((.24, .20, .145)))
    base = mix(math("MULTIPLY", band(noise(9, 6), .35, .75), .34), base, mix(1.0, base, (.45, .43, .40), "MULTIPLY"))

    geometry = node("NewGeometry")
    rounded = node("Bevel", samples=6)
    rounded.inputs["Radius"].default_value = .005
    dot = node("VectorMath", operation="DOT_PRODUCT")
    link(rounded.outputs[0], dot.inputs[0])
    link(geometry.outputs["Normal"], dot.inputs[1])
    occlusion = node("AmbientOcclusion", samples=12)
    occlusion.inputs["Distance"].default_value = .12
    ao = occlusion.outputs["AO"]
    edge = band(math("SUBTRACT", 1.0, dot.outputs["Value"]), .015, .13)
    edge = math("MULTIPLY", math("MULTIPLY", edge, band(noise(34, 5), .40, .60)), band(ao, .45, .80))
    base = mix(math("MULTIPLY", edge, .85), base, linear(bare))
    # Road dirt settles in the corners; contact shade keeps the parts apart in flat outdoor light.
    grime = math("MULTIPLY", math("SUBTRACT", 1.0, band(ao, .35, .95)), band(noise(14, 4), .25, .60))
    base = mix(math("MULTIPLY", grime, .55), base, linear((.13, .108, .08)))
    shade = math("ADD", math("MULTIPLY", band(ao, .05, .92), .55), .45)
    shadow = node("CombineColor")
    for socket in shadow.inputs:
        link(shade, socket)
    base = mix(1.0, base, shadow.outputs[0], "MULTIPLY")

    surface = node("CombineColor")
    for socket, value in zip(surface.inputs, (1, rough, metal)):
        socket.default_value = value
    emission = node("Emission", name="Bake")
    output = node("OutputMaterial")
    link(base, emission.inputs["Color"])
    link(emission.outputs[0], output.inputs["Surface"])
    node("TexImage", name="Target")
    mat["color"] = base.node.name
    mat["surface"] = surface.name
    return mat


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
            tree = mat.node_tree
            source = next(s for s in tree.nodes[mat[key]].outputs if s.enabled)
            tree.links.new(source, tree.nodes["Bake"].inputs["Color"])
            tree.nodes["Target"].image = image
            tree.nodes.active = tree.nodes["Target"]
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
    picture.image = images["color"]
    tree.links.new(picture.outputs[0], shader.inputs["Base Color"])
    packed = tree.nodes.new("ShaderNodeTexImage")
    packed.image = images["surface"]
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
    low, high = ([f((obj.matrix_world @ v.co)[k] for v in obj.data.vertices) for k in range(3)] for f in (min, max))
    report = audit([obj], budget=budget, ground=low[2])
    # Printed in item space, to compare with the collider.
    print(f"{name}: {report['triangles']} triangles, x {low[0]:.3f}..{high[0]:.3f}, y {low[2]:.3f}..{high[2]:.3f}, z {-high[1]:.3f}..{-low[1]:.3f}, issues {report['issues']}", flush=True)
    assert report["objects"][0]["boundary_edges"] == 0, "open shell"
    if DRAFT:
        return
    bake(obj, name, size)
    bpy.ops.export_scene.gltf(filepath=str(OUT / f"{name}.glb"), use_selection=True, export_image_format="JPEG", export_jpeg_quality=92)


finish_asset("winch", winch, 1024, 16000)
finish_asset("hook", hook, 256, 1500)
finish_asset("strap", strap, 256, 1200)
bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "recovery_winch.blend"))
