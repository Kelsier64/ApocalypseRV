"""Turn the RV's service battery into the Corroded Car Battery: resize, corrode, bake and render the icon."""

import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector, noise


ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "assets/models/rv_service_battery/rv_service_battery.glb"
PAINT = ROOT / "assets/materials/industrial/worn_paint.png"
MODEL = ROOT / "assets/models/corroded_car_battery/corroded_car_battery.glb"
ICON = ROOT / "assets/inventory/corroded_car_battery.png"
WORK = ROOT / ".godot/art-work/corroded_car_battery"

# Metres, Blender axes: the plate faces -Y (Godot +Z). The size of the item's box collider.
SIZE = Vector((0.303, 0.188, 0.221))
# Measured on the resized model.
NEGATIVE = Vector((-0.1025, 0.056, 0.0865))  # Foot of the post, on the lid.
POSITIVE = Vector((0.1025, 0.056, 0.0865))
# Which corroded surface each of the source's materials becomes.
SURFACES = {"OlivePaint": "paint", "DarkPolymer": "dark", "Rubber": "dark", "Steel": "rust",
            "SafetyOchre": "ochre", "Terminal": "lead", "PositiveLead": "red"}


# ---- Geometry

def finish(obj, material, angle=35.0):
    obj.data.materials.clear()
    obj.data.materials.append(material)
    for face in obj.data.polygons:
        face.use_smooth = True
    obj.data.set_sharp_from_angle(angle=math.radians(angle))
    return obj


def load_battery(look):
    bpy.ops.import_scene.gltf(filepath=str(SOURCE))
    obj = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    size = obj.dimensions.copy()
    if obj.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    for vertex in obj.data.vertices:
        vertex.co = Vector(vertex.co[i] * SIZE[i] / size[i] for i in range(3))
    # glTF splits every hard edge; the shading below needs them joined.
    geometry = bmesh.new()
    geometry.from_mesh(obj.data)
    bmesh.ops.remove_doubles(geometry, verts=list(geometry.verts), dist=0.00002)
    geometry.to_mesh(obj.data)
    geometry.free()
    for i, slot in enumerate(obj.data.materials):
        obj.data.materials[i] = look[SURFACES[slot.name.split(".")[0]]]
    for face in obj.data.polygons:
        face.use_smooth = True
    obj.data.set_sharp_from_angle(angle=math.radians(35))
    obj.name = "Battery"
    obj.data.uv_layers[0].name = "Paint"
    obj.data.uv_layers.new(name="Atlas")
    return obj


def grow(name, lumps, triangles, material):
    """Sulphate that crept out of a post: lumps fused into one skin, then roughened."""
    parts = []
    for x, y, z, rx, ry, rz in lumps:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1, location=(x, y, z))
        bpy.context.object.scale = (rx, ry, rz)
        parts.append(bpy.context.object)
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    remesh = obj.modifiers.new("Fuse", "REMESH")
    remesh.mode = "VOXEL"
    remesh.voxel_size = 0.0014
    bpy.ops.object.modifier_apply(modifier=remesh.name)
    obj.data.update()
    normals = [v.normal.copy() for v in obj.data.vertices]
    for vertex, normal in zip(obj.data.vertices, normals):
        at = vertex.co
        vertex.co = at + normal * (0.0030 * noise.noise(at * 170) + 0.0016 * noise.noise(at * 420))
    reduce = obj.modifiers.new("Reduce", "DECIMATE")
    reduce.ratio = min(1.0, triangles / sum(len(f.vertices) - 2 for f in obj.data.polygons))
    bpy.ops.object.modifier_apply(modifier=reduce.name)
    return finish(obj, material, 70.0)


