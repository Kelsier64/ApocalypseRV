"""Build the WAYFARER service wheel and the right-hand wheel housing in Blender."""
from math import atan2, cos, pi, radians, sin, tau
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector, noise

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

OUT = ROOT / "assets/models/rv_wheels"
OUT.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, color, metal, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = roughness
    return mat


rubber = finish("Graphite sidewall", (.037, .042, .043), 0, .83)
tread = finish("Road scrub", (.049, .053, .052), 0, .92)
steel = finish("Bead blasted pewter", (.33, .325, .289), .56, .50)
lip = finish("Worn rolled edge", (.42, .425, .389), .67, .42)
iron = finish("Phosphate hardware", (.087, .096, .094), .66, .51)
liner = finish("Underbody coating", (.040, .049, .048), .12, .91)
paint = finish("Oxidized green enamel", (.066, .137, .117), .32, .70)


class Skin:
    """Indexed patches. Weld coincident sector boundaries before shading/export."""

    def __init__(self):
        self.points = []
        self.faces = []
        self.finishes = []
        self.materials = []

    def loop(self, points):
        start = len(self.points)
        self.points.extend(points)
        return list(range(start, len(self.points)))

    def face(self, indices, mat):
        if mat not in self.materials:
            self.materials.append(mat)
        self.faces.append(indices)
        self.finishes.append(self.materials.index(mat))

    def bridge(self, first, second, mat, wrap=True):
        for i in range(len(first) if wrap else len(first) - 1):
            j = (i + 1) % len(first)
            self.face([first[i], first[j], second[j], second[i]], mat)

    def bake(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.points, [], self.faces)
        for mat in self.materials:
            mesh.materials.append(mat)
        for poly, material in zip(mesh.polygons, self.finishes):
            poly.material_index = material
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.00001)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        uv = mesh.uv_layers.new(name="Box projection")
        patina = mesh.color_attributes.new(name="Wear", type="FLOAT_COLOR", domain="POINT")
        for v in mesh.vertices:
            grain = noise.noise_vector(v.co * 49)[0]
            stain = noise.noise_vector(v.co * 11)[1]
            grey = max(.63, min(1, .87 + .10 * grain + .16 * stain))
            patina.data[v.index].color = (grey, grey * .99, grey * .976, 1)
        for face in mesh.polygons:
            face.use_smooth = True
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for i in face.loop_indices:
                point = mesh.vertices[mesh.loops[i].vertex_index].co
                uv.data[i].uv = (point[(axis + 1) % 3], point[(axis + 2) % 3])
        mesh.set_sharp_from_angle(angle=radians(39))
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def polar(x, radius, angle):
    return (x, radius * cos(angle), radius * sin(angle))


def turned(skin, profile, mat, segments=48, center=(0, 0), closed=True):
    rings = []
    for x, radius in profile:
        rings.append(skin.loop([(x, center[0] + radius*cos(t*tau/segments),
                                 center[1] + radius*sin(t*tau/segments)) for t in range(segments)]))
    for a, b in zip(rings, rings[1:]):
        skin.bridge(a, b, mat)
    if closed:
        skin.bridge(rings[-1], rings[0], mat)
    else:
        skin.face(rings[0], mat)
        skin.face(rings[-1], mat)


