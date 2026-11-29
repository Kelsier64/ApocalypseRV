from pathlib import Path
from sys import argv

import bpy


source, destination = map(Path, argv[argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(source.resolve()))
high, = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
low = high.copy()
low.data = high.data.copy()
bpy.context.collection.objects.link(low)
high.select_set(False)
low.select_set(True)
bpy.context.view_layer.objects.active = low
remesh = low.modifiers.new("Manifold base", "REMESH")
remesh.mode = "VOXEL"
remesh.voxel_size = 0.00115
remesh.use_smooth_shade = True
bpy.ops.object.modifier_apply(modifier=remesh.name)
triangulate = low.modifiers.new("Triangulate for simplification", "TRIANGULATE")
bpy.ops.object.modifier_apply(modifier=triangulate.name)
decimate = low.modifiers.new("Pickup triangle budget", "DECIMATE")
decimate.ratio = min(1, 5800 / len(low.data.polygons))
bpy.ops.object.modifier_apply(modifier=decimate.name)
low.name = "Alternator"
low.data.name = "Alternator"
for layer in list(low.data.uv_layers):
    low.data.uv_layers.remove(layer)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=1.15, island_margin=.016, area_weight=.12, scale_to_bounds=True)
bpy.ops.object.mode_set(mode="OBJECT")

material = bpy.data.materials.new("Alternator worn alloy")
material.use_nodes = True
low.data.materials.clear()
low.data.materials.append(material)
nodes = material.node_tree.nodes
shader = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
shader.inputs["Roughness"].default_value = .66
shader.inputs["Metallic"].default_value = .45
settings = bpy.context.scene
settings.render.engine = "CYCLES"
settings.cycles.device = "CPU"
settings.cycles.samples = 2
settings.render.bake.use_selected_to_active = True
settings.render.bake.cage_extrusion = .008
settings.render.bake.max_ray_distance = .025
settings.render.bake.margin = 5
high.select_set(True)

for channel, bake_type in (("Color", "DIFFUSE"), ("Normal", "NORMAL")):
    target = bpy.data.images.new("Alternator " + channel, width=512, height=512, alpha=False)
    if channel == "Normal":
        target.colorspace_settings.name = "Non-Color"
    image_node = nodes.new("ShaderNodeTexImage")
    image_node.image = target
    nodes.active = image_node
    if bake_type == "DIFFUSE":
        bpy.ops.object.bake(type=bake_type, pass_filter={"COLOR"})
        material.node_tree.links.new(image_node.outputs["Color"], shader.inputs["Base Color"])
    else:
        bpy.ops.object.bake(type=bake_type)
        normal = nodes.new("ShaderNodeNormalMap")
        normal.inputs["Strength"].default_value = .6
        material.node_tree.links.new(image_node.outputs["Color"], normal.inputs["Color"])
        material.node_tree.links.new(normal.outputs["Normal"], shader.inputs["Normal"])
    target.pack()

high.select_set(False)
print("Alternator triangles:", len(low.data.polygons))
bpy.ops.export_scene.gltf(filepath=str(destination.resolve()), export_format="GLB", use_selection=True, export_tangents=True)
