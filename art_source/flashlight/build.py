"""Build the worn metal flashlight, its wear textures and its inventory render in Blender."""

import argparse
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
import numpy as np


ROOT = Path(__file__).resolve().parents[2]
MODEL = ROOT / "assets/models/flashlight/flashlight.glb"
ICON = ROOT / "assets/inventory/flashlight.png"
WORK = ROOT / ".godot/art-work/flashlight"

# Metres, Blender axes. The light points along +Z (Godot +Y) and the switch faces -Y (Godot +Z).
# Every profile is (radius, z), from the axis at the back, around the outside, to the axis at the front.
SIDES = 48
BARREL = [
    (0, -.1265), (.0150, -.1265), (.0165, -.1300), (.0215, -.1300), (.0235, -.1280),  # Tail cap
    (.0235, -.1215), (.0222, -.1205), (.0222, -.1185), (.0235, -.1175), (.0235, -.1075),
    (.0225, -.1065), (.0208, -.1060), (.0208, -.1035),  # Thread gap between cap and tube
    (.0222, -.1030), (.0230, -.1015), (.0230, .0140), (.0222, .0150), (.0215, .0155),  # Knurled grip
    (.0215, .0520), (0, .0520),  # Plain tube, closed inside the head
]
HEAD = [
    (0, .0470), (.0205, .0470), (.0238, .0478), (.0245, .0488), (.0245, .0535), (.0236, .0545),
    (.0236, .0560), (.0255, .0610), (.0300, .0700), (.0330, .0765), (.0340, .0800),  # Flare
    (.0340, .0860), (.0325, .0868), (.0325, .0888), (.0340, .0896),  # Two finger grooves
    (.0340, .0940), (.0325, .0948), (.0325, .0968), (.0340, .0976),
    (.0340, .1060), (.0330, .1068), (.0330, .1084),  # Bezel seam
    (.0345, .1092), (.0352, .1100), (.0352, .1270), (.0340, .1300), (.0318, .1300), (.0308, .1290),
    (.0308, .0830), (0, .0830),  # Cavity behind the reflector
]
KNURL = (-.1012, .0137)
KNURL_COUNT = 48  # Diamonds around the grip, about 3 mm each
SWITCH_Z = .0340

BOWL_RIM, BOWL_FLOOR, BOWL_RADIUS = .1225, .0880, .0306
BOWL = [(r, BOWL_FLOOR + (BOWL_RIM - BOWL_FLOOR) * (r / BOWL_RADIUS) ** 2)
        for r in np.linspace(BOWL_RADIUS, .0055, 10)]
BULB = [(.0046, .0886), (.0046, .0925), (.0042, .0950), (.0031, .0972), (.0016, .0984), (0, .0988)]
REFLECTOR = [(0, .0845), (.0070, .0845), (.0306, .1190)] + BOWL + BULB
GLASS = [(0, .1230), (.0307, .1230), (.0307, .1248), (.0200, .1262), (.0100, .1269), (0, .1271)]

WIDTH, HEIGHT = 512, 1024
SPLIT = .52  # Barrel texture below this V, head above it.


# ---- Geometry

def lengths(profile):
    return np.concatenate([[0], np.cumsum([math.dist(a, b) for a, b in zip(profile, profile[1:])])])


