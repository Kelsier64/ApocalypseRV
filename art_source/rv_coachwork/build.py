"""Build panel-mounted WAYFARER trim in metres. Each part lies face up on its mounting plane."""
from math import atan2, cos, hypot, pi, sin, sqrt, tau
from pathlib import Path
import sys

import bpy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

OUT = ROOT / "assets/models/rv_coachwork"
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, rgb, metal, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = roughness
    return mat


seal = finish("Graphite seal", (.018, .023, .022), .05, .88)
alloy = finish("Dull aluminium", (.26, .29, .265), .52, .55)
satin = finish("Folded steel", (.105, .126, .12), .48, .66)
enamel = finish("Faded spruce enamel", (.045, .10, .083), .28, .72)
optics = finish("Silvered lens", (.55, .58, .51), .26, .26)
flint = finish("Prismatic glass", (.72, .73, .62), .18, .27)
amber = finish("Amber lens", (.49, .155, .025), .15, .35)


def rounded(w, h, r, steps=4):
    points = []
    for k, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for j in range(steps + 1):
            a = (k + j / steps) * pi / 2
            points.append((sx * (w / 2 - r) + r * cos(a),
                           sy * (h / 2 - r) + r * sin(a)))
    return points


class Pressing:
    """Closed solids and open-centred rings, batched into one mesh per assembly."""

    def __init__(self):
        self.points = []
        self.faces = []
        self.indices = []
        self.materials = []

    def face(self, vertices, mat):
        if mat not in self.materials:
            self.materials.append(mat)
        self.faces.append(vertices)
        self.indices.append(self.materials.index(mat))

    def form(self, x, y, sections, *, hollow=False, angle=0):
        # Each section finish coats the span from this contour to the next.
        rings = []
        for contour, depth, mat in sections:
            ring = []
            for u, v in contour:
                ring.append(len(self.points))
                self.points.append((x + u*cos(angle) - v*sin(angle),
                                    y + u*sin(angle) + v*cos(angle), depth))
            rings.append(ring)
        for i in range(len(rings) if hollow else len(rings) - 1):
            a, b = rings[i], rings[(i + 1) % len(rings)]
            for j in range(len(a)):
                k = (j + 1) % len(a)
                self.face([a[j], a[k], b[k], b[j]], sections[i][2])
        if not hollow:
            self.face(rings[0][::-1], sections[0][2])
            self.face(rings[-1], sections[-1][2])

    def rect(self, x, y, sections, **kwargs):
        self.form(x, y, [(rounded(w, h, r), d, m) for w,h,r,d,m in sections], **kwargs)

    def turned(self, x, y, sections, segments=32):
        points = [(cos(i*tau/segments), sin(i*tau/segments)) for i in range(segments)]
        self.form(x, y, [([(u*r, v*r) for u,v in points], d, m) for r,d,m in sections])

    def export(self, name, size, budget, ground=0):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.points, [], self.faces)
        for mat in self.materials:
            mesh.materials.append(mat)
        mesh.update()
        uv = mesh.uv_layers.new(name="Planar UV")
        for face, index in zip(mesh.polygons, self.indices):
            face.material_index = index
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for loop in face.loop_indices:
                p = mesh.vertices[mesh.loops[loop].vertex_index].co
                uv.data[loop].uv = (p[(axis + 1) % 3], p[(axis + 2) % 3])
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        bpy.context.view_layer.update()
        report = audit([obj], size=size, budget=budget, ground=ground)
        assert not report["issues"], report["issues"]
        assert report["objects"][0]["boundary_edges"] == 0
        print(f'{name}: {report["triangles"]} triangles, bounds {report["size"]}', flush=True)
        # Stand it upright. The exported front faces Godot +Z.
        obj.rotation_euler.x = pi / 2
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), use_selection=True)


def sealed_beam(p, x, y):
    p.turned(x, y, [(.103, .030, seal), (.104, .060, alloy), (.097, .073, alloy),
                    (.090, .074, seal), (.087, .065, optics), (.078, .076, optics),
                    (.055, .080, optics), (.023, .082, flint)])
    for i in (-3, -2, -1, 0, 1, 2, 3):
        dx = i * .021
        length = 2 * sqrt(.078**2 - dx**2)
        p.rect(x + dx, y, [(.009, length, .003, .070, optics),
                            (.004, length*.90, .0015, .083, flint)])