def build_crust(crust):
    x, y, z = NEGATIVE
    grow("Negative bloom", [
        (x, y, z + 0.003, 0.027, 0.025, 0.0075), (x - 0.014, y + 0.006, z + 0.007, 0.013, 0.012, 0.009), (x + 0.013, y + 0.010, z + 0.006, 0.013, 0.011, 0.008),
        (x + 0.011, y - 0.013, z + 0.008, 0.013, 0.012, 0.009), (x - 0.007, y - 0.015, z + 0.009, 0.012, 0.011, 0.009), (x + 0.004, y + 0.004, z + 0.012, 0.012, 0.011, 0.008),
        (x + 0.028, y - 0.006, z + 0.001, 0.014, 0.012, 0.005), (x + 0.040, y + 0.002, z, 0.009, 0.009, 0.004), (x - 0.004, y - 0.032, z, 0.012, 0.013, 0.0045),
        # Over the rear edge and down the wall.
        (x + 0.002, y + 0.028, z, 0.018, 0.012, 0.006), (x, y + 0.0375, z - 0.011, 0.014, 0.0050, 0.014), (x + 0.018, y + 0.0370, z - 0.009, 0.009, 0.0045, 0.010),
        (x - 0.003, y + 0.0365, z - 0.030, 0.009, 0.0050, 0.014), (x - 0.002, y + 0.0350, z - 0.050, 0.0065, 0.0045, 0.014), (x - 0.004, y + 0.0345, z - 0.069, 0.0045, 0.0040, 0.011),
        # And over the left end.
        (x - 0.034, y - 0.008, z, 0.014, 0.016, 0.0055), (x - 0.0475, y - 0.010, z - 0.011, 0.0050, 0.013, 0.014), (x - 0.0475, y - 0.024, z - 0.008, 0.0040, 0.008, 0.009),
        (x - 0.0465, y - 0.008, z - 0.030, 0.0050, 0.008, 0.014), (x - 0.0445, y - 0.009, z - 0.049, 0.0045, 0.0055, 0.013)], 1900, crust)
    x, y, z = POSITIVE
    grow("Positive bloom", [
        (x, y, z + 0.002, 0.023, 0.021, 0.005), (x - 0.013, y - 0.010, z + 0.006, 0.010, 0.010, 0.007), (x + 0.004, y - 0.016, z + 0.005, 0.011, 0.009, 0.007),
        (x + 0.012, y + 0.008, z + 0.006, 0.009, 0.009, 0.007), (x - 0.024, y - 0.004, z, 0.010, 0.010, 0.004)], 700, crust)
    # Weeping vents next to the negative post.
    grow("Vent bloom", [(-0.055, 0.057, z + 0.001, 0.010, 0.009, 0.004), (-0.047, 0.049, z, 0.008, 0.007, 0.003), (-0.030, 0.054, z, 0.007, 0.008, 0.003)], 260, crust)


# ---- Surfaces. Each material yields colour, roughness, metalness and height, baked into one atlas.