def lathe(name, profile, finish, v_range=(0.0, 1.0), sides=SIDES):
    """Spin a profile around Z. U is the angle and V the distance along the profile."""
    along = lengths(profile)
    v = v_range[0] + (v_range[1] - v_range[0]) * along / along[-1]
    vertices, rings = [], []
    for radius, z in profile:
        count = 1 if radius == 0 else sides
        rings.append(range(len(vertices), len(vertices) + count))
        vertices += [(radius * math.cos(a), radius * math.sin(a), z)
                     for a in (math.tau * i / sides for i in range(count))]
    faces, uvs = [], []
    for row in range(len(profile) - 1):
        low, high = rings[row], rings[row + 1]
        for i in range(sides):
            j, left, right = (i + 1) % sides, i / sides, (i + 1) / sides
            corners = [(low[i % len(low)], left, v[row]), (low[j % len(low)], right, v[row]),
                       (high[j % len(high)], right, v[row + 1]), (high[i % len(high)], left, v[row + 1])]
            if len(low) == 1:
                corners.pop(1)
            elif len(high) == 1:
                corners.pop(2)
            faces.append([corner[0] for corner in corners])
            uvs += [corner[1:] for corner in corners]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    layer = mesh.uv_layers.new()
    for loop, uv in zip(layer.data, uvs):
        loop.uv = uv
    for face in mesh.polygons:
        face.use_smooth = True
    mesh.set_sharp_from_angle(angle=math.radians(32))
    mesh.materials.append(finish)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def build_switch(steel, rubber):
    # Both parts start inside the plain tube (radius 21.5 mm) and rise out of its -Y side.
    collar = lathe("Switch collar", [(0, .0170), (.0100, .0170), (.0100, .0222), (.0092, .0230),
                                     (.0080, .0230), (.0077, .0222), (0, .0222)], steel, sides=28)
    pad = lathe("Switch pad", [(0, .0180), (.0074, .0180), (.0074, .0238), (.0066, .0250),
                               (.0045, .0255), (0, .0257)], rubber, sides=28)
    for part in (collar, pad):
        part.data.transform(Matrix.Translation((0, 0, SWITCH_Z)) @ Matrix.Rotation(math.radians(90), 4, "X"))
    return [collar, pad]


def join(name, parts):
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    parts[0].name = parts[0].data.name = name
    return parts[0]


# ---- Wear textures, painted straight into the lathe UVs

def noise(rng, columns, rows):
    """Smooth value noise that wraps around the barrel."""
    lattice = rng.random((rows + 1, columns))
    x = np.arange(WIDTH) * columns / WIDTH
    y = np.arange(HEIGHT) * rows / HEIGHT
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = x - x0, y - y0
    fx, fy = (fx * fx * (3 - 2 * fx))[None], (fy * fy * (3 - 2 * fy))[:, None]
    at = lambda dy, dx: lattice[np.ix_(y0 + dy, (x0 + dx) % columns)]
    return (at(0, 0) * (1 - fx) + at(0, 1) * fx) * (1 - fy) + (at(1, 0) * (1 - fx) + at(1, 1) * fx) * fy


def step(low, high, value):
    t = np.clip((value - low) / (high - low), 0, 1)
    return t * t * (3 - 2 * t)


def scratches(rng, count, longest):
    mask = np.zeros((HEIGHT, WIDTH))
    for _ in range(count):
        x, y, angle = rng.random() * WIDTH, rng.random() * HEIGHT, rng.normal(math.pi / 2, .9)
        length, strength = rng.uniform(.2, 1) * longest, rng.uniform(.25, 1)
        t = np.linspace(0, 1, int(length * 1.5) + 2)
        bend = rng.normal(0, .08) * length * t * t
        px = (x + math.cos(angle) * t * length + bend).astype(int) % WIDTH
        py = np.clip((y + math.sin(angle) * t * length).astype(int), 0, HEIGHT - 1)
        mask[py, px] = np.maximum(mask[py, px], strength * np.sin(np.pi * t) ** .5)
    return mask


def surface_rows():
    """Radius, z, metres per texel and convex-edge weight for each texture row."""
    radius, z, scale, edge, recess = (np.zeros(HEIGHT) for _ in range(5))
    v = (np.arange(HEIGHT) + .5) / HEIGHT
    for profile, low, high in ((BARREL, 0, SPLIT), (HEAD, SPLIT, 1)):
        rows = (v >= low) & (v < high)
        along = lengths(profile)
        at = (v[rows] - low) / (high - low) * along[-1]
        points = np.array(profile)
        radius[rows], z[rows] = np.interp(at, along, points[:, 0]), np.interp(at, along, points[:, 1])
        scale[rows] = along[-1] / ((high - low) * HEIGHT)
        for i in range(1, len(profile) - 1):
            a, b = points[i] - points[i - 1], points[i + 1] - points[i]
            turn = math.atan2(a[0] * b[1] - a[1] * b[0], a @ b)
            target = edge if turn > .2 else recess if turn < -.2 else None
            if target is not None:
                target[rows] = np.maximum(target[rows], np.exp(-((at - along[i]) / .0011) ** 2))
    return radius, z, scale, edge, recess


