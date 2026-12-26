"""Build the plant pot, its tomato plant stages, the harvested tomatoes, the seed packet and their icons."""

import argparse
import math
from pathlib import Path
import random
import sys

import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets/models/plant_pot"
ICONS = ROOT / "assets/inventory"

# Metres, Blender axes (Z up). sRGB colours.
SOIL_TOP = .172
PLASTIC, GRIME, WORN = (.36, .41, .39), (.20, .20, .17), (.50, .54, .51)
SOIL = (.31, .245, .185)
STEM, LEAF, LEAF_TIP = (.36, .44, .22), (.23, .36, .17), (.40, .50, .24)
DRY_STEM, DRY_LEAF, DRY_TIP = (.43, .45, .24), (.37, .41, .19), (.58, .54, .26)
WOOD, TWINE = (.50, .42, .31), (.62, .56, .43)
RED, RED_DARK, SHOULDER = (.70, .15, .09), (.50, .09, .06), (.72, .34, .13)
PAPER, PAPER_DARK, PAPER_FLAP = (.66, .56, .41), (.50, .41, .29), (.72, .62, .47)


def linear(color):
    return tuple(c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in color) + (1.0,)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(x + (y - x) * t for x, y in zip(a, b))


class Shape:
    """Vertices with painted colours, turned into one object."""

    def __init__(self):
        self.vertices, self.colors, self.faces = [], [], []

    def add(self, point, color):
        self.vertices.append(tuple(point))
        self.colors.append(linear(color))
        return len(self.vertices) - 1

    def lathe(self, profile, sides, paint, origin=(0, 0, 0), squash=None):
        """profile runs outward from the axis: (radius, z). paint(radius, z, angle) gives a colour."""
        rings = []
        for radius, z in profile:
            ring = []
            for i in range(1 if radius == 0 else sides):
                angle = math.tau * i / sides
                r = radius * (squash(angle) if squash else 1)
                ring.append(self.add(Vector(origin) + Vector((r * math.cos(angle), r * math.sin(angle), z)), paint(radius, z, angle)))
            rings.append(ring)
        for low, high in zip(rings, rings[1:]):
            for i in range(sides):
                face = [low[i % len(low)], low[(i + 1) % len(low)], high[(i + 1) % len(high)], high[i % len(high)]]
                self.faces.append(list(dict.fromkeys(face)))

    def tube(self, points, radii, color, sides=6):
        points = [Vector(p) for p in points]
        rings = []
        for i, point in enumerate(points):
            along = (points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]).normalized()
            side = along.cross(Vector((0, 0, 1)) if abs(along.z) < .9 else Vector((1, 0, 0))).normalized()
            up = side.cross(along)
            rings.append([self.add(point + (side * math.cos(a) + up * math.sin(a)) * radii[i], color)
                          for a in (math.tau * k / sides for k in range(sides))])
        for low, high in zip(rings, rings[1:]):
            for i in range(sides):
                self.faces.append([low[i], high[i], high[(i + 1) % sides], low[(i + 1) % sides]])
        self.faces += [rings[0], rings[-1][::-1]]

    def leaflet(self, base, forward, side, length, width, colors, fold):
        """A pointed blade creased along its midrib, curling down toward the tip."""
        forward, side = forward.normalized(), side.normalized()
        normal = side.cross(forward).normalized()
        if normal.z < 0:
            normal = -normal
        rows = []
        for t, w, dip in ((.0, .12, 0), (.32, 1, .02), (.68, .72, -.06), (1, 0, -.20)):
            middle = base + forward * length * t + normal * length * dip
            color = mix(colors[0], colors[1], t)
            if w == 0:
                rows.append([self.add(middle, color)] * 3)
                continue
            edge = side * width * w * .5
            rows.append([self.add(middle - edge + normal * width * w * fold, mix(color, colors[1], .35)),
                         self.add(middle, mix(color, colors[0], .5)),
                         self.add(middle + edge + normal * width * w * fold, mix(color, colors[1], .35))])
        for a, b in zip(rows, rows[1:]):
            for i in range(2):
                self.faces.append(list(dict.fromkeys([a[i], a[i + 1], b[i + 1], b[i]])))

    def leaf(self, base, azimuth, length, rise, curl, colors, stem, pairs=2, fold=.18):
        """A tomato leaf: a curling rib with leaflet pairs and one at the end."""
        out = Vector((math.cos(azimuth), math.sin(azimuth), 0))
        across = Vector((-out.y, out.x, 0))
        points, directions, at = [Vector(base)], [], Vector(base)
        steps = 6
        for i in range(steps):
            angle = rise - curl * (i / (steps - 1))
            direction = out * math.cos(angle) + Vector((0, 0, math.sin(angle)))
            at = at + direction * length * .72 / steps
            points.append(at)
            directions.append(direction)
        self.tube(points, [.0022 - .0002 * i for i in range(len(points))], stem, 4)
        for pair in range(pairs):
            i = 2 + pair * 2
            size = length * (.34 if pair == 0 else .40)
            for hand in (-1, 1):
                self.leaflet(points[i], directions[i - 1] * .55 + across * hand, directions[i - 1], size, size * .58, colors, fold)
        self.leaflet(points[-1], directions[-1], across, length * .42, length * .27, colors, fold)

    def tomato(self, center, radius, tilt=0.0, seed=0):
        """A slightly ribbed fruit with its calyx on top."""
        sides, rows = 14, 8
        profile = [(math.sin(math.pi * i / rows) * radius, -math.cos(math.pi * i / rows) * radius * .86) for i in range(rows + 1)]
        profile[0], profile[-1] = (0, -radius * .83), (0, radius * .74)
        rib = lambda angle: 1 + .025 * math.cos(angle * 5 + seed)
        paint = lambda r, z, a: mix(mix(RED_DARK, RED, z / radius + 1), SHOULDER, (z / radius - .45) * 1.1)
        start = len(self.vertices)
        self.lathe(profile, sides, paint, squash=rib)
        for i in range(5):
            angle = math.tau * i / 5 + seed
            out = Vector((math.cos(angle), math.sin(angle), .05))
            self.leaflet(Vector((0, 0, radius * .80)), out, Vector((-out.y, out.x, 0)), radius * .80, radius * .28, (STEM, LEAF_TIP), .1)
        self.tube([(0, 0, radius * .72), (0, 0, radius * 1.15)], [.0028, .0022], STEM, 5)
        turn = Matrix.Translation(center) @ Matrix.Rotation(tilt, 4, "Y")
        for i in range(start, len(self.vertices)):
            self.vertices[i] = tuple(turn @ Vector(self.vertices[i]))

    def box(self, low, high, color, taper=0.0):
        x0, y0, z0 = low
        x1, y1, z1 = high
        for face in ((((x0, y0, z0), (x0, y1, z0), (x1, y1, z0), (x1, y0, z0))),
                     ((x0 + taper, y0 + taper, z1), (x1 - taper, y0 + taper, z1), (x1 - taper, y1 - taper, z1), (x0 + taper, y1 - taper, z1)),
                     ((x0, y0, z0), (x1, y0, z0), (x1 - taper, y0 + taper, z1), (x0 + taper, y0 + taper, z1)),
                     ((x1, y0, z0), (x1, y1, z0), (x1 - taper, y1 - taper, z1), (x1 - taper, y0 + taper, z1)),
                     ((x1, y1, z0), (x0, y1, z0), (x0 + taper, y1 - taper, z1), (x1 - taper, y1 - taper, z1)),
                     ((x0, y1, z0), (x0, y0, z0), (x0 + taper, y0 + taper, z1), (x0 + taper, y1 - taper, z1))):
            self.faces.append([self.add(point, color) for point in face])

    def build(self, name, roughness, sharp=40, double_sided=False):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        paint = mesh.color_attributes.new("Paint", "FLOAT_COLOR", "POINT")
        for slot, color in zip(paint.data, self.colors):
            slot.color = color
        for face in mesh.polygons:
            face.use_smooth = True
        mesh.set_sharp_from_angle(angle=math.radians(sharp))
        mesh.materials.append(painted(name, roughness, double_sided))
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def painted(name, roughness, double_sided):
    material = bpy.data.materials.new(name)
    if not material.node_tree:
        material.use_nodes = True
    material.use_backface_culling = not double_sided
    tree = material.node_tree
    shader = next(node for node in tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = roughness
    color = tree.nodes.new("ShaderNodeVertexColor")
    color.layer_name = "Paint"
    tree.links.new(color.outputs["Color"], shader.inputs["Base Color"])
    return material


def build_pot():
    rng = random.Random(34)
    blotch = [[rng.random() for _ in range(9)] for _ in range(24)]

    def paint(radius, z, angle):
        u = angle / math.tau * 9
        row = blotch[int(max(0, z) * 100) % 24]
        spot = row[int(u) % 9] * (1 - u % 1) + row[(int(u) + 1) % 9] * (u % 1)
        color = mix(PLASTIC, GRIME, .55 * (1 - min(z / .075, 1)) + spot * .22)
        return mix(color, WORN, (.25 + spot * .5) if z > .178 else 0)

    body = Shape()
    body.lathe([(0, .012), (.104, .012), (.106, .016), (.112, .045), (.118, .080), (.124, .115), (.130, .150),
                (.131, .154), (.144, .154), (.147, .157), (.150, .186), (.147, .190), (.138, .190), (.134, .186),
                (.130, .160), (.120, .110)], 32, paint)
    saucer = lambda radius, z, angle: mix(PLASTIC, GRIME, .45 if z < .02 else .15)
    body.lathe([(0, 0), (.118, 0), (.122, .003), (.137, .024), (.135, .027), (.131, .025), (.117, .010), (0, .010)], 32, saucer)
    body.build("Pot", .78)

    soil = Shape()
    heights = [rng.uniform(-.004, .004) for _ in range(64)]
    profile = [(.1335, SOIL_TOP - .004), (.105, SOIL_TOP), (.07, SOIL_TOP + .003), (.035, SOIL_TOP + .001), (0, SOIL_TOP + .003)]
    soil.lathe(profile, 18, lambda r, z, a: mix(SOIL, (.22, .17, .13), rng.random() * .6))
    for i in range(18, len(soil.vertices)):
        x, y, z = soil.vertices[i]
        soil.vertices[i] = (x, y, z + heights[i % 64])
    for _ in range(16):  # Loose clods.
        angle, r, size = rng.uniform(0, math.tau), rng.uniform(.03, .115), rng.uniform(.004, .009)
        soil.lathe([(0, -size), (size, 0), (0, size * .8)], 5, lambda *_: mix(SOIL, (.22, .17, .13), rng.random()),
                   (r * math.cos(angle), r * math.sin(angle), SOIL_TOP + .002))
    soil.build("Soil", .95, 60)


def plant(name, dry, height, leaves, length, fruit=False):
    """One growth stage standing on the pot's soil. A dry plant hangs its leaves and its top."""
    rng = random.Random(name.replace("Dry", ""))
    shape = Shape()
    colors, stem = ((DRY_LEAF, DRY_TIP), DRY_STEM) if dry else ((LEAF, LEAF_TIP), STEM)
    lean = .34 if dry else .06
    steps = 8
    points = []
    for i in range(steps + 1):
        t = i / steps
        sag = lean * t * t * height * (.35 if fruit else 1)
        points.append(Vector((sag + .006 * math.sin(t * 5), .005 * math.sin(t * 7), SOIL_TOP - .004 + height * (t - (.16 * t ** 3 if dry else 0)))))
    thick = .0022 + height * .009
    shape.tube(points, [thick * (1 - .55 * i / steps) for i in range(steps + 1)], stem, 6)
    for i in range(leaves):
        t = .26 + .74 * i / max(1, leaves - 1) if leaves > 2 else 1.0
        k = min(int(t * steps), steps - 1)
        base = points[k].lerp(points[k + 1], t * steps - k)
        size = length * (1.12 - .5 * t if leaves > 4 else 1) * rng.uniform(.9, 1.1)
        azimuth = i * 2.4 + rng.uniform(-.25, .25)
        rise = (-.35 if dry else .55 + .35 * t) + rng.uniform(-.1, .1)
        shape.leaf(base, azimuth, size, rise, 1.05 if dry else .95, colors, stem, 1 if leaves <= 2 else 2, .42 if dry else .16)
    if fruit:
        shape.box((-.0165, -.0045, SOIL_TOP - .03), (-.0085, .0045, SOIL_TOP + height * 1.03), WOOD)
        for z in (.40, .78):
            shape.lathe([(.0135, -.002), (.0145, 0), (.0135, .002)], 8, lambda *_: TWINE, (-.004, 0, SOIL_TOP + height * z))
        # Fruit hangs clear of the leaves on every side, so the ripe plant reads from anywhere.
        for i, (angle, z, radius) in enumerate(((.5, .30, .027), (2.0, .40, .029), (3.6, .28, .028), (5.0, .44, .026), (1.2, .62, .023), (4.2, .66, .024))):
            out = Vector((math.cos(angle), math.sin(angle), 0))
            joint = Vector((0, 0, SOIL_TOP + height * (z + .13)))
            center = Vector((0, 0, SOIL_TOP + height * z)) + out * (.062 + radius * .6)
            top = center + Vector((0, 0, radius * 1.12))
            shape.tube([joint, joint.lerp(top, .6) + Vector((0, 0, .014)), top], [.0024, .002, .002], stem, 4)
            shape.tomato(center, radius, 0, i)
    return shape.build(name, .82, 50, True)


def build_plants():
    for suffix, dry in (("", False), ("Dry", True)):
        plant("Sprout" + suffix, dry, .055, 2, .062)
        plant("Young" + suffix, dry, .200, 7, .125)
        plant("Ripe" + suffix, dry, .400, 11, .165, True)


def build_tomatoes():
    """Three fruits on one cut stem, centred on the origin."""
    shape = Shape()
    vine = [Vector((-.074, .004, .030)), Vector((-.030, 0, .036)), Vector((.020, -.003, .035)), Vector((.062, 0, .029))]
    shape.tube(vine, [.0036, .0032, .0030, .0022], STEM, 6)
    for i, (x, y, radius) in enumerate(((-.036, .010, .032), (.012, -.013, .034), (.050, .012, .029))):
        shape.tomato(Vector((x, y, -.034 + radius * .84)), radius, 0, i * 2)
    shape.build("Tomatoes", .42, 50, True)


def build_seeds():
    """A folded paper packet lying face up: a printed tomato and a flap creased at the top."""
    shape = Shape()
    half_x, half_y = .038, .054
    columns, rows = 6, 8
    grid = {}
    for side in (1, -1):
        for i in range(columns + 1):
            for j in range(rows + 1):
                x, y = i / columns * 2 - 1, j / rows * 2 - 1
                # The seeds have slid to the bottom of the packet.
                bulge = (1 - x ** 4) * (1 - y ** 4) * (.0042 - .0022 * y)
                z = side * (.0006 + bulge)
                color = mix(PAPER, PAPER_DARK, .55 * max(abs(x), abs(y)) ** 6 + (.12 if (i + j) % 3 == 0 else 0))
                grid[side, i, j] = shape.add((x * half_x, y * half_y, z), color)
        for i in range(columns):
            for j in range(rows):
                face = [grid[side, i, j], grid[side, i + 1, j], grid[side, i + 1, j + 1], grid[side, i, j + 1]]
                shape.faces.append(face if side > 0 else face[::-1])
    border = [(i, 0) for i in range(columns)] + [(columns, j) for j in range(rows)] + \
             [(i, rows) for i in range(columns, 0, -1)] + [(0, j) for j in range(rows, 0, -1)]
    for a, b in zip(border, border[1:] + border[:1]):
        shape.faces.append([grid[1, *a], grid[-1, *a], grid[-1, *b], grid[1, *b]])
    shape.box((-half_x - .0004, .036, .0012), (half_x + .0004, half_y + .0006, .0042), PAPER_FLAP, .0009)

    def printed(x, y, lift):  # Ink follows the bulge of the paper.
        u, v = x / half_x, y / half_y
        return Vector((x, y, .0006 + (1 - u ** 4) * (1 - v ** 4) * (.0042 - .0022 * v) + lift))
    center = (0, .004)  # Clear of the thumb that pinches the bottom edge.
    rings = [[shape.add(printed(*center, .0007), RED)]]
    for r in (.012, .021):
        rings.append([shape.add(printed(center[0] + r * 1.08 * math.cos(a), center[1] + r * math.sin(a), .0007), mix(RED, RED_DARK, .5 if r > .02 else .1))
                      for a in (math.tau * k / 20 for k in range(20))])
    for k in range(20):
        n = (k + 1) % 20
        shape.faces.append([rings[0][0], rings[1][k], rings[1][n]])
        shape.faces.append([rings[1][k], rings[2][k], rings[2][n], rings[1][n]])
    for i in range(5):
        a = math.radians(90 + (i - 2) * 52)
        tip, side = (.015 * math.cos(a), .012 * math.sin(a)), (-math.sin(a) * .0032, math.cos(a) * .0032)
        base = (center[0], center[1] + .013)
        shape.faces.append([shape.add(printed(base[0] + dx, base[1] + dy, .0012), LEAF_TIP if i % 2 else LEAF)
                            for dx, dy in ((-tip[0] * .15, -tip[1] * .15), (tip[0] * .5 - side[0], tip[1] * .5 - side[1]), tip, (tip[0] * .5 + side[0], tip[1] * .5 + side[1]))])
    shape.build("Packet", .9, 45, True)


# ---- Inventory icons

def render_icon(path, pose, scale):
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
    objects = [obj for obj in scene.objects if obj.type == "MESH"]
    corners = [pose @ obj.matrix_world @ Vector(corner) for obj in objects for corner in obj.bound_box]
    low = [min(c[k] for c in corners) for k in range(3)]
    high = [max(c[k] for c in corners) for k in range(3)]
    size = max(high[0] - low[0], high[2] - low[2])
    # Light every prop at the same apparent size.
    pose = Matrix.Scale(1 / size, 4) @ Matrix.Translation([-(a + b) / 2 for a, b in zip(low, high)]) @ pose
    for obj in objects:
        obj.matrix_world = pose @ obj.matrix_world
    bpy.ops.object.camera_add(location=(0, -4, 0), rotation=(math.radians(90), 0, 0))
    camera = bpy.context.object
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = scale
    scene.camera = camera
    for position, power, extent in [((-2, -2.6, 3), 170, 1.5), ((2.6, -2.2, .4), 50, 1.8), ((.4, 2.2, 3), 150, 2.2)]:
        bpy.ops.object.light_add(type="AREA", location=position)
        light = bpy.context.object
        light.rotation_euler = (-Vector(position)).to_track_quat("-Z", "Y").to_euler()
        light.data.energy = power
        light.data.size = extent
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.render.render(write_still=True)


def turned(x, z, y=0):
    return Matrix.Rotation(math.radians(y), 4, "Y") @ Matrix.Rotation(math.radians(x), 4, "X") @ Matrix.Rotation(math.radians(z), 4, "Z")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", type=Path, default=MODELS)
    parser.add_argument("--icons", type=Path, default=ICONS)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    (ROOT / args.models).mkdir(parents=True, exist_ok=True)
    for name, build, pose in (("plant_pot", build_pot, turned(28, 20)), ("tomato_plant", build_plants, None),
                              ("tomatoes", build_tomatoes, turned(32, 18)), ("tomato_seeds", build_seeds, turned(78, 0, -14))):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        build()
        bpy.ops.export_scene.gltf(filepath=str(ROOT / args.models / (name + ".glb")), export_format="GLB", export_animations=False)
        if pose is not None:
            render_icon(ROOT / args.icons / (name + ".png"), pose, 1.12)


if __name__ == "__main__":
    main()
