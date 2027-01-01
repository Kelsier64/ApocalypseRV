"""Build the ground anchor: a steel stake with its own slide hammer.

Dimensions are in the item's own space: metres, +Y up, ground line at the origin.
Once driven, everything below the origin is buried. Materials are the recovery
jack's shared ones, assigned by name in the GLB's import settings.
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

OUT = ROOT / "assets/models/ground_anchor"
WORK = ROOT / ".godot/art-work/ground_anchor"
OUT.mkdir(parents=True, exist_ok=True)
WORK.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)

X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
# Shared with props/ground_anchor.gd and its collider.
TIP, EYE = -.38, .47
ROD, SPREAD = .016, .098
parts = []


def material(name):
    found = bpy.data.materials.get(name)
    if found:
        return found
    made = bpy.data.materials.new(name)
    made.use_nodes = True
    return made


def loft(name, rings, finish, closed=False, smooth=38, bevel=0):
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
        bmesh.ops.bevel(shape, geom=edges, offset=bevel, segments=2, profile=.5, affect="EDGES", clamp_overlap=True)
    bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
    shape.to_mesh(mesh)
    shape.free()
    for face in mesh.polygons:
        face.use_smooth = True
    mesh.set_sharp_from_angle(angle=radians(smooth))
    parts.append(obj)


def plate(name, outline, across, thick, finish, bevel=.002):
    """Outline in (out, y), extruded to a thickness along across."""
    out = Y.cross(across)
    loft(name, [[out*r + Y*y + across*t for r, y in outline] for t in (-thick/2, thick/2)], finish, bevel=bevel)


def lathe(name, origin, axis, profile, finish, sides=24, **kwargs):
    """Profile lists (travel along the axis, radius)."""
    origin, axis = Vector(origin), Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    loft(name, [[origin + axis*t + r*(u*cos(tau*i/sides) + v*sin(tau*i/sides)) for i in range(sides)]
                for t, r in profile], finish, **kwargs)


def stake():
    """A spread ground plate on four spikes, a rod for the hammer and an eye for the hook."""
    cut, half = .055, .155
    corners = [(half, half - cut), (half - cut, half), (cut - half, half), (-half, half - cut),
               (-half, cut - half), (cut - half, -half), (half - cut, -half), (half, cut - half)]
    loft("Ground plate", [[(x, y, z) for x, z in corners] for y in (-.006, .010)], "Worn orange", bevel=.002)
    for x in (-SPREAD, SPREAD):
        for z in (-SPREAD, SPREAD):
            # Welded through the plate, with a boss above it.
            lathe("Spike", (x, .022, z), -Y, [(0, .010), (.003, .0125), (.022 - TIP - .075, .0125), (.022 - TIP, .002)], "Worn steel", 12)
            lathe("Boss", (x, .008, z), Y, [(0, .023), (.007, .020)], "Worn orange", 14)
    web = [(ROD - .004, .008), (.125, .008), (.125, .016), (ROD - .004, .062)]
    for across in (X, Z, -X, -Z):
        plate("Web", web, across, .010, "Worn orange", .0015)
    lathe("Rod", (0, -.010, 0), Y, [(0, ROD), (EYE - .025, ROD)], "Polished rod", 18)
    # The upper collar is the hammer's stop when the stake is knocked back out.
    lathe("Collar", (0, .385, 0), Y, [(0, .024), (.004, .028), (.026, .028), (.032, .022), (.046, .019)], "Worn orange", 20)
    ring = [Vector((cos(tau*i/20)*.040, EYE + sin(tau*i/20)*.040, 0)) for i in range(20)]
    rings = []
    for p in ring:
        out = (p - Vector((0, EYE, 0))).normalized()
        rings.append([p + .0115*(out*cos(tau*k/10) + Z*sin(tau*k/10)) for k in range(10)])
    loft("Eye", rings, "Worn orange", closed=True, smooth=60)


def hammer():
    """A heavy sleeve that slides on the rod, resting just above the webs. Its end
    flanges keep gloved hands off the striking faces."""
    sleeve = [(0, .034), (.004, .043), (.024, .043), (.029, .038), (.034, .031), (.136, .031), (.141, .038), (.146, .043), (.166, .043), (.170, .034)]
    lathe("Weight", (0, .066, 0), Y, sleeve, "Dark casting", 28)
    for i in range(6):  # Ribs for grip.
        lathe("Rib", (0, .107 + i*.0155, 0), Y, [(0, .030), (.002, .0345), (.007, .0345), (.009, .030)], "Dark casting", 28)


def finish_asset(name, build):
    parts.clear()
    bpy.ops.object.select_all(action="DESELECT")
    build()
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = obj.data.name = name
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=radians(62), island_margin=.003)
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


assets = [finish_asset("Stake", stake), finish_asset("Hammer", hammer)]
report = audit(assets, budget=6000, ground=TIP)
print("GROUND_ANCHOR", report["triangles"], "triangles, issues", report["issues"], flush=True)
assert all(entry["boundary_edges"] == 0 for entry in report["objects"]), "open shell"
bpy.ops.object.select_all(action="SELECT")
bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "ground_anchor.blend"))
bpy.ops.export_scene.gltf(filepath=str(OUT / "ground_anchor.glb"), use_selection=True)
