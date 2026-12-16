"""Build the closed Engine Repair Kit and its inventory render in Blender."""

import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[2]
MODEL = ROOT / "assets/models/engine_repair_kit/engine_repair_kit.glb"
ICON = ROOT / "assets/inventory/engine_repair_kit.png"
WORK = ROOT / ".godot/art-work/engine_repair_kit"


def material(name, color, roughness, metallic=0.0, wear=None):
    result = bpy.data.materials.new(name)
    result.diffuse_color = (*color, 1.0)
    shader = next(node for node in result.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = result.diffuse_color
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if wear is not None:
        tree = result.node_tree
        texture = tree.nodes.new("ShaderNodeTexImage")
        texture.image = wear
        tint = tree.nodes.new("ShaderNodeMix")
        tint.data_type = "RGBA"
        tint.blend_type = "MULTIPLY"
        factor, base, detail = [socket for socket in tint.inputs if socket.enabled]
        factor.default_value = 1.0
        base.default_value = result.diffuse_color
        tree.links.new(texture.outputs["Color"], detail)
        tree.links.new(next(socket for socket in tint.outputs if socket.enabled), shader.inputs["Base Color"])
    return result


def soften(obj, radius):
    bevel = obj.modifiers.new("Molded edges", "BEVEL")
    bevel.width = radius
    bevel.segments = 2
    bevel.harden_normals = True
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=bevel.name)
    for face in obj.data.polygons:
        face.use_smooth = True
    normals = obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=normals.name)


def block(name, center, size, finish, radius=0.003):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    obj = bpy.context.object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(finish)
    soften(obj, radius)
    return obj


def mesh_object(name, vertices, faces, finish):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    geometry = bmesh.new()
    geometry.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(geometry, faces=list(geometry.faces))
    geometry.to_mesh(mesh)
    geometry.free()
    uv = mesh.uv_layers.new()
    for face in mesh.polygons:
        normal = face.normal
        projection = max(range(3), key=lambda axis: abs(normal[axis]))
        axes = [axis for axis in range(3) if axis != projection]
        for corner in face.loop_indices:
            point = mesh.vertices[mesh.loops[corner].vertex_index].co
            uv.data[corner].uv = (point[axes[0]] / 0.4 + 0.5, point[axes[1]] / 0.4 + 0.5)
    mesh.materials.append(finish)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def rounded_loop(width, depth, radius, z, y_offset):
    corners = ((1, 1), (-1, 1), (-1, -1), (1, -1))
    return [
        (x * (width / 2 - radius) + radius * math.cos(angle),
         y * (depth / 2 - radius) + radius * math.sin(angle) + y_offset, z)
        for quadrant, (x, y) in enumerate(corners)
        for angle in (math.radians(quadrant * 90 + step * 22.5) for step in range(5))
    ]


def molded_shell(name, rings, finish):
    """Join closed horizontal sections with caps at either end of the profile."""
    loops = [rounded_loop(*ring) for ring in rings]
    sides = len(loops[0])
    faces = [tuple(reversed(range(sides)))]
    for row in range(len(loops) - 1):
        for side in range(sides):
            a = row * sides + side
            b = row * sides + (side + 1) % sides
            faces.append((a, b, b + sides, a + sides))
    faces.append(tuple(range((len(loops) - 1) * sides, len(loops) * sides)))
    obj = mesh_object(name, [point for loop in loops for point in loop], faces, finish)
    for face in obj.data.polygons[1:-1]:
        face.use_smooth = True
    bpy.context.view_layer.objects.active = obj
    normals = obj.modifiers.new("Weighted normals", "WEIGHTED_NORMAL")
    bpy.ops.object.modifier_apply(modifier=normals.name)
    return obj


def build_shell(body, lid, rubber):
    # Bottom bumpers meet the original collider at Z=-0.12. The lid closes on a dark gasket.
    molded_shell("Molded base", [
        (0.364, 0.232, 0.018, -0.114, 0), (0.382, 0.248, 0.021, -0.106, 0),
        (0.390, 0.256, 0.022, -0.086, 0), (0.400, 0.270, 0.024, 0.012, 0),
        (0.398, 0.268, 0.023, 0.028, 0), (0.389, 0.260, 0.021, 0.034, 0),
    ], body)
    molded_shell("Compressed lid gasket", [
        (0.392, 0.263, 0.022, 0.027, 0), (0.395, 0.266, 0.023, 0.035, 0),
        (0.392, 0.263, 0.022, 0.042, 0),
    ], rubber)
    molded_shell("Recessed molded lid", [
        (0.395, 0.265, 0.022, 0.039, 0), (0.400, 0.272, 0.024, 0.046, 0),
        (0.396, 0.268, 0.026, 0.094, 0), (0.382, 0.254, 0.026, 0.112, 0),
        (0.363, 0.234, 0.022, 0.120, 0), (0.238, 0.143, 0.018, 0.120, -0.009),
        (0.226, 0.131, 0.016, 0.115, -0.009), (0.219, 0.124, 0.015, 0.083, -0.009),
        (0.209, 0.114, 0.012, 0.074, -0.009),
    ], lid)
    for x in (-0.138, 0.138):
        for y in (-0.081, 0.081):
            block("Recessed foot", (x, y, -0.113), (0.067, 0.051, 0.014), rubber, 0.006)