def tire(skin):
    # The bead seats under the rolled lip. The shoulder steps down from the tread.
    profile = [(.145, .273), (.170, .273), (.178, .291), (.184, .303),
               (.187, .305), (.187, .308), (.184, .310), (.186, .313),
               (.197, .355), (.198, .366), (.200, .369), (.198, .373),
               (.200, .383), (.195, .409), (.188, .434),
               (.177, .453), (.161, .470), (.138, .480), (.104, .484), (0, .486)]
    turned(skin, profile + [(-x, r) for x, r in reversed(profile[:-1])], rubber)
    # Four staggered rows of chamfered blocks. Outer rows wrap down the shoulder.
    for row, (left, right) in enumerate([(-.171, -.088), (-.080, -.005),
                                          (.005, .080), (.088, .171)]):
        for pitch in range(32):
            angle = tau / 32 * (pitch + (0, .39, .12, .58)[row])
            footprint = [(-1,-.63), (-.68,-1), (.70,-1), (1,-.68),
                         (1,.66), (.65,1), (-.66,1), (-1,.66)]
            rings = []
            for inset, height in [(1, -.017), (1, -.003), (.91, 0)]:
                points = []
                for u, v in footprint:
                    x = (left+right)/2 + u*(right-left)/2*inset
                    radius = .500 - .022 * (abs(x)/.171)**4 + height
                    skew = u * (.023 if row in (0, 2) else -.023)
                    points.append(polar(x, radius, angle + skew + v*.074*inset))
                rings.append(skin.loop(points))
            skin.face(rings[0], rubber)
            skin.bridge(rings[0], rings[1], rubber)
            skin.bridge(rings[1], rings[2], tread)
            skin.face(rings[2], tread)
            if row in (0, 3):
                # Extend each outside block down the shoulder. The foot tapers into
                # the sidewall and the upper end keys underneath the tread block.
                side = -1 if row == 0 else 1
                shoulder = []
                for x, r, sweep, half_width in [
                    (.162, .474, 0, .061), (.180, .456, .012, .055),
                    (.192, .429, .028, .045), (.196, .414, .043, .027)
                ]:
                    a = angle - .017 + side*sweep
                    shoulder.append(skin.loop([
                        polar(side*(x-.004), r, a-half_width),
                        polar(side*(x+.004), r, a-half_width*.87),
                        polar(side*(x+.004), r, a+half_width*.87),
                        polar(side*(x-.004), r, a+half_width)]))
                skin.face(shoulder[0], rubber)
                for a,b in zip(shoulder, shoulder[1:]):
                    skin.bridge(a,b,rubber)
                skin.face(shoulder[-1], rubber)


def pressed_disc(skin):
    # Each 45-degree sector spans one real drawn vent; neighbouring patches weld.
    # The outer and inner circles meet the barrel and the mounting pad respectively.
    outer = [(i/4, -1) for i in range(-4, 4)] + [(1, j/2) for j in range(-2, 2)]
    outer += [(i/4, 1) for i in range(4, -4, -1)] + [(-1, j/2) for j in range(2, -2, -1)]
    for sector in range(8):
        def point(u, v, back=0, draw=0):
            radius = .192 + .066*v
            depth = -.149 + .060*(1-v*v) + back + draw
            return polar(depth, radius, (sector + u*.5)*tau/8)

        def opening(u, v, scale, back, draw):
            a = atan2(v, u)
            return point(.61*cos(a)*scale, .58*sin(a)*scale, back, draw)

        front = skin.loop([point(u, v) for u, v in outer])
        rear = skin.loop([point(u, v, .009) for u, v in outer])
        flared = skin.loop([opening(u,v,1.17,0,0) for u,v in outer])
        throat = skin.loop([opening(u,v,1,0,.009) for u,v in outer])
        back = skin.loop([opening(u,v,1,.009,.009) for u,v in outer])
        skin.bridge(front, flared, steel)
        skin.bridge(flared, throat, steel)
        skin.bridge(throat, back, iron)
        skin.bridge(back, rear, steel)
        # Sector sides are shared. Only the inner and outer circumferences need walls.
        for start in (0, 12):
            for i in range(start, start+8):
                skin.face([front[i], front[i+1], rear[i+1], rear[i]], steel)


