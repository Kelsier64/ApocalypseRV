"""Build the transverse RV diesel. Blender axes: +Y faces the service hatch, +Z up."""
from collections import defaultdict
from math import cos, sin, sqrt, tau
from pathlib import Path
import sys

import bpy
import bmesh
from mathutils import Vector, geometry
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

DEST = ROOT / "assets/models/standard_engine/standard_engine.glb"
groups = defaultdict(list)


def finish(name, color, metal, rough):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Metallic"].default_value = metal
    return mat


def part(name, mat):
    obj = bpy.context.object
    obj.name = name
    obj.data.materials.append(mat)
    groups[mat].append(obj)
    return obj


def bevel(obj, width):
    edge = obj.modifiers.new("Machined corners", "BEVEL")
    edge.width = width
    edge.segments = 2 if width >= .008 else 1
    bpy.ops.object.modifier_apply(modifier=edge.name)
    normals = obj.modifiers.new("Face normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=normals.name)


def box(name, center, size, mat, edge=.008):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = part(name, mat)
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bevel(obj, edge)
    return obj


def cylinder(name, start, end, radius, mat, sides=24):
    a, b = Vector(start), Vector(end)
    bpy.ops.mesh.primitive_cylinder_add(vertices=sides, radius=radius,
                                       depth=(b-a).length, location=(a+b)/2)
    obj = part(name, mat)
    obj.rotation_euler = (b-a).to_track_quat("Z", "Y").to_euler()
    bevel(obj, min(radius * .07, (b-a).length * .17))
    return obj


def loft(name, rings, mat, cap=True, smooth=False):
    """Closed shell from parallel rings, with UVs for the in-game scuff overlay."""
    count = len(rings[0])
    faces = []
    for row in range(len(rings) - 1):
        for i in range(count):
            j = (i + 1) % count
            faces.append((row*count+i, row*count+j, (row+1)*count+j, (row+1)*count+i))
    if cap:
        faces.extend([tuple(reversed(range(count))), tuple(range((len(rings)-1)*count, len(rings)*count))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([p for ring in rings for p in ring], [], faces)
    mesh.update()
    uv = mesh.uv_layers.new(name="ServiceWear")
    for face in mesh.polygons:
        face.use_smooth = smooth and face.index < (len(rings)-1)*count
        axis = max(range(3), key=lambda k: abs(face.normal[k]))
        for loop in face.loop_indices:
            p = mesh.vertices[mesh.loops[loop].vertex_index].co
            uv.data[loop].uv = (p[(axis+1)%3]+.5, p[(axis+2)%3]+.5)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(mat)
    groups[mat].append(obj)
    return obj


def casting(name, levels, mat):
    rings = []
    for z, length, depth, cut in levels:
        x, y = length/2, depth/2
        rings.append([(a, b, z) for a, b in [
            (-x+cut,-y), (x-cut,-y), (x,-y+cut), (x,y-cut),
            (x-cut,y), (-x+cut,y), (-x,y-cut), (-x,-y+cut)]])
    return loft(name, rings, mat)


def hose(name, controls, radius, mat):
    path = geometry.interpolate_bezier(*[Vector(p) for p in controls], 13)
    rings = []
    # Parallel transport keeps the circular section stable around the bend.
    tangent = (path[1]-path[0]).normalized()
    normal = tangent.orthogonal().normalized()
    for i, point in enumerate(path):
        direction = (path[min(i+1,len(path)-1)]-path[max(i-1,0)]).normalized()
        normal = tangent.rotation_difference(direction) @ normal
        cross = direction.cross(normal)
        rings.append([point + radius*(normal*cos(j*tau/10) + cross*sin(j*tau/10))
                      for j in range(10)])
        tangent = direction
    loft(name, rings, mat, smooth=True)


def long_castings():
    casting("Oil sump", [(-.398,.67,.32,.055),(-.36,.72,.34,.06),
                         (-.24,.85,.44,.06),(-.20,.87,.46,.05)], iron)
    box("Sump flange", (0,0,-.204), (.90,.49,.035), steel)
    casting("Crankcase", [(-.20,.80,.44,.07),(-.14,.86,.50,.06),
                          (.105,.85,.44,.045),(.15,.88,.47,.04)], iron)
    for x in (-.34,-.20,-.065,.065,.20,.34):
        box("Cast web", (x,0,-.05), (.032,.49,.28), iron)
    box("Cylinder head", (0,0,.17), (.91,.47,.095), alloy, .019)
    box("Cover gasket", (0,0,.22), (.90,.395,.026), rubber)
    casting("Rocker cover", [(.225,.89,.39,.045),(.252,.89,.39,.045),
                             (.30,.84,.34,.05),(.339,.80,.30,.05)], paint)
    # Raised ribs terminate before the filler boss.
    for y in (-.092,-.046,0,.046,.092):
        box("Cover rib", (-.067,y,.340), (.58,.013,.015), paint, .005)
    cylinder("Filler neck", (.299,0,.33), (.299,0,.358), .068, alloy)
    cylinder("Oil filler cap", (.299,0,.354), (.299,0,.394), .073, amber, 12)
    box("Filler grip", (.299,0,.391), (.103,.022,.017), amber)
    for x in (-.37,-.12,.12,.37):
        for y in (-.18,.18):
            cylinder("Cover screw", (x,y,.252), (x,y,.280), .017, alloy, 6)


def fuel_system():
    # The feed rail sits forward of the rocker cover, above the exhaust ports.
    cylinder("Fuel rail", (-.39,.235,.246),(.39,.235,.246), .017, steel)
    for x in (-.346,-.208,-.070,.070,.208,.346):
        cylinder("Injector union", (x,.196,.22),(x,.196,.26), .021, ochre, 6)
        hose("Hard line", [(x,.235,.246),(x+.037,.242,.261),
                           (x+.036,.195,.293),(x,.196,.254)], .008, alloy)
    for x in (-.285,.285):
        box("Fuel rail saddle", (x,.224,.219), (.028,.045,.05), alloy)


def manifolds():
    # Six runners sweep into two branches on opposite sides of a central outlet.
    for side in (-1, 1):
        for i, distance in enumerate((.069,.207,.345)):
            x = side * distance
            box("Port flange", (x,.233,.153), (.104,.027,.092), steel)
            hose("Exhaust runner", [(x,.24,.151),(x,.345+.017*i,.168),
                                    (x,.37+.01*i,-.013),(side*(.13+.033*i),.328,-.046)],
                 .041, oxide)
        cylinder("Collector", (side*.24,.328,-.046),(side*.051,.328,-.046), .063, oxide)
    cylinder("Collector neck", (-.059,.328,-.046),(.059,.328,-.046), .060, oxide)
    cylinder("Outlet flange", (0,.328,-.048),(0,.328,-.105), .084, steel, 8)
    cylinder("Downpipe", (0,.328,-.102),(0,.328,-.19), .054, iron)
    # Individual intake stubs support a single plenum on the rear face.
    for x in (-.33,-.20,-.067,.067,.20,.33):
        hose("Intake casting", [(x,-.202,.15),(x,-.32,.15),
                                (x,-.326,.21),(x,-.326,.243)], .037, alloy)
    cylinder("Intake plenum", (-.403,-.326,.241),(.34,-.326,.241), .072, paint)
    for x in (-.337,.263):
        cylinder("Plenum collar", (x,-.326,.241),(x+.02,-.326,.241), .075, alloy)
    hose("Charge elbow", [(.328,-.326,.241),(.52,-.326,.24),
                          (.45,-.21,.09),(.403,-.16,.075)], .060, rubber)


def drive():
    # All three pulley grooves lie on the same X plane. A convex belt wraps their
    # outside tangents. Offset the inner and outer tracks around the same centres.
    wheels = [(0,-.095,.132),(-.133,.164,.083),(.24,.075,.068)]
    cylinder("Timing chest", (-.427,0,-.042),(-.473,0,-.042), .165, iron)
    cylinder("Pump housing", (-.408,-.133,.164),(-.475,-.133,.164), .086, alloy)
    cylinder("Alternator core", (-.462,.24,.075),(-.27,.24,.075), .104, iron)
    for x in (-.45,-.29):
        cylinder("Alternator end bell", (x-.015,.24,.075),(x+.015,.24,.075), .114, alloy)
    for k in range(12):
        a = k*tau/12
        fin = box("Alternator cooling bar", (-.369,.24+.103*cos(a),.075+.103*sin(a)),
                  (.15,.017,.019), alloy, .004)
        fin.rotation_euler.x = a
    samples = []
    for y,z,r in wheels:
        cylinder("Pulley", (-.468,y,z),(-.512,y,z), r, iron)
        cylinder("Sheave lip", (-.511,y,z),(-.521,y,z), r+.004, steel)
        cylinder("Stepped hub", (-.52,y,z),(-.538,y,z), r*.55, iron)
        cylinder("Hub fastener", (-.537,y,z),(-.551,y,z), r*.23, alloy, 6)
        for k in range(40):
            n = Vector((cos(k*tau/40),sin(k*tau/40)))
            samples.append((Vector((y,z))+r*n,n))
    hull = geometry.convex_hull_2d([p for p,n in samples])
    # Cross-section rings follow the belt path; repeat the first via shared indices.
    verts, faces = [], []
    for index in hull:
        p,n = samples[index]
        for x,offset in ((-.509,-.003),(-.47,-.003),(-.47,.009),(-.509,.009)):
            yz = p+n*offset
            verts.append((x,yz.x,yz.y))
    mesh = bpy.data.meshes.new("Drive belt")
    for i in range(len(hull)):
        for j in range(4):
            k = (j+1)%4
            nxt = (i+1)%len(hull)
            faces.append((4*i+j,4*i+k,4*nxt+k,4*nxt+j))
    mesh.from_pydata(verts, [], faces)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    uv = mesh.uv_layers.new()
    for poly in mesh.polygons:
        for loop in poly.loop_indices:
            p = mesh.vertices[mesh.loops[loop].vertex_index].co
            uv.data[loop].uv = (p.y+.5,p.z+.5)
    belt = bpy.data.objects.new("Drive belt", mesh)
    bpy.context.collection.objects.link(belt)
    mesh.materials.append(rubber)
    groups[rubber].append(belt)


def filter_and_mounts():
    # Filter hangs from its bracket, with a rolled seam and a drain plug.
    box("Filter adapter", (.41,.161,.025), (.17,.16,.09), alloy)
    cylinder("Filter flange", (.461,.20,-.022),(.461,.20,.026), .088, iron)
    cylinder("Spin-on filter", (.461,.20,-.204),(.461,.20,-.016), .079, ochre)
    cylinder("Rolled seam", (.461,.20,-.038),(.461,.20,-.025), .082, ochre)
    cylinder("Filter drain", (.461,.20,-.217),(.461,.20,-.201), .028, steel, 6)
    for x in (-.303,.303):
        for y in (-.18,.18):
            box("Mount ear", (x,y,-.251), (.14,.17,.095), iron)
            cylinder("Isolation puck", (x,y,-.363),(x,y,-.292), .062, rubber)
            box("Mount sole", (x,y,-.378), (.18,.157,.044), steel)


def bake_casting_shade(objects):
    """Bake short-range occlusion and broad face shading for an unlit service bay."""
    verts, faces = [], []
    for obj in objects:
        base = len(verts)
        verts.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
        faces.extend([base+i for i in face.vertices] for face in obj.data.polygons)
    tree = BVHTree.FromPolygons(verts, faces)
    sky = Vector((-.35,.46,.81)).normalized()
    rays = []
    for i in range(32):
        z = (i+.5)/32
        phi = i*2.399963
        rays.append((sqrt(1-z*z)*cos(phi), sqrt(1-z*z)*sin(phi), z))
    for obj in objects:
        mesh = obj.data
        colors = mesh.color_attributes.new(name="Casting shade", type="BYTE_COLOR", domain="POINT")
        orientation = obj.matrix_world.to_3x3().inverted().transposed()
        for v in mesh.vertices:
            normal = (orientation @ v.normal).normalized()
            start = obj.matrix_world @ v.co + normal*.0015
            tangent = normal.orthogonal().normalized()
            across = normal.cross(tangent)
            blocked = 0.0
            for a,b,c in rays:
                hit = tree.ray_cast(start, tangent*a+across*b+normal*c, .13)[3]
                if hit is not None:
                    blocked += 1-hit/.13
            value = (.76 + .24*normal.dot(sky)) * (1 - .73*blocked/len(rays))
            colors.data[v.index].color = (value,value,value,1)


bpy.ops.wm.read_factory_settings(use_empty=True)
paint = finish("Deep petrol enamel", (.048,.205,.185), .36,.38)
iron = finish("Graphite cast iron", (.095,.108,.117), .55,.62)
alloy = finish("Cast aluminium", (.49,.52,.50), .66,.47)
steel = finish("Dark plated steel", (.24,.27,.275), .73,.40)
oxide = finish("Heat oxidised iron", (.26,.131,.078), .42,.76)
rubber = finish("Belt rubber", (.022,.027,.029), .03,.82)
amber = finish("Filler amber", (.79,.36,.045), .18,.44)
ochre = finish("Filter ivory", (.70,.63,.43), .32,.46)
long_castings()
manifolds()
fuel_system()
drive()
filter_and_mounts()

# One single-surface mesh per finish preserves the game's per-mesh wear overrides.
for mat, objects in groups.items():
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    bpy.context.object.name = mat.name.replace(" ", "_")
report = audit(list(bpy.context.scene.objects), budget=18000, ground=-.4)
if report["issues"]:
    raise ValueError(report["issues"])
if any(abs(v) > limit+.001 for corner in ("bounds_min","bounds_max")
       for v,limit in zip(report[corner], (.58,.45,.40))):
    raise ValueError("Engine exceeds the loose item's collision box")
bake_casting_shade(list(bpy.context.scene.objects))
print("Engine triangles, bounds:", report["triangles"], report["bounds_min"], report["bounds_max"])
DEST.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.export_scene.gltf(filepath=str(DEST), export_format="GLB", export_yup=True,
                          export_vertex_color="ACTIVE")
