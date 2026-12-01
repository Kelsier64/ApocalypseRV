"""Build the six-dose blister in metres, with +Y pointing away from the seal."""
import math
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
import asset_audit


def material(name, color, roughness, metal=0, alpha=1):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for key, value in {"Base Color": (*color, 1), "Roughness": roughness,
                       "Metallic": metal, "Alpha": alpha}.items():
        shader.inputs[key].default_value = value
    return mat


def loft(name, rows, materials, bands, smooth=False):
    count = len(rows[0])
    verts = [p for row in rows for p in row]
    faces = [list(reversed(range(count)))]
    for row in range(len(rows) - 1):
        for j in range(count):
            a = row * count + j
            b = row * count + (j + 1) % count
            faces.append([a, b, b + count, a + count])
    faces.append(list(range(len(verts) - count, len(verts))))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    for mat in materials:
        mesh.materials.append(mat)
    uv = mesh.uv_layers.new()
    for face in mesh.polygons:
        cap = face.index in (0, len(faces) - 1)
        face.material_index = bands[0 if face.index == 0 else -1] if cap else bands[(face.index - 1) // count]
        face.use_smooth = smooth and not cap
        for loop in face.loop_indices:
            x, y, _ = verts[mesh.loops[loop].vertex_index]
            uv.data[loop].uv = (x / .048 + .5, y / .084 + .5)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def carrier():
    foil = material("Heat-sealed aluminium", (.39, .42, .41), .72, .26)
    # Print on the foil and a fine heat-seal grid, shared by both flat faces.
    width, height = 192, 336
    img = bpy.data.images.new("Foil seal", width, height)
    pixels = []
    for y in range(height):
        for x in range(width):
            grain = .018 * math.sin(x * 1.21 + y * 1.83) + .022 * math.cos((x + y) * 1.57)
            stripe = 44 <= y < 55 or 59 <= y < 62
            base = (.10, .26, .24) if stripe else (.51, .54, .53)
            pixels.extend([c + grain for c in base] + [1])
    img.pixels.foreach_set(pixels)
    img.pack()
    tex = foil.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    shader = next(n for n in foil.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    foil.node_tree.links.new(tex.outputs["Color"], shader.inputs["Base Color"])
    outline = []
    for sx, sy, start in [(1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)]:
        for step in range(5):
            angle = math.radians(start + 22.5 * step)
            outline.append((sx * .020 + .004 * math.cos(angle), sy * .038 + .004 * math.sin(angle)))
    return loft("Foil", [[(x, y, z) for x, y in outline] for z in [-.001, .0002]], [foil], [0])


def dose(label, x, y, cream, ochre, plastic):
    # A two-colour oblong capsule sits inside a thermoformed clear blister.
    rows = []
    for dx, radius in [(-.0077, .0008), (-.0071, .0021), (-.0058, .0030),
                       (-.0045, .0033), (.0003, .0033), (.0006, .0035),
                       (.0045, .0035), (.0060, .0032), (.0072, .0022), (.0078, .0008)]:
        rows.append([(x + dx, y + radius * math.cos(j * math.tau / 12),
                      .0029 + .8 * radius * math.sin(j * math.tau / 12)) for j in range(12)])
    loft("Capsule " + label, rows, [ochre, cream], [0] * 5 + [1] * 4, True)
    rows = []
    for rx, ry, z in [(.0103, .0060, .0002), (.0102, .0059, .0007),
                      (.0090, .0049, .0039), (.0078, .0039, .0057), (.0060, .0025, .0063)]:
        rows.append([(x + rx * math.cos(j * math.tau / 16), y + ry * math.sin(j * math.tau / 16), z)
                     for j in range(16)])
    loft("Pocket " + label, rows, [plastic], [0] * 4, True)


bpy.ops.wm.read_factory_settings(use_empty=True)
carrier()
cream = material("Ivory capsule", (.59, .52, .39), .44)
ochre = material("Ochre capsule cap", (.33, .085, .027), .40)
plastic = material("Formed clear film", (.38, .50, .48), .29, .08, .19)
for row, y in enumerate([-.011, .010, .031]):
    for col, x in enumerate([-.011, .011]):
        dose(f"{row + 1}{chr(65 + col)}", x, y, cream, ochre, plastic)
objects = list(bpy.context.scene.objects)
report = asset_audit.audit(objects, size=(.048, .084, .0073), size_tolerance=.0002,
                           ground=-.001, contact_tolerance=.0005, budget=3000)
if report["issues"]:
    raise RuntimeError(report["issues"])
print("Audited blister:", report["triangles"], "triangles", report["size"])
# Join by material on export, avoiding a draw call for every repeated pill.
bpy.ops.object.select_all(action="SELECT")
bpy.context.view_layer.objects.active = objects[0]
bpy.ops.object.join()
bpy.context.object.name = "PainkillerBlister"
bpy.ops.export_scene.gltf(filepath=str(ROOT / "assets/models/painkiller_blister.glb"), export_format="GLB")