def wheel():
    skin = Skin()
    tire(skin)
    barrel = [(-.173,.279), (-.173,.268), (-.165,.261), (-.149,.256),
              (-.104,.249), (-.075,.239), (.082,.239), (.108,.249),
              (.155,.257), (.168,.262), (.175,.270), (.175,.279),
              (.163,.284), (.151,.275), (-.151,.275), (-.163,.284)]
    turned(skin, barrel, steel)
    for side in (-1, 1):
        turned(skin, [(side*x,r) for x,r in [(.167,.267),(.178,.269),
               (.181,.274),(.178,.280),(.171,.282),(.166,.278)]], lip)
    pressed_disc(skin)
    turned(skin, [(-.148,.130),(-.153,.123),(-.153,.071),
                  (-.142,.061),(-.133,.062),(-.138,.130)], steel)
    turned(skin, [(-.140,.064),(-.157,.073),(-.174,.069),(-.186,.058),
                  (-.190,.050)], iron, 32, closed=False)
    for i in range(8):
        a = (i+.5)*tau/8
        center = (.100*cos(a), .100*sin(a))
        turned(skin, [(-.151,.018),(-.158,.018),(-.160,.016),(-.160,.010),
                      (-.151,.010)], iron, 16, center)
        turned(skin, [(-.157,.012),(-.160,.015),(-.175,.015),(-.179,.011)],
               lip, 6, center, closed=False)
    # A capped rubber valve sits against the outer shoulder of the dish.
    center = (.246*cos(.34), .246*sin(.34))
    turned(skin, [(-.139,.008),(-.156,.009),(-.168,.005),(-.174,.005)],
           rubber, 10, center, closed=False)
    return skin.bake("Service wheel")


def housing():
    skin = Skin()
    # Local X points outboard, Z is up. The inner return spans the tire shoulder.
    # The stamped skirt is bounded by the adjacent 1.8 m wide opening and deck.
    # Start at the sill's lower edge, 45 mm above the axle datum.
    angles = sorted([.055, pi-.055, atan2(.888, .9), pi-atan2(.888, .9)] +
                    [i*pi/48 for i in range(1,48)])
    outline = [( .155,.805), (.204,.807), (.218,.819), (.218,.839),
               (.211,.85), (.184,.865), (.173,.872)]
    rails = [skin.loop([polar(x,r,a) for a in angles]) for x,r in outline]
    for i in range(len(rails)-1):
        skin.bridge(rails[i], rails[i+1], liner if i < 3 else paint, False)
    def panel_edge(x):
        return skin.loop([polar(x, min(.90/max(abs(cos(a)),.0001),
                                       .888/max(sin(a),.0001)), a) for a in angles])
    face, back = panel_edge(.173), panel_edge(.135)
    returns = skin.loop([polar(-.262,.822,a) for a in angles])
    underside = skin.loop([polar(-.262,.805,a) for a in angles])
    rails += [face, back, returns, underside]
    for a,b,mat in [(rails[6],face,paint),(face,back,paint),(back,returns,liner),
                    (returns,underside,liner),(underside,rails[0],liner)]:
        skin.bridge(a,b,mat,False)
    for index in (0,-1):
        skin.face([rail[index] for rail in rails], liner)
    for angle in (13, 39, 67, 90, 113, 141, 167):
        a = radians(angle)
        center = (.857*cos(a), .857*sin(a))
        turned(skin, [(.188,.010),(.204,.011),(.209,.008)],
               iron, 6, center, closed=False)
    # Flatten the crown slightly: the underside of the full-width deck is
    # 0.80 m above the axle, and must stay behind the visible wheel-well liner.
    skin.points = [(x, y, z*.965) for x, y, z in skin.points]
    return skin.bake("Rolled wheel housing")


def export(obj, filename, size, ground, budget):
    bpy.context.view_layer.update()
    report = audit([obj], size=size, ground=ground, budget=budget)
    print(filename, report["size"], report["triangles"], report["issues"], flush=True)
    assert not report["issues"], report["issues"]
    assert report["objects"][0]["boundary_edges"] == 0
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=str(OUT / filename), use_selection=True,
                              export_vertex_color="ACTIVE", export_all_vertex_colors=True,
                              export_materials="EXPORT", export_yup=True)


export(wheel(), "wheel.glb", (.4, 1, 1), -.5, 18500)
export(housing(), "wheel_arch.glb", (.480, 1.80, .814), .043, 2200)
