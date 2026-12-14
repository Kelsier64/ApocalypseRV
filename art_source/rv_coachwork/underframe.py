"""Rebuild the ladder frame, service well and hinged ventilator in vehicle coordinates."""
from math import cos, sin, tau

from mathutils import Vector
from pathlib import Path
import sys

import bmesh
import bpy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

OUT = ROOT / "assets/models/rv_coachwork"
bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, rgb, metal, roughness):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = roughness
    return mat


iron = finish("Graphite frame", (.075, .089, .089), .48, .69)
zinc = finish("Galvanized steel", (.27, .32, .32), .55, .58)
green = finish("Service enamel", (.055, .145, .127), .27, .63)
rubber = finish("Graphite gasket", (.025, .031, .034), .01, .87)
ochre = finish("Latch enamel", (.72, .255, .058), .25, .56)


class Assembly:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.finishes = []

    def ring(self, vertices):
        start = len(self.vertices)
        # Godot +Y is up and its nose points to -Z.
        self.vertices.extend((x, -z, y) for x, y, z in vertices)
        return list(range(start, len(self.vertices)))

    def face(self, indices, mat):
        self.faces.append(indices)
        self.finishes.append(mat)

    def connect(self, a, b, mat):
        for i in range(len(a)):
            j = (i+1) % len(a)
            self.face([a[i], a[j], b[j], b[i]], mat)

    def prism(self, polygon, offset, mat):
        a = self.ring(polygon)
        b = self.ring([tuple(v+d for v, d in zip(p, offset)) for p in polygon])
        self.connect(a, b, mat)
        self.face(a[::-1], mat)
        self.face(b, mat)

    def box(self, x0, x1, y0, y1, z0, z1, mat):
        self.prism([(x0,y0,z0),(x1,y0,z0),(x1,y1,z0),(x0,y1,z0)], (0,0,z1-z0), mat)

    def tube(self, start, end, radius, mat, sides=16):
        axis = (Vector(end) - Vector(start)).normalized()
        tangent = axis.cross(Vector((0,1,0))).normalized()
        normal = axis.cross(tangent)
        ring = [Vector(start) + radius*(tangent*cos(i*tau/sides) + normal*sin(i*tau/sides))
                for i in range(sides)]
        self.prism(ring, Vector(end)-Vector(start), mat)

    def bolt_x(self, x, y, z, side):
        self.prism([(x,y+.032*cos(i*tau/6),z+.032*sin(i*tau/6)) for i in range(6)],
                   (side*.017,0,0), zinc)

    def export(self, name, ground, size):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        for mat in dict.fromkeys(self.finishes):
            mesh.materials.append(mat)
        for face, mat in zip(mesh.polygons, self.finishes):
            face.material_index = mesh.materials.find(mat.name)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        uv = mesh.uv_layers.new(name="Plate UV")
        for face in mesh.polygons:
            axis = max(range(3), key=lambda n: abs(face.normal[n]))
            for idx in face.loop_indices:
                co = mesh.vertices[mesh.loops[idx].vertex_index].co
                uv.data[idx].uv = (co[(axis+1)%3], co[(axis+2)%3])
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = obj
        obj.select_set(True)
        bevel = obj.modifiers.new("Fold radii", "BEVEL")
        bevel.width = .005
        bevel.segments = 2
        bpy.ops.object.modifier_apply(modifier=bevel.name)
        report = audit([obj], size=size, budget=24000, ground=ground)
        assert not report["issues"], report["issues"]
        assert not report["objects"][0]["boundary_edges"]
        print(name, report["triangles"], report["size"], flush=True)
        bpy.ops.export_scene.gltf(filepath=str(OUT / (name + ".glb")), use_selection=True)