class Surface:
    def __init__(self, name):
        self.material = bpy.data.materials.new(name)
        self.material.use_nodes = True
        self.tree = self.material.node_tree
        self.tree.nodes.clear()
        self.output = self.tree.nodes.new("ShaderNodeOutputMaterial")
        self.position = self.node("ShaderNodeNewGeometry").outputs["Position"]
        self.passes = {}

    def node(self, kind, **settings):
        made = self.tree.nodes.new(kind)
        for key, value in settings.items():
            setattr(made, key, value)
        return made

    def plug(self, socket, value):
        if isinstance(value, bpy.types.NodeSocket):
            self.tree.links.new(value, socket)
        elif isinstance(value, tuple) and len(value) == 3 and socket.type == "RGBA":
            socket.default_value = (*value, 1.0)
        else:
            socket.default_value = value

    def math(self, operation, a, b=0.0, clamp=False):
        made = self.node("ShaderNodeMath", operation=operation, use_clamp=clamp)
        self.plug(made.inputs[0], a)
        self.plug(made.inputs[1], b)
        return made.outputs[0]

    def mix(self, factor, a, b, blend="MIX"):
        made = self.node("ShaderNodeMix", data_type="RGBA", blend_type=blend)
        for socket, value in zip([s for s in made.inputs if s.enabled], (factor, a, b)):
            self.plug(socket, value)
        return next(s for s in made.outputs if s.enabled)

    def blend(self, factor, a, b):
        made = self.node("ShaderNodeMix", data_type="FLOAT")
        for socket, value in zip([s for s in made.inputs if s.enabled], (factor, a, b)):
            self.plug(socket, value)
        return next(s for s in made.outputs if s.enabled)

    def step(self, value, low, high):
        """0 at low, 1 at high, smooth between; low may be the larger."""
        made = self.node("ShaderNodeMapRange", interpolation_type="SMOOTHSTEP")
        flip = low > high
        for key, item in (("Value", value), ("From Min", min(low, high)), ("From Max", max(low, high)),
                          ("To Min", 1.0 if flip else 0.0), ("To Max", 0.0 if flip else 1.0)):
            self.plug(next(s for s in made.inputs if s.name == key and s.enabled), item)
        return next(s for s in made.outputs if s.enabled)

    def image(self, path):
        made = self.node("ShaderNodeTexImage", image=bpy.data.images.load(str(path), check_existing=True))
        self.plug(made.inputs["Vector"], self.node("ShaderNodeUVMap", uv_map="Paint").outputs[0])
        return made.outputs["Color"]

    def noise(self, scale, detail=4.0, stretch=(1, 1, 1), shift=0.0):
        mapping = self.node("ShaderNodeMapping")
        self.plug(mapping.inputs["Vector"], self.position)
        mapping.inputs["Scale"].default_value = stretch
        mapping.inputs["Location"].default_value = (shift, shift, shift)
        made = self.node("ShaderNodeTexNoise")
        self.plug(made.inputs["Vector"], mapping.outputs[0])
        made.inputs["Scale"].default_value = scale
        made.inputs["Detail"].default_value = detail
        return next(s for s in made.outputs if s.type == "VALUE")

    def axis(self, index):
        split = self.node("ShaderNodeSeparateXYZ")
        self.plug(split.inputs[0], self.position)
        return split.outputs[index]

    def reach(self, center, scale=(1, 1, 1)):
        offset = self.node("ShaderNodeVectorMath", operation="SUBTRACT")
        self.plug(offset.inputs[0], self.position)
        offset.inputs[1].default_value = center
        scaled = self.node("ShaderNodeVectorMath", operation="MULTIPLY")
        self.plug(scaled.inputs[0], offset.outputs[0])
        scaled.inputs[1].default_value = scale
        length = self.node("ShaderNodeVectorMath", operation="LENGTH")
        self.plug(length.inputs[0], scaled.outputs[0])
        return length.outputs["Value"]

    def crevice(self, distance):
        made = self.node("ShaderNodeAmbientOcclusion", samples=16)
        made.inputs["Distance"].default_value = distance
        return self.step(made.outputs["AO"], 0.95, 0.45)

    def edges(self, radius):
        bevel = self.node("ShaderNodeBevel", samples=8)
        bevel.inputs["Radius"].default_value = radius
        dot = self.node("ShaderNodeVectorMath", operation="DOT_PRODUCT")
        self.plug(dot.inputs[0], bevel.outputs[0])
        self.plug(dot.inputs[1], self.node("ShaderNodeNewGeometry").outputs["Normal"])
        return self.step(dot.outputs["Value"], 0.985, 0.86)

    def acid(self):
        """Where the leak has reached: wide around the negative post and down the wall, small elsewhere."""
        ragged = self.math("MULTIPLY", self.math("SUBTRACT", self.noise(38, 6), 0.5), 0.075)
        spread = [(self.reach((-0.110, 0.064, 0.070), (0.95, 0.8, 0.45)), 0.074, 0.030),
                  (self.reach((0.1025, 0.056, 0.0865), (1, 1, 0.7)), 0.052, 0.024),
                  (self.reach((-0.045, 0.055, 0.0865)), 0.036, 0.014)]
        total = 0.0
        for distance, far, near in spread:
            total = self.math("MAXIMUM", total, self.step(self.math("ADD", distance, ragged), far, near))
        return total

    def set(self, color, roughness, metallic, height, strength=1.0):
        self.passes = {"color": color, "roughness": roughness, "metallic": metallic}
        bump = self.node("ShaderNodeBump")
        bump.inputs["Strength"].default_value = strength
        bump.inputs["Distance"].default_value = 0.001
        self.plug(bump.inputs["Height"], height)
        self.shader = self.node("ShaderNodeBsdfPrincipled")
        self.plug(self.shader.inputs["Normal"], bump.outputs[0])
        self.emission = self.node("ShaderNodeEmission")
        return self.material

    def show(self, name):
        if name == "normal":
            self.tree.links.new(self.shader.outputs[0], self.output.inputs[0])
            return
        value = self.passes[name]
        for link in list(self.emission.inputs["Color"].links):
            self.tree.links.remove(link)  # A constant would lose to the previous pass.
        self.plug(self.emission.inputs["Color"], value if not isinstance(value, float) else (value,) * 3)
        self.tree.links.new(self.emission.outputs[0], self.output.inputs[0])


