"""Run from the project root with Blender --background --factory-startup --python."""
import math
from pathlib import Path
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
scene = bpy.context.scene
bpy.ops.object.select_all(action='SELECT')
bpy.ops.object.delete(use_global=False)
materials = []
for name, color, sheen in [
    ("Blackened steel", (.043,.044,.048), .52),
    ("Burnished rim", (.23,.19,.146), .78),
    ("Iron", (.106,.102,.10), .65),
    ("Soot", (.018,.016,.015), .15),
    ("Heat stain", (.092,.052,.031), .38),
]:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Metallic"].default_value = sheen
    shader.inputs["Roughness"].default_value = .48
    materials.append(mat)


def surface(name, rings, bands, closed=False):
    n = len(rings[0])
    faces = []
    for i in range(len(rings)-1):
        for j in range(n):
            a, b = i*n+j, i*n+(j+1)%n
            faces.append((a,b,b+n,a+n))
    if closed:
        faces.extend([list(reversed(range(n))), list(range(n*(len(rings)-1), n*len(rings)))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([v for ring in rings for v in ring], [], faces)
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    for m in materials:
        mesh.materials.append(m)
    for face in mesh.polygons:
        face.material_index = bands[min(face.index//n, len(bands)-1)]
    return obj


def vessel(name, profile, bands, x=0, n=32):
    rings = [[(x+r*math.cos(a*math.tau/n),r*math.sin(a*math.tau/n),z)
              for a in range(n)] for r,z in profile]
    surface(name,rings,bands,True)


def strap(name, path, width, thickness, material):
    # The band follows a path in the XZ plane, with a bevel on each corner.
    w, h = width/2, thickness/2
    section = [(w*.8,-h),(w,-h*.65),(w,h*.65),(w*.8,h),
               (-w*.8,h),(-w,h*.65),(-w,-h*.65),(-w*.8,-h)]
    rings = []
    for i,(x,z) in enumerate(path):
        d = (Vector(path[min(i+1,len(path)-1)])-Vector(path[max(i-1,0)])).normalized()
        rings.append([(x-d.y*t,y,z+d.x*t) for y,t in section])
    surface(name,rings,[material],True)


def finish(slug, scale, eye):
    bpy.ops.object.select_all(action='DESELECT')
    for obj in scene.objects:
        if obj.type == 'MESH':
            obj.select_set(True)
            bpy.context.view_layer.objects.active = obj
    bpy.ops.object.join()
    bpy.context.object.name = slug
    bpy.ops.export_scene.gltf(filepath=str(ROOT/f"assets/models/scavenge_loot/{slug}.glb"),
                              use_selection=True, export_texcoords=False, export_normals=True)
    camera = scene.camera
    camera.location = eye
    camera.rotation_euler = (-Vector(eye)).to_track_quat('-Z','Y').to_euler()
    camera.data.ortho_scale = scale
    for target, size in [(ROOT/f"assets/inventory/loot_{slug}.png", 256),
                         (ROOT/f".godot/{slug}.png", 640)]:
        scene.render.resolution_x = scene.render.resolution_y = size
        scene.render.filepath = str(target)
        bpy.ops.render.render(write_still=True)
    bpy.ops.object.delete(use_global=False)


scene.render.engine = 'CYCLES'
scene.cycles.samples = 12
scene.render.film_transparent = True
scene.render.resolution_percentage = 100
scene.render.image_settings.color_mode = 'RGBA'
scene.world.color = (.55,.55,.55)
bpy.ops.object.camera_add()
scene.camera = bpy.context.object
scene.camera.data.type = 'ORTHO'
for location, energy in [((-1,-1,2),110),((1,.8,1),90),((.4,-1,.15),18)]:
    bpy.ops.object.light_add(type='AREA', location=location)
    light = bpy.context.object
    light.rotation_euler = (-Vector(location)).to_track_quat('-Z','Y').to_euler()
    light.data.energy = energy
    light.data.shape = 'DISK'
    light.data.size = 1.2

vessel("Mess pot",[(.124,-.12),(.145,-.118),(.154,-.109),(.157,-.089),
    (.164,.086),(.165,.099),(.175,.105),(.176,.113),(.173,.119),
    (.164,.12),(.159,.114),(.157,.099),(.145,-.095),(.135,-.106)],
    [3,4,0,0,2,0,2,1,1,2,0,2,0,0])
for s in [-1,1]:
    strap("Ear",[(s*x,z) for x,z in [(.159,.078),(.211,.078),(.222,.068),
        (.222,.019),(.213,.009),(.159,.009)]],.031,.014,0)
    for z in [.078,.009]:
        strap("Mount",[(s*.159,z),(s*.174,z)],.047,.026,2)
finish("field_pot",.51,(.4,-1,.68))

vessel("Bowl",[(.022,-.036),(.037,-.032),(.05,-.021),(.06,-.004),
    (.065,.016),(.065,.022),(.061,.022),(.055,-.002),(.047,-.016),
    (.035,-.026),(.021,-.03)], [3,0,0,2,2,1,2,2,2,2,2],-.143,24)
strap("Stem",[(-.091,.004),(-.077,.018),(-.056,.021),(.079,.026),(.17,.031),
    (.187,.027),(.196,.013),(.196,-.013),(.19,-.026),(.174,-.027)],.028,.009,2)
strap("Grip",[(.014,.024),(.027,.025),(.155,.031),(.168,.031)],.038,.019,0)
finish("field_ladle",.407,(-.65,-.65,1.4))