def build_handle(rubber, steel):
    # The arms meet the two hinge blocks. The well drops below the middle of the grip.
    outline = [(-0.090, 0.037), (-0.090, -0.041), (-0.076, -0.063), (0.076, -0.063),
               (0.090, -0.041), (0.090, 0.037), (0.059, 0.037), (0.059, -0.025),
               (0.049, -0.032), (-0.049, -0.032), (-0.059, -0.025), (-0.059, 0.037)]
    count = len(outline)
    cap_faces = [tuple(reversed(range(count))), tuple(range(count, 2 * count))]
    walls = [(i, (i + 1) % count, (i + 1) % count + count, i + count) for i in range(count)]
    handle = mesh_object("Folded carry handle", [(x, y, z) for z in (0.092, 0.113) for x, y in outline],
                         cap_faces + walls, rubber)
    soften(handle, 0.004)
    for x in (-0.075, 0.075):
        block("Handle hinge base", (x, 0.027, 0.085), (0.040, 0.038, 0.024), rubber, 0.005)
        block("Handle pivot pin", (x, 0.031, 0.102), (0.041, 0.009, 0.009), steel, 0.003)


def build_hardware(body, rubber, steel, pin, ivory):
    for x in (-0.119, 0.119):
        block("Draw latch backing plate", (x, -0.127, 0.035), (0.052, 0.015, 0.090), rubber, 0.004)
        block("Latch lower shoe", (x, -0.132, -0.004), (0.047, 0.015, 0.020), steel, 0.004)
        block("Latch lever", (x, -0.135, 0.024), (0.031, 0.010, 0.046), steel, 0.004)
        block("Latch roller", (x, -0.134, 0.047), (0.043, 0.012, 0.012), pin, 0.004)
        block("Latch upper catch", (x, -0.131, 0.063), (0.044, 0.016, 0.022), steel, 0.004)
        block("Hinge lower leaf", (x, 0.132, 0.011), (0.062, 0.016, 0.048), steel, 0.004)
        block("Hinge upper leaf", (x, 0.130, 0.060), (0.057, 0.013, 0.035), steel, 0.004)
        block("Hinge knuckle", (x, 0.134, 0.036), (0.061, 0.012, 0.017), steel, 0.004)
    for side in (-1, 1):
        for y in (-0.061, 0.061):
            block("Side impact rib", (side * 0.188, y, -0.034), (0.023, 0.021, 0.074), body, 0.005)
    # An inset cream inlay preserves the color cue on the original graybox.
    block("Cream lid inlay", (-0.145, -0.003, 0.1198), (0.023, 0.157, 0.0012), ivory, 0.00025)


def render_icon(path):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 256
    scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = str(path)
    scene.world = bpy.data.worlds.new("Icon fill")
    background = next(node for node in scene.world.node_tree.nodes if node.type == "BACKGROUND")
    background.inputs["Color"].default_value = (0.13, 0.14, 0.16, 1.0)

    bpy.ops.object.camera_add(location=(0.57, -0.90, 0.63))
    camera = bpy.context.object
    camera.rotation_euler = (-camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 0.58
    scene.camera = camera

    for position, power, size in [((-0.5, -0.65, 0.9), 43, 0.65), ((0.7, -0.30, 0.4), 14, 0.50),
                                   ((0.2, 0.6, 0.65), 30, 0.55)]:
        bpy.ops.object.light_add(type="AREA", location=position)
        light = bpy.context.object
        light.rotation_euler = (-Vector(position)).to_track_quat("-Z", "Y").to_euler()
        light.data.energy = power
        light.data.size = size
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blockout", action="store_true", help="Export the basic shells to the work folder")
    parser.add_argument("--model", type=Path, default=MODEL)
    parser.add_argument("--icon", type=Path, default=ICON)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    wear = bpy.data.images.load(str(ROOT / "assets/models/loot_surface_wear.png"))
    body = material("Aged orange molded polymer", (0.46, 0.139, 0.046), 0.60, wear=wear)
    lid = material("Orange lid polymer", (0.55, 0.168, 0.064), 0.49, wear=wear)
    rubber = material("Graphite rubber", (0.025, 0.029, 0.030), 0.71)
    steel = material("Dark zinc hardware", (0.16, 0.18, 0.18), 0.43, 0.70)
    pin = material("Brushed latch roller", (0.30, 0.32, 0.30), 0.33, 0.68)
    ivory = material("Faded cream inlay", (0.58, 0.52, 0.35), 0.66, wear=wear)

    build_shell(body, lid, rubber)
    model_path = ROOT / args.model
    if args.blockout:
        model_path = WORK / "blockout.glb"
    else:
        build_handle(rubber, steel)
        build_hardware(body, rubber, steel, pin, ivory)

    bpy.ops.object.select_all(action="SELECT")
    bpy.context.view_layer.objects.active = bpy.data.objects["Molded base"]
    bpy.ops.object.join()
    bpy.context.object.name = "EngineRepairKitModel"
    bpy.context.object.data.name = "EngineRepairKitMesh"
    model_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(model_path), export_format="GLB", export_animations=False)
    if not args.blockout:
        render_icon(ROOT / args.icon)


if __name__ == "__main__":
    main()