CRUST_PALE = (0.56, 0.61, 0.56)
CRUST_TEAL = (0.20, 0.32, 0.30)
PAINT_TINT = (0.14, 0.18, 0.12)  # The source's OlivePaint factor.
RUST = (0.125, 0.052, 0.024)


def stained(s, color, roughness, height):
    """What every plastic part shares: grime in the joints, then the leak on top."""
    grain = s.noise(520, 3)
    color = s.mix(s.math("MULTIPLY", s.crevice(0.012), 0.75), color, (0.030, 0.026, 0.021))
    leak = s.acid()
    salt = s.mix(s.step(s.noise(95, 5, shift=3.0), 0.38, 0.62), CRUST_TEAL, CRUST_PALE)
    color = s.mix(s.math("MULTIPLY", leak, 0.88), color, salt)
    return color, s.blend(leak, roughness, 0.95), s.math("ADD", height, s.math("MULTIPLY", leak, s.math("MULTIPLY", grain, 1.8)))


def surfaces():
    made = {}

    s = Surface("Faded paint")
    blotch, fine = s.noise(24, 6), s.noise(300, 4)
    color = s.mix(1.0, s.image(PAINT), PAINT_TINT, "MULTIPLY")
    # Years of sun: the camouflage survives only as a ghost.
    color = s.mix(s.blend(s.step(blotch, 0.34, 0.66), 0.30, 0.72), color, (0.150, 0.162, 0.138))
    # Rust creeps up from the base, down from the lid and out of every chipped edge.
    ragged = s.math("MULTIPLY", s.math("SUBTRACT", s.noise(42, 7, shift=5.0), 0.5), 0.16)
    low = s.step(s.math("ADD", s.axis(2), ragged), -0.050, -0.088)
    high = s.step(s.math("ADD", s.axis(2), ragged), 0.030, 0.062)
    spots = s.step(s.noise(34, 8, shift=9.0), 0.60, 0.655)
    streaks = s.math("MULTIPLY", s.step(s.noise(70, 4, (1, 1, 0.09), 3.0), 0.54, 0.68), 0.55)
    rusted = s.math("MAXIMUM", s.math("MAXIMUM", low, s.math("MULTIPLY", high, 0.7)), s.math("MAXIMUM", spots, s.edges(0.0025)), True)
    scale = s.mix(s.step(s.noise(170, 6), 0.35, 0.65), RUST, (0.215, 0.095, 0.042))
    color = s.mix(streaks, color, (0.120, 0.070, 0.042))
    color = s.mix(rusted, color, scale)
    height = s.math("ADD", s.math("MULTIPLY", fine, s.blend(rusted, 0.25, 1.3)), s.math("MULTIPLY", rusted, -0.5))
    c, r, h = stained(s, color, s.blend(rusted, 0.80, 0.95), height)
    s.set(c, r, 0.0, h, 0.7)
    made["paint"] = s

    s = Surface("Faded plate ink")
    color = s.mix(s.step(s.noise(120, 5), 0.42, 0.60), (0.215, 0.130, 0.050), (0.060, 0.052, 0.042))
    c, r, h = stained(s, color, 0.88, s.noise(300, 4))
    s.set(c, r, 0.0, h, 0.4)
    made["ochre"] = s

    s = Surface("Faded red collar")
    color = s.mix(s.step(s.noise(90, 5), 0.38, 0.66), (0.165, 0.036, 0.026), (0.200, 0.115, 0.090))
    c, r, h = stained(s, color, 0.85, s.noise(300, 4))
    s.set(c, r, 0.0, h, 0.4)
    made["red"] = s

    s = Surface("Chalked plastic")
    blotch = s.noise(44, 9, shift=2.0)
    color = s.mix(s.step(blotch, 0.30, 0.72), (0.036, 0.041, 0.039), (0.088, 0.096, 0.090))
    color = s.mix(s.math("MULTIPLY", s.edges(0.0022), 0.55), color, (0.20, 0.215, 0.20))
    scratches = s.step(s.noise(55, 3, (1, 8, 1), 9.0), 0.66, 0.72)
    color = s.mix(s.math("MULTIPLY", scratches, 0.4), color, (0.19, 0.20, 0.19))
    dust = s.math("MULTIPLY", s.step(s.axis(2), -0.085, -0.105), 0.6)
    color = s.mix(dust, color, (0.135, 0.108, 0.080))
    c, r, h = stained(s, color, s.blend(blotch, 0.62, 0.88), s.math("SUBTRACT", s.math("MULTIPLY", s.noise(300, 4), 0.35), s.math("MULTIPLY", scratches, 0.4)))
    s.set(c, r, 0.0, h, 0.5)
    made["dark"] = s

    s = Surface("Lead")
    worn = s.step(s.noise(140, 5), 0.42, 0.60)
    color = s.mix(worn, (0.21, 0.215, 0.21), (0.33, 0.36, 0.33))
    s.set(color, s.blend(worn, 0.50, 0.90), s.blend(worn, 0.75, 0.0), s.noise(260, 5), 0.9)
    made["lead"] = s

    s = Surface("Rusted plate frame")
    pits = s.noise(150, 6)
    color = s.mix(s.step(pits, 0.35, 0.62), (0.055, 0.026, 0.016), (0.215, 0.092, 0.038))
    bare = s.math("MULTIPLY", s.edges(0.0012), s.step(s.noise(90, 4, shift=6.0), 0.45, 0.60))
    color = s.mix(bare, color, (0.24, 0.23, 0.215))
    color = s.mix(s.step(s.noise(75, 5, shift=8.0), 0.60, 0.68), color, CRUST_PALE)
    s.set(color, s.blend(bare, 0.92, 0.5), s.blend(bare, 0.0, 0.8), pits, 1.0)
    made["rust"] = s

    s = Surface("Sulphate")
    grain = s.noise(260, 6)
    color = s.mix(s.step(s.noise(75, 5, shift=1.0), 0.34, 0.62), CRUST_TEAL, CRUST_PALE)
    color = s.mix(s.step(grain, 0.56, 0.72), color, (0.74, 0.75, 0.69))
    color = s.mix(s.math("MULTIPLY", s.step(s.noise(60, 5, shift=13.0), 0.60, 0.70), 0.7), color, (0.20, 0.125, 0.060))
    color = s.mix(s.math("MULTIPLY", s.crevice(0.006), 0.7), color, (0.075, 0.120, 0.112))
    s.set(color, 0.96, 0.0, grain, 1.0)
    made["crust"] = s
    return made