def front_mask():
    p = Pressing()
    p.rect(0, 0, [(3.47, .485, .108, 0, seal), (3.48, .49, .105, .018, alloy),
                  (3.46, .472, .099, .025, satin), (3.425, .437, .087, .038, satin)])
    # The dark recess, raised bezel and folded blades have separate depth planes.
    p.rect(0, 0, [(1.90, .425, .073, .032, seal), (1.88, .417, .068, .054, alloy),
                  (1.846, .385, .055, .060, alloy), (1.803, .346, .045, .043, seal)])
    for x in (-.65, -.32, 0, .32, .65):
        p.rect(x, 0, [(.022, .343, .006, .042, seal), (.017, .342, .004, .060, satin)])
    for i in range(-2, 3):
        y = i * .064
        width = 1.775 - .055 * abs(i) / 2
        p.rect(0, y, [(width, .047, .020, .054, satin),
                      (width-.036, .032, .013, .076, alloy),
                      (width-.066, .014, .006, .083, satin)])
    for side in (-1, 1):
        x = side * 1.335
        p.rect(x, .012, [(.686, .362, .074, .032, seal),
                          (.659, .339, .065, .050, seal)])
        for offset in (-.130, .130):
            sealed_beam(p, x + offset, .052)
        p.rect(x, -.109, [(.385, .056, .015, .045, satin),
                         (.377, .048, .012, .056, amber),
                         (.352, .032, .009, .070, amber)])
        for dx in (-.296, .296):
            p.turned(x+dx, .02, [(.012, .048, seal), (.010, .055, alloy)], 6)
    p.export("front_mask", (3.48, .49, .083), 8500)


def window_surround():
    p = Pressing()
    # Rear lip bears on the original pane. The outer flange laps the painted aperture.
    p.rect(0, 0, [(1.79, .717, .069, 0, seal), (1.79, .717, .069, .070, seal),
                  (1.849, .742, .081, .081, seal), (1.853, .746, .082, .091, satin),
                  (1.839, .732, .078, .098, alloy), (1.821, .714, .073, .098, alloy),
                  (1.803, .696, .068, .089, seal), (1.727, .617, .054, .040, seal),
                  (1.709, .599, .048, .018, seal), (1.709, .599, .048, 0, seal)],
           hollow=True)
    p.export("window_surround", (1.853, .746, .098), 850)


def skirt_cover():
    p = Pressing()
    p.rect(0, 0, [(1.35, .627, .051, 0, seal), (1.353, .629, .051, .015, seal),
                  (1.331, .607, .045, .022, satin), (1.311, .587, .042, .018, seal),
                  (1.293, .568, .039, .029, enamel), (1.252, .527, .028, .036, enamel)])
    for y in (-.124, -.047):
        p.rect(0, y, [(1.135, .055, .024, .034, enamel),
                      (1.075, .026, .011, .048, enamel)])
    p.rect(0, .167, [(.202, .092, .021, .034, satin), (.191, .081, .018, .043, alloy),
                      (.166, .059, .012, .043, seal), (.150, .048, .009, .039, seal)])
    p.rect(0, .175, [(.132, .034, .011, .039, satin), (.128, .031, .010, .052, alloy)])
    for x in (-.44, .44):
        p.rect(x, -.278, [(.128, .044, .011, .015, satin), (.114, .032, .008, .044, satin)])
    p.export("skirt_cover", (1.353, .629, .052), 1650)


def wiper():
    p = Pressing()
    p.turned(0, 0, [(.036, 0, seal), (.041, .025, seal), (.026, .042, satin),
                     (.021, .049, alloy)], 12)
    # Eye to blade carrier. Mount origin is on the exterior face of the sill.
    def link(a, b, width, base, top, mat):
        dx, dy = b[0]-a[0], b[1]-a[1]
        length = hypot(dx, dy) + width / 2
        p.rect((a[0]+b[0])/2, (a[1]+b[1])/2,
               [(length, width, width*.42, base, mat),
                (length-.004, width-.004, (width-.004)*.42, top, mat)],
               angle=atan2(dy, dx))
    link((0, 0), (.49, .109), .033, .031, .047, satin)
    link((.49, .109), (.56, .125), .043, .005, .044, seal)
    link((.21, .064), (.91, .187), .027, -.106, -.074, seal)
    link((.30, .081), (.82, .172), .021, -.076, .008, satin)
    # The rubber blade sits on the recessed glass, 105 mm behind the sill face.
    p.export("parked_wiper", (.964, .24, .155), 1000, ground=-.106)


front_mask()
window_surround()
skirt_cover()
wiper()