def spring_pack(a, side, axle):
    # Two nested leaves meet the axle saddle at their low point. The hangers
    # extend out from the rail web so the spring can run beside the channel.
    for dz in (-.72,.72):
        z = axle+dz
        a.box(*sorted((side*1.036,side*1.259)), -.237,-.023,z-.068,z+.068,iron)
        a.bolt_x(side*1.258,-.179,z,side)
    for length, offset in ((.73,0),(.50,-.021)):
        points = [(axle + length*i/6, -.303 + .124*(length*i/(6*.73))**2 + offset)
                  for i in range(-6,7)]
        profile = [(side*1.13,y,z) for z,y in points]
        profile += [(side*1.13,y-.021,z) for z,y in reversed(points)]
        a.prism(profile,(side*.104,0,0),iron)
    a.box(*sorted((side*1.113,side*1.252)), -.370,-.344,axle-.094,axle+.094,zinc)


def driveline(a):
    a.tube((-1.55,-.5,-3.75),(1.55,-.5,-3.75),.14,iron,24)
    for side in (-1,1):
        a.tube((side*.20,-.5,3),(side*1.55,-.5,3),.14,iron,24)
    # Differential between the two half-axles. The pinion points forward.
    rings = []
    for z,r in ((2.719,.093),(2.815,.175),(2.934,.218),(3.061,.235),
                (3.165,.202),(3.201,.158)):
        rings.append(a.ring([(r*1.14*cos(i*tau/16),-.5+r*sin(i*tau/16),z)
                             for i in range(16)]))
    for start,end in zip(rings,rings[1:]):
        a.connect(start,end,iron)
    a.face(rings[0][::-1],iron)
    a.face(rings[-1],zinc)
    for i in range(8):
        x = .15*cos((i+.5)*tau/8)
        y = -.5+.126*sin((i+.5)*tau/8)
        a.tube((x,y,3.200),(x,y,3.217),.016,iron,6)
    # The shaft clears the front beam axle from above and the crossmembers from below.
    a.tube((0,-.303,-5.052),(0,-.312,-4.78),.115,iron)
    a.tube((0,-.312,-4.785),(0,-.318,-4.65),.074,zinc)
    a.tube((0,-.318,-4.654),(0,-.297,-3.31),.048,iron)
    a.tube((0,-.297,-3.32),(0,-.30,-3.18),.065,zinc)
    for side in (-1,1):
        a.box(*sorted((side*.059,side*.080)),-.303,.30,-3.28,-3.20,iron)
    a.tube((0,-.30,-3.185),(0,-.481,2.578),.048,iron)
    a.tube((0,-.481,2.575),(0,-.50,2.727),.080,zinc)


def ladder_frame():
    a = Assembly()
    for s in (-1, 1):
        # Inward-facing C-rails. The web carries the crossmembers and tapered lateral brackets.
        channel = [(.84,.30),(1.04,.30),(1.04,-.42),(.84,-.42),
                   (.84,-.369),(.996,-.369),(.996,.254),(.84,.254)]
        # Kick up the bottom flange over each axle. The upper flange stays under the deck.
        stations = [(-5.87,0),(-4.39,0),(-4.05,.174),(-3.45,.174),(-3.11,0),
                    (2.36,0),(2.70,.174),(3.30,.174),(3.64,0),(5.80,0)]
        rings = [a.ring([(s*x,y + (lift if y < 0 else 0),z) for x,y in channel])
                 for z,lift in stations]
        for start, end in zip(rings,rings[1:]):
            a.connect(start,end,iron)
        a.face(rings[0][::-1],iron)
        a.face(rings[-1],iron)
        for axle in (-3.75,3.0):
            spring_pack(a,s,axle)
        for z in (-4.66,-2,0,2,5):
            a.prism([(s*x,y,z-.060) for x,y in [(1.037,-.202),(1.82,.072),
                     (1.82,.219),(1.037,.219)]], (0,0,.12), iron)
            a.box(*sorted((s*1.04,s*1.066)), -.237,.245,z-.135,z+.135,zinc)
            for dz in (-.092,.092):
                for y in (-.148,.16):
                    a.bolt_x(s*1.065,y,z+dz,s)
        # Fixed nose returns close the gaps between service jambs and corner skirts.
        wing = [(.777,-.18),(1.88,-.18),(1.963,-.09),(1.963,.254),
                (1.92,.299),(.777,.299)]
        a.prism([(s*x,y,-6.016) for x,y in wing], (0,0,.21), green)
        for y in (-.068,-.002):
            a.box(*sorted((s*.89,s*1.87)),y,y+.018,-6.035,-6.012,iron)
    for z in (-4.66,-2,0,2,5):
        # A folded crosspiece spans only the space between the two webs.
        section = [(-.08,-.215),(.08,-.215),(.08,-.180),(.021,-.180),
                   (.021,-.054),(.08,-.054),(.08,-.022),(-.08,-.022),
                   (-.08,-.054),(-.021,-.054),(-.021,-.180),(-.08,-.180)]
        a.prism([(-.998,y,z+dz) for dz,y in section], (1.996,0,0), zinc)
    driveline(a)
    a.export("ladder_frame", -.735, (3.926,11.835,1.035))