def bake(obj, made, size):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.use_denoising = False
    scene.render.bake.margin = 8
    images = {}
    for name in ("color", "roughness", "metallic", "normal"):
        image = bpy.data.images.new(name, size, size, alpha=False, float_buffer=name != "color")
        image.colorspace_settings.name = "sRGB" if name == "color" else "Non-Color"
        images[name] = image
        for surface in made.values():
            surface.show(name)
            target = surface.node("ShaderNodeTexImage", image=image)
            surface.tree.nodes.active = target
        scene.cycles.samples = 16 if name in ("color", "normal") else 8
        bpy.ops.object.bake(type="NORMAL" if name == "normal" else "EMIT")
    # glTF reads roughness from green and metalness from blue.
    import numpy
    rough, metal = (numpy.array(images[n].pixels[:]).reshape(-1, 4) for n in ("roughness", "metallic"))
    packed = numpy.ones_like(rough)
    packed[:, 1], packed[:, 2] = rough[:, 0], metal[:, 0]
    orm = bpy.data.images.new("orm", size, size, alpha=False)
    orm.colorspace_settings.name = "Non-Color"
    orm.pixels = packed.ravel().tolist()
    normal = bpy.data.images.new("normal_8bit", size, size, alpha=False)
    normal.colorspace_settings.name = "Non-Color"
    normal.pixels = images["normal"].pixels[:]
    result = {"color": images["color"], "orm": orm, "normal": normal}
    WORK.mkdir(parents=True, exist_ok=True)
    for name, image in result.items():
        image.filepath_raw = str(WORK / f"{name}.png")  # Godot prefixes the extracted copy with the GLB's name.
        image.file_format = "PNG"
        image.save()
        image.pack()
    return result