def paint_textures():
    rng = np.random.default_rng(4107)
    radius, z, scale, edge, recess = (row[:, None] for row in surface_rows())
    u = (np.arange(WIDTH)[None] + .5) / WIDTH
    broad = noise(rng, 5, 12) * .6 + noise(rng, 13, 30) * .4
    fine = noise(rng, 60, 130) * .5 + noise(rng, 128, 256) * .5
    open_face = step(.008, .014, radius)  # Texels pinch together near the axis.

    # Diamond knurl: two crossing helical cuts leave a raised pyramid in each cell.
    grip = ((z > KNURL[0]) & (z < KNURL[1]) & (radius > .0225) & (np.arange(HEIGHT)[:, None] < SPLIT * HEIGHT)).astype(float)
    pitch = math.tau * .0230 / KNURL_COUNT
    cut = lambda phase: np.abs((phase % 1) * 2 - 1)
    a, b = cut(u * KNURL_COUNT + z / pitch), cut(u * KNURL_COUNT - z / pitch)
    diamond = np.minimum(a, b)
    knurl = np.clip(diamond * 1.5, 0, 1) * grip

    scratch = scratches(rng, 150, 70) * (1 - grip * .75) * open_face
    dents = step(.70, .80, noise(rng, 26, 60)) * step(.52, .70, broad) * open_face
    worn_edge = np.clip(edge * 1.25 * step(.24, .66, broad * .55 + fine * .45), 0, 1)
    palm = step(.38, .72, broad) * grip * step(.55, .95, knurl) * .75
    bare = np.clip(np.maximum.reduce([worn_edge, palm, scratch * .8, dents * step(.35, .7, fine) * .8]), 0, 1)
    grime = np.clip(recess * .85 + grip * (1 - step(.1, .55, diamond)) * .8 + step(.52, .85, 1 - broad) * .35, 0, 1) * (1 - bare)

    def blend(base, tint, mask):
        return base * (1 - mask[..., None]) + np.array(tint) * mask[..., None]

    # sRGB values: cold dark anodising, bare aluminium and dry brown dirt.
    color = np.ones((HEIGHT, WIDTH, 3)) * np.array((.300, .328, .340))
    color *= (.88 + .20 * broad)[..., None]
    color = blend(color, (.150, .140, .125), grime)
    color = blend(color, (.640, .650, .645), bare * .9)
    rough = np.clip(.47 + .14 * (fine - .5) + .30 * grime - .10 * bare, .05, 1)
    metal = np.clip(.62 - .55 * grime + .30 * bare, 0, 1)

    height = knurl * .00042 - scratch * .00005 - dents * .00012 + fine * .00001
    slope_u = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) / (2 * math.tau * np.maximum(radius, .004) / WIDTH)
    slope_v = np.gradient(height, axis=0) / scale
    slope_v[np.abs(np.gradient(grip, axis=0)[:, 0]) > 0] = 0  # The mesh already steps at the grip ends.
    normal = np.dstack([-slope_u, -slope_v, np.ones_like(height)])
    normal /= np.linalg.norm(normal, axis=2, keepdims=True)

    # Emission runs along the reflector profile: hot bulb, fading toward the rim.
    along = lengths(REFLECTOR)
    at = np.linspace(0, along[-1], 256)
    ring, depth = (np.interp(at, along, np.array(REFLECTOR)[:, axis]) for axis in (0, 1))
    glow = np.where(at >= along[-len(BULB)], 1.0, .62 - .40 * ring / BOWL_RADIUS)
    glow = np.repeat((glow[:, None] * np.array((1.0, .96, .87)))[:, None], 8, 1)
    return {"albedo": color, "orm": np.dstack([np.ones_like(rough), rough, metal]),
            "normal": normal * .5 + .5, "glow": glow}


