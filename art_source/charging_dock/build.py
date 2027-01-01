"""Build the charging dock and its inventory icon."""

import argparse
import importlib.util
import math
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector


ROOT = Path(__file__).resolve().parents[2]
MODELS = ROOT / "assets/models/charging_dock"
ICONS = ROOT / "assets/inventory"

# The plant pot's build owns the painted material and the icon studio.
spec = importlib.util.spec_from_file_location("plant_pot_build", ROOT / "art_source/plant_pot/build.py")
studio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(studio)

# Metres, Blender axes (Z up, front at -Y). sRGB colours.
STEEL, WORN, GRIME = (.37, .41, .40), (.54, .57, .55), (.21, .22, .20)
RUBBER, RIB, DARK = (.10, .105, .11), (.145, .15, .155), (.07, .07, .075)
COPPER = (.60, .40, .25)
AMBER = (.40, .22, .08)  # Unlit glass; the game adds the glow.
TRAY_X = .035
MAT_TOP = .033


class Part:
    """Solids painted by face, merged into one object."""

    def __init__(self):
        self.mesh = bmesh.new()
        self.paint = self.mesh.loops.layers.float_color.new("Paint")

    def _finish(self, verts, color, edge):
        for face in {face for vert in verts for face in vert.link_faces}:
            bevelled = max(abs(c) for c in face.normal) < .95
            for loop in face.loops:
                tone = edge if edge and bevelled else color
                low = max(0.0, 1 - loop.vert.co.z / .03) * .45 if edge else 0
                loop[self.paint] = studio.linear(studio.mix(tone, GRIME, low))

    def box(self, center, size, color, bevel=0.0, edge=None):
        made = bmesh.ops.create_cube(self.mesh, size=1, matrix=Matrix.Translation(center) @ Matrix.Diagonal((*size, 1)))
        verts = made["verts"]
        if bevel:
            edges = list({e for v in verts for e in v.link_edges})
            result = bmesh.ops.bevel(self.mesh, geom=edges, offset=bevel, segments=2, profile=.5, affect="EDGES")
            verts = list({v for f in result["faces"] for v in f.verts})
        self.mesh.normal_update()
        self._finish(verts, color, edge)

    def drum(self, center, radius, height, color, top=None, sides=20):
        made = bmesh.ops.create_cone(self.mesh, cap_ends=True, segments=sides, radius1=radius, radius2=top or radius,
                                     depth=height, matrix=Matrix.Translation(center))
        self.mesh.normal_update()
        self._finish(made["verts"], color, None)

    def build(self, name, roughness, metallic=0.0):
        data = bpy.data.meshes.new(name)
        self.mesh.to_mesh(data)
        self.mesh.free()
        for face in data.polygons:
            face.use_smooth = True
        data.set_sharp_from_angle(angle=math.radians(35))
        material = studio.painted(name, roughness, False)
        shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        shader.inputs["Metallic"].default_value = metallic
        data.materials.append(material)
        obj = bpy.data.objects.new(name, data)
        bpy.context.collection.objects.link(obj)
        return obj


def build_dock():
    housing = Part()
    housing.box((TRAY_X, 0, .0145), (.276, .145, .025), STEEL)
    for y in (-.0705, .0705):
        housing.box((TRAY_X, y, .0235), (.280, .009, .047), STEEL, .003, WORN)
    housing.box((.1705, 0, .0235), (.009, .150, .047), STEEL, .003, WORN)
    housing.box((-.140, 0, .038), (.070, .150, .076), STEEL, .006, WORN)
    housing.build("Housing", .62, .25)

    fittings = Part()
    fittings.box((TRAY_X - .003, 0, .030), (.262, .130, .006), RUBBER, .0015)
    contacts = (-.030, .094)
    for i in range(12):
        x = -.083 + i * .021
        if min(abs(x - c) for c in contacts) > .012:
            fittings.box((x, 0, MAT_TOP + .001), (.006, .122, .003), RIB, .0008)
    for i in range(5):  # Cooling slots in the supply's front.
        fittings.box((-.140, -.0752, .022 + i * .0085), (.044, .0016, .0036), DARK)
    fittings.drum((-.140, -.034, .0775), .0125, .005, DARK)  # Lamp bezel.
    fittings.drum((-.140, .034, .0800), .0130, .010, DARK, .0115, 12)  # Fuse cap.
    fittings.drum((-.140, .034, .0855), .0060, .002, RIB, None, 12)
    fittings.build("Fittings", .85)

    metal = Part()
    for x in contacts:
        metal.box((x, 0, MAT_TOP + .0014), (.013, .124, .0040), COPPER, .0012)
        for y in (-.056, .056):
            metal.drum((x, y, MAT_TOP + .0036), .0036, .0016, STEEL, None, 10)
    for x in (-.166, -.114):
        for y in (-.066, .066):
            metal.drum((x, y, .0765), .0036, .0020, WORN, None, 10)
    metal.build("Contacts", .38, .8)

    cord = studio.Shape()
    cord.tube([(-.140, .070, .030), (-.140, .083, .030), (-.136, .088, .020), (-.126, .087, .009), (-.100, .083, .006),
               (-.040, .079, .006), (-.020, .070, .007)], [.0062, .0055, .0042, .0042, .0042, .0042, .0042], RUBBER, 8)
    cord.build("Cord", .8)

    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=.0085, location=(-.140, -.034, .0795))
    lamp = bpy.context.object
    lamp.name = lamp.data.name = "Lamp"
    lamp.scale.z = .75
    bpy.ops.object.transform_apply(location=False, scale=True)
    bpy.ops.object.shade_smooth()
    lens = bpy.data.materials.new("Lamp")
    if not lens.node_tree:
        lens.use_nodes = True
    shader = next(n for n in lens.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = studio.linear(AMBER)
    shader.inputs["Roughness"].default_value = .25
    lamp.data.materials.append(lens)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", type=Path, default=MODELS)
    parser.add_argument("--icons", type=Path, default=ICONS)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    (ROOT / args.models).mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    build_dock()
    bpy.ops.export_scene.gltf(filepath=str(ROOT / args.models / "charging_dock.glb"), export_format="GLB", export_animations=False)
    studio.render_icon(ROOT / args.icons / "charging_dock.png", studio.turned(38, 24), 1.12)


if __name__ == "__main__":
    main()