def textured(images):
    material = bpy.data.materials.new("Corroded car battery")
    material.use_nodes = True
    tree = material.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")

    def texture(name):
        made = tree.nodes.new("ShaderNodeTexImage")
        made.image = images[name]
        return made.outputs["Color"]
    tree.links.new(texture("color"), shader.inputs["Base Color"])
    split = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(texture("orm"), split.inputs[0])
    tree.links.new(split.outputs[1], shader.inputs["Roughness"])
    tree.links.new(split.outputs[2], shader.inputs["Metallic"])
    normal = tree.nodes.new("ShaderNodeNormalMap")
    tree.links.new(texture("normal"), normal.inputs["Color"])
    tree.links.new(normal.outputs[0], shader.inputs["Normal"])
    return material


def render_icon(path):
    scene = bpy.context.scene
    scene.cycles.samples = 48
    scene.cycles.use_denoising = True
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x = scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = str(path)
    scene.world = bpy.data.worlds.new("Icon fill")
    scene.world.use_nodes = True
    background = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
    background.inputs["Color"].default_value = (0.20, 0.21, 0.23, 1.0)
    # From the side of the bloom, so the slot shows at a glance that this one is dead.
    bpy.ops.object.camera_add(location=(-0.55, -0.80, 0.80))
    camera = bpy.context.object
    camera.rotation_euler = (-camera.location).to_track_quat("-Z", "Y").to_euler()
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = 0.40
    scene.camera = camera
    for position, power, size in [((-0.5, -0.65, 0.9), 17, 0.65), ((0.7, -0.40, 0.4), 9, 0.50), ((0.2, 0.6, 0.65), 9, 0.55)]:
        bpy.ops.object.light_add(type="AREA", location=position)
        light = bpy.context.object
        light.rotation_euler = (-Vector(position)).to_track_quat("-Z", "Y").to_euler()
        light.data.energy = power
        light.data.size = size
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blockout", action="store_true", help="Export the untextured shapes to the work folder")
    parser.add_argument("--texture-size", type=int, default=1024)
    parser.add_argument("--model", type=Path, default=MODEL)
    parser.add_argument("--icon", type=Path, default=ICON)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    made = surfaces()
    look = {name: surface.material for name, surface in made.items()}
    load_battery(look)
    build_crust(look["crust"])

    bpy.ops.object.select_all(action="SELECT")
    bpy.context.view_layer.objects.active = bpy.data.objects["Battery"]
    bpy.ops.object.join()
    obj = bpy.context.object
    for layer in list(obj.data.uv_layers):
        layer.active = layer.active_render = layer.name == "Atlas"
    obj.name = obj.data.name = "CorrodedCarBattery"
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    print("TRIANGLES", sum(len(f.vertices) - 2 for f in obj.data.polygons), "SIZE", tuple(round(v, 4) for v in obj.dimensions))

    path = ROOT / args.model
    if args.blockout:
        path = WORK / "blockout.glb"
        obj.data.materials.clear()
    else:
        material = textured(bake(obj, made, args.texture_size))
        obj.data.uv_layers.remove(obj.data.uv_layers["Paint"])
        obj.data.materials.clear()
        obj.data.materials.append(material)
        for face in obj.data.polygons:
            face.material_index = 0
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", export_animations=False)
    if not args.blockout:
        render_icon(ROOT / args.icon)


if __name__ == "__main__":
    main()