def service_well():
    a = Assembly()
    # Tray and enclosed rear bulkhead. Top of the fixed rails is local Y=-.256.
    a.box(-.741,.741,-.382,-.319,-.513,.474,iron)
    for s in (-1,1):
        a.prism([(s*.72,y,z) for y,z in [(-.347,-.49),(.212,-.49),
                 (.405,-.34),(.405,.465),(-.347,.465)]], (s*.031,0,0), zinc)
        # Welded ears tie the well to the inner face of each chassis rail.
        for z in (-.26,.29):
            a.prism([(s*x,y,z-.062) for x,y in [(.735,-.378),(.998,-.198),
                    (.998,-.105),(.735,-.255)]], (0,0,.124), iron)
        # Pressed vertical jamb supports the fixed ends of both hatch stays.
        a.box(*sorted((s*.709,s*.773)), -.38,.28,-.523,-.474,green)
        a.box(*sorted((s*.63,s*.725)), .10,.157,-.445,-.38,iron)
    a.box(-.722,.722,-.33,.405,.451,.482,iron)
    for z in (-.144,.144):
        a.box(-.72,.72,-.322,-.256,z-.082,z+.082,zinc)
        for x in (-.465,.465):
            a.prism([(x+.023*cos(i*tau/6),-.257,z+.023*sin(i*tau/6))
                     for i in range(6)], (0,.017,0), iron)
    # Stamped ribs stiffen the firewall and remain visible with the engine removed.
    for x in (-.54,-.32,0,.32,.54):
        a.prism([(x+dx,-.27,z) for dx,z in [(-.045,.452),(-.024,.428),
                 (.024,.428),(.045,.452)]], (0,.51,0), zinc)
    a.box(-.77,.77,-.401,-.372,-.525,-.482,green)
    a.box(-.771,.771,.272,.405,-.503,-.451,iron)
    a.export("engine_well", -.401, (1.996,1.007,.806))


def hatch():
    a = Assembly()

    def rim(width, height, cut, y, z):
        w, h = width/2, height/2
        outline = [(-w+cut,-h),(w-cut,-h),(w,-h+cut),(w,h-cut),
                   (w-cut,h),(-w+cut,h),(-w,h-cut),(-w,-h+cut)]
        return a.ring([(x,v+y,z) for x,v in outline])

    # Single return around an open vent; the six folded blades seat inside its throat.
    loops = [rim(1.46,.66,.043,0,.049),rim(1.46,.66,.043,0,-.017),
             rim(1.425,.627,.040,0,-.044),rim(1.166,.413,.025,.020,-.044),
             rim(1.14,.387,.018,.020,-.024),rim(1.14,.387,.018,.020,.049)]
    for i, mat in enumerate((rubber,green,green,zinc,iron,iron)):
        a.connect(loops[i],loops[(i+1)%len(loops)],mat)
    for i in range(6):
        y = -.140+i*.059
        fold = [(y-.017,-.047),(y+.012,-.041),(y+.031,.017),
                (y+.017,.019),(y+.002,-.023),(y-.017,-.030)]
        a.prism([(-.571,yy,z) for yy,z in fold], (1.142,0,0), zinc)
    for x in (-.117,.117):
        a.box(x-.018,x+.018,-.278,-.239,-.082,-.040,iron)
    a.box(-.138,.138,-.275,-.242,-.101,-.078,ochre)
    a.export("service_hatch", -.33, (1.46,.150,.66))


ladder_frame()
service_well()
hatch()