def save_image(name, pixels):
    rows, columns = pixels.shape[:2]
    image = bpy.data.images.new(name, columns, rows, alpha=False)
    image.colorspace_settings.name = "sRGB" if name in ("albedo", "glow") else "Non-Color"
    image.pixels.foreach_set(np.dstack([np.clip(pixels, 0, 1), np.ones((rows, columns))]).astype(np.float32).ravel())
    WORK.mkdir(parents=True, exist_ok=True)
    image.filepath_raw = str(WORK / f"{name}.png")
    image.file_format = "PNG"
    image.save()
    return image


# ---- Materials

def material(name, color, roughness, metallic=0.0, alpha=1.0):
    result = bpy.data.materials.new(name)
    shader = next(node for node in result.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Alpha"].default_value = alpha
    if alpha < 1:
        result.surface_render_method = "BLENDED"
    return result, shader


def texture(tree, image):
    node = tree.nodes.new("ShaderNodeTexImage")
    node.image = image
    return node.outputs["Color"]


def aluminium(images):
    result, shader = material("Worn anodised aluminium", (1, 1, 1), .5, .6)
    tree = result.node_tree
    tree.links.new(texture(tree, images["albedo"]), shader.inputs["Base Color"])
    split = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(texture(tree, images["orm"]), split.inputs[0])
    tree.links.new(split.outputs["Green"], shader.inputs["Roughness"])
    tree.links.new(split.outputs["Blue"], shader.inputs["Metallic"])
    bump = tree.nodes.new("ShaderNodeNormalMap")
    tree.links.new(texture(tree, images["normal"]), bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return result


def reflector(images):
    # Flashlight.gd enables this emission only while the light is on.
    result, shader = material("Reflector and bulb", (.62, .63, .61), .16, .9)
    result.node_tree.links.new(texture(result.node_tree, images["glow"]), shader.inputs["Emission Color"])
    shader.inputs["Emission Strength"].default_value = 4.0
    return result


# ---- Inventory icon

def render_icon(path):
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 64
    scene.cycles.use_denoising = True
    scene.render.resolution_x = scene.render.resolution_y = 256
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filepath = str(path)
    scene.world = bpy.data.worlds.new("Icon fill")
    background = next(node for node in scene.world.node_tree.nodes if node.type == "BACKGROUND")
    background.inputs["Color"].default_value = (.30, .32, .35, 1.0)

    # Lay the flashlight across the frame, switch up and the lens turned toward the viewer.
    pose = Matrix.Rotation(math.radians(-38), 4, "Y") @ Matrix.Rotation(math.radians(38), 4, "X")
    for obj in [o for o in scene.objects if o.type == "MESH"]:
        obj.matrix_world = pose @ obj.matrix_world
    bpy.ops.object.camera_add(location=(0, -1, 0), rotation=(math.radians(90), 0, 0))
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = .235
    scene.camera = camera
    for position, power, size in [((-.45, -.6, .7), 14, .35), ((.6, -.5, .1), 5, .4), ((.1, .5, .7), 12, .5)]:
        bpy.ops.object.light_add(type="AREA", location=position)
        light = bpy.context.object
        light.rotation_euler = (-Vector(position)).to_track_quat("-Z", "Y").to_euler()
        light.data.energy = power
        light.data.size = size
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=MODEL)
    parser.add_argument("--icon", type=Path, default=ICON)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])

    bpy.ops.wm.read_factory_settings(use_empty=True)
    images = {name: save_image(name, pixels) for name, pixels in paint_textures().items()}
    body = aluminium(images)
    steel, _ = material("Zinc switch collar", (.33, .35, .35), .40, .75)
    rubber, _ = material("Black switch rubber", (.022, .024, .025), .72)
    glass, _ = material("Front glass", (.80, .86, .86), .06, 0, .14)

    # player_carry_visual.gd fits the fingers to Barrel's bounds, so the switch belongs to Head.
    lathe("Barrel", BARREL, body, (0, SPLIT))
    join("Head", [lathe("Head", HEAD, body, (SPLIT, 1))] + build_switch(steel, rubber))
    lathe("Lens", REFLECTOR, reflector(images))
    lathe("Glass", GLASS, glass)

    model_path = ROOT / args.model
    model_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=str(model_path), export_format="GLB", export_animations=False)
    render_icon(ROOT / args.icon)


if __name__ == "__main__":
    main()
