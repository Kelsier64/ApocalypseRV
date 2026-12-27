"""Shapes, worn finishes and a one-material bake for hand-built props.

Import it from an asset's build script, add its finishes to FINISHES, and pass a function that
builds the parts to finish_asset(). Points are in the item's own space: metres, +X right, +Y up,
front toward -Z.
"""
from math import cos, radians, sin, tau
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit  # noqa: E402

WEAR = ROOT / "assets/materials/industrial/worn_paint.png"
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
# name: sRGB tint, roughness, metallic, share of the vehicle's worn paint, bare edge colour
FINISHES = {}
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
    """Outline in (y, z), extruded along X."""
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
    if name in ("Webbing", "Canvas", "Blanket"):
        weave = node("TexChecker")
        weave.inputs["Scale"].default_value = 170 if name == "Webbing" else 260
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


def bake(obj, name, size, work):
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
        image.filepath_raw = str(work / f"{name}_{key}.png")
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


def finish_asset(name, build, size, budget, out, work, draft=False):
    """Join the parts from build(), audit them, then bake and export <out>/<name>.glb and save <work>/<name>.blend."""
    out.mkdir(parents=True, exist_ok=True)
    work.mkdir(parents=True, exist_ok=True)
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
    if not draft:
        bake(obj, name, size, work)
        bpy.ops.export_scene.gltf(filepath=str(out / f"{name}.glb"), use_selection=True, export_image_format="JPEG", export_jpeg_quality=92)
    bpy.ops.wm.save_as_mainfile(filepath=str(work / f"{name}.blend"))
