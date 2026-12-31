"""Tailor the issued suit over the v020 body, preserving its bind and glove contacts."""
import os
import json
import struct
import sys
from math import cos, sin, pi, exp, floor
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.interpolate import poly_3d_calc

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".godot/dispatch"
MODELS = ROOT / "assets/models"
LIVE = MODELS / "player_test_v020/player_export_test_v020.glb"
DONOR = MODELS / "player_dismemberment/player_dismemberment.glb"
GRAY = "--gray" in sys.argv
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

# All distances in metres. Blender Z up, -Y forward, left hand at positive X.
def clamp(x):
    return min(1, max(0, x))


def ramp(x, a, b):
    t = clamp((x-a)/(b-a))
    return t*t*(3-2*t)


def mix_weights(*pairs):
    acc = {}
    for factor, weights in pairs:
        for key, w in weights.items():
            acc[key] = acc.get(key, 0) + w*factor
    top = sorted(acc.items(), key=lambda item: -item[1])[:4]
    total = sum(w for _, w in top if w > .0001)
    return {n:w/total for n, w in top if w > .0001}


def weights(obj, v):
    return {obj.vertex_groups[g.group].name:g.weight for g in v.groups}


ATLAS = LIVE.parent / "dispatch_fabric.png"
PALETTE = {
    "Canvas": ("505d49", "Canvas"), "Fold": ("394334", "Canvas"),
    "Tape": ("cd7538", "Canvas"), "Leather": ("393638", "Rubber"),
    "Rubber": ("262427", "Rubber"), "Edge": ("4a4644", "Rubber"),
    "Metal": ("aa9986", "Metal"), "Mask_Pure": ("c9c1b1", "Mask_Pure"),
    "Seal": ("19191b", "Rubber"), "Webbing": ("817764", "Canvas"),
}


def fabric():
    # One common atlas for the live, segmented and printed suits. The 4x4 swatches
    # include space around the projections for mip filtering at outdoor distances.
    rng = np.random.default_rng(126)
    px = np.ones((1024,1024,4), dtype=np.float32)
    y,x = np.mgrid[0:256,0:256]
    def cloud(size):
        field = rng.normal(size=(size+1,size+1))
        i,j = x*size/256,y*size/256
        a,b = i.astype(int),j.astype(int)
        u,v = i-a,j-b
        return (1-v)*((1-u)*field[a,b]+u*field[a+1,b])+v*((1-u)*field[a,b+1]+u*field[a+1,b+1])
    for i,(color,kind) in enumerate(PALETTE.values()):
        base = np.array(list(bytes.fromhex(color)))/255
        grain = .046*cloud(6)+.027*cloud(25)+.03*rng.normal(size=x.shape)
        if kind=="Canvas":
            grain += .028*np.cos(2.7*x+1.4*y)+.018*np.cos(1.6*x-2.1*y)
        if kind=="Mask_Pure":
            grain *= .3
        u,v = i%4*256,i//4*256
        px[v:v+256,u:u+256,:3] = base*(1+grain[:,:,None])
    img = bpy.data.images.new("Dispatch fabric",1024,1024,alpha=False)
    img.pixels.foreach_set(px.ravel())
    img.filepath_raw = str(ATLAS)
    img.file_format = "PNG"
    img.save()


def appearance():
    materials = {}
    for key,(_,kind) in PALETTE.items():
        m = bpy.data.materials.new("Dispatch_" + key)
        m.use_nodes = True
        bs = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bs.inputs["Base Color"].default_value = (*([.32 if GRAY else 1]*3),1)
        bs.inputs["Roughness"].default_value = {"Canvas":.9,"Metal":.49,"Rubber":.65,"Mask_Pure":.72}[kind]
        bs.inputs["Metallic"].default_value = .36 if kind=="Metal" else 0
        materials[key] = m
    return materials


def tailor(obj):
    # Keep the exact foot soles and hands. Gather the canvas at knees, elbows and belt.
    mesh = obj.data
    slots = [mesh.materials[f.material_index].name for f in mesh.polygons]
    mesh.materials.clear()
    for name in ("Canvas", "Leather", "Rubber", "Fold"):
        mesh.materials.append(mats[name])
    for f in mesh.polygons:
        mat = slots[f.index]
        f.material_index = 1 if "Leather" in mat else 2 if "Rubber" in mat else 0
    for v in mesh.vertices:
        x, y, z = v.co
        s = 1 if x >= 0 else -1
        side = "L" if x >= 0 else "R"
        a = abs(x)
        if z < .72 and a < .25:
            # Keep the boot articulation. Pull up the shafts under the gathered hem.
            cx = .134-.035*max(0,z-.19)
            cy = .05-.028*ramp(z,.25,.45)+.03*ramp(z,.45,.74)
            t = z + .022*sin(36*x+(s<0)) + .011*cos(35*y)
            f = 1 + .21*ramp(z,.114,.185)*(1-ramp(z,.235,.26))
            f += ramp(z,.25,.3)*(1-ramp(z,.54,.72))*(.12+.046*cos(t*88)+.019*sin(t*149))
            v.co = (s*(cx+(a-cx)*f),cy+(y-cy)*f,z+.055*ramp(z,.14,.26)*(1-ramp(z,.26,.48)))
        elif a > .215 and .81 < z < 1.3:
            b = rig.data.bones["forearm_"+side]
            axis = (b.tail_local-b.head_local).normalized()
            d = (v.co-b.head_local).dot(axis)
            radial = v.co-b.head_local-d*axis
            if any("hand_" in name or "thumb" in name for name in weights(obj,v)) or radial.length > .114 or d > .235:
                continue
            k = ramp(a,.215,.265)*ramp(d,-.235,-.145)
            fold = .07*cos(103*d + 19*radial.x + 23*y)
            f = k*((.10+fold)*ramp(d,-.155,-.058)*(1-ramp(d,.045,.102))-.19*ramp(d,.056,.095))
            v.co += radial*f*(1-ramp(d,.191,.224))
        elif z > .738 and a <= .215:
            k = (1-ramp(a,.171,.215))*ramp(z,.738,.87)*(1-ramp(z,1.24,1.32))
            tuck = .12*exp(-((z-.964-.017*sin(x*35))/.034)**2)
            f = k*(tuck+.035*sin(z*65+sin(x*33)+y*12)+.05)
            v.co.y += (y-.045)*f
            v.co.x += x*f*.60
    mesh.update()
    for f in mesh.polygons:
        x,y,z = f.center
        if .033 < z < .316:
            f.material_index = 1
        if .895 < z < .929 and abs(x)<.23:
            f.material_index = 2
        elif .85 < z < .97 and abs(x)<.23:
            f.material_index = 0
        if abs(x)>.268 and .837 < z < 1.04:
            b = rig.data.bones["forearm_"+("L" if x>0 else "R")]
            if (f.center-b.head_local).dot((b.tail_local-b.head_local).normalized())>.094:
                f.material_index = 1
    # Reweld the original material borders before smoothing.
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=.000001)
    bm.to_mesh(mesh)
    bm.free()
    if mesh.has_custom_normals:
        bpy.context.view_layer.objects.active = obj
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    mesh.update()


class Surface:
    """Sample the tailored suit so sewn details inherit the exact local blend."""
    def __init__(self, obj):
        self.points = [v.co.copy() for v in obj.data.vertices]
        self.w = [weights(obj,v) for v in obj.data.vertices]
        self.faces = [list(f.vertices) for f in obj.data.polygons]
        self.tree = BVHTree.FromPolygons(self.points, self.faces, all_triangles=True)

    def at(self, origin, direction):
        p, _, i, _ = self.tree.ray_cast(origin, direction)
        assert p is not None, (origin,direction)
        face = self.faces[i]
        blend = poly_3d_calc([self.points[j] for j in face], p)
        return p, mix_weights(*[(f,self.w[j]) for j,f in zip(face,blend)])


class Panel:
    def __init__(self):
        self.verts, self.weights, self.faces, self.colors = [], [], [], []

    def loft(self, rows, colors, closed=False, caps=True):
        # The first and last rows meet inside the parent surface for turned hems.
        start = len(self.verts)
        n = len(rows[0])
        for row in rows:
            assert len(row) == n
            for p,w in row:
                self.verts.append(p)
                self.weights.append(w)
        def ring(r,i):
            return start + (r%len(rows))*n + i%n
        for j in range(len(rows) if closed else len(rows)-1):
            for i in range(n):
                self.faces.append((ring(j,i),ring(j,i+1),ring(j+1,i+1),ring(j+1,i)))
                self.colors.append(colors[j])
        if caps and not closed:
            for j in (0,-1):
                self.faces.append(tuple(ring(j,i) for i in range(n)))
                self.colors.append(colors[j])

    def build(self, name):
        mesh = bpy.data.meshes.new(name+"_Geometry")
        mesh.from_pydata(self.verts, [], self.faces)
        colors = list(dict.fromkeys(self.colors))
        for key in colors:
            mesh.materials.append(mats[key])
        for f,key in zip(mesh.polygons,self.colors):
            f.material_index = colors.index(key)
            f.use_smooth = len(f.vertices)==4
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
        for e in bm.edges:
            if e.calc_face_angle(0) > .86:
                e.smooth = False
        bm.to_mesh(mesh)
        bm.free()
        ob = bpy.data.objects.new(name,mesh)
        bpy.context.scene.collection.objects.link(ob)
        ob.parent = rig
        ob.modifiers.new("Skin","ARMATURE").object = rig
        groups = {b.name:ob.vertex_groups.new(name=b.name) for b in rig.data.bones}
        for i,ws in enumerate(self.weights):
            for n,w in ws.items():
                groups[n].add([i],w,"REPLACE")
        return ob


def angles(n):
    return [2*pi*i/n for i in range(n)]


def hood():
    # The face is a shallow ceramic dome, sunk behind a double-lipped rubber seal.
    fixed = {"head":1}
    plate, seal, shell = Panel(), Panel(), Panel()
    def face(profile):
        return [[((r*cos(t), y, 1.472+r*sin(t)),fixed) for t in angles(32)] for r,y in profile]
    plate.loft(face([(.087,-.066),(.087,-.088),(.079,-.096),(.064,-.107),
                     (.045,-.114),(.023,-.116),(.004,-.117)]),["Mask_Pure"]*6)
    seal.loft(face([(.085,-.065),(.106,-.067),(.109,-.086),(.107,-.114),
                    (.104,-.12),(.088,-.12),(.084,-.116),(.083,-.089)]),
              ["Rubber","Leather","Rubber","Edge","Leather","Rubber","Seal","Seal"],True)
    # Deep oval hood, broad through the temples. The rear panels gather into the neck.
    rows = []
    for y,rx,rz,cz in [(-.086,.099,.101,1.472),(-.07,.11,.111,1.472),(-.029,.121,.123,1.471),
                     (.023,.127,.133,1.467),(.068,.124,.131,1.466),(.11,.112,.121,1.463),
                     (.144,.09,.101,1.459),(.164,.061,.069,1.456),(.175,.028,.032,1.454),(.178,.006,.006,1.454)]:
        row = []
        for t in angles(32):
            crumple = 1+.017*sin(5*t+y*28)+.008*cos(9*t-y*39)
            row.append(((rx*cos(t)*crumple,y,cz+rz*sin(t)),fixed))
        rows.append(row)
    shell.loft(rows,["Canvas"]*9)
    rows = []
    for j,(z,rx,ry,cy) in enumerate([(1.354,.079,.076,.043),(1.365,.116,.126,.033),
             (1.386,.132,.139,.026),(1.407,.12,.132,.026),(1.434,.124,.129,.023),
             (1.478,.107,.112,.027)]):
        row = []
        for t in angles(32):
            f = 1+.035*cos(4*t+j*1.7)+.022*sin(6*t+2*j)
            p = (rx*f*cos(t),max(-.073,cy+ry*f*sin(t)),z+.011*sin(2*t+j*.76))
            h = ramp(z,1.34,1.417)
            row.append((p,mix_weights((h,fixed),(1-h,{"neck_02":1}))))
        rows.append(row)
    shell.loft(rows,["Fold","Canvas","Canvas","Fold","Canvas"])
    return {"Hood":shell,"Mask":plate,"MaskStrap":seal}


def mantle():
    # A short storm yoke. Keep its centre on the spine, lift the ends with the arms.
    cape = Panel()
    rows = []
    for z,rx,ry in [(1.347,.079,.087),(1.359,.119,.129),(1.338,.171,.156),
                    (1.308,.231,.178),(1.266,.276,.19),(1.251,.282,.194),
                    (1.242,.279,.194),(1.242,.268,.18),(1.28,.205,.143),(1.331,.077,.078)]:
        row = []
        for t in angles(40):
            s,c = sin(t),cos(t)
            f = ramp(rx,.10,.28)
            p = (rx*c*(1+.017*sin(5*t)),.046+ry*s*(1+f*.044*sin(7*t+.6)),
                 z+f*(.016*cos(2*t)+.008*sin(6*t-.77)+.005*sin(3*t)))
            side = "L" if c > 0 else "R"
            arm = .87*ramp(abs(p[0]),.122,.269)
            clav = (1-arm)*.74*ramp(abs(p[0]),.04,.2)
            row.append((p,mix_weights((arm,{"upper_arm_"+side:1}),(clav,{"clavicle_"+side:1}),
                                      (1-arm-clav,{"spine_02":1}))))
        rows.append(row)
    cape.loft(rows,["Fold","Canvas","Canvas","Canvas","Canvas","Tape","Tape","Fold","Fold"],caps=True)
    return cape


def limb_trim(side,arm):
    panel = Panel()
    if arm:
        # Upper arm tape follows the sleeve even on the inner edge at the armpit.
        b = rig.data.bones["upper_arm_"+side]
        axis = (b.tail_local-b.head_local).normalized()
        u = axis.cross(Vector((0,1,0))).normalized()
        v = u.cross(axis)
        rows = []
        for d,offset in [(.119,-.006),(.119,.005),(.146,.006),(.171,.005),(.171,-.006)]:
            row = []
            for t in angles(24):
                ray = u*cos(t)+v*sin(t)
                p,w = surface.at(b.head_local+axis*d,ray)
                row.append((p+ray*offset,w))
            rows.append(row)
        panel.loft(rows,["Fold","Tape","Tape","Fold","Fold"],True)
        # Rubber bell ends seat under the outer fold, stop above the wrist articulation.
        b = rig.data.bones["forearm_"+side]
        axis = (b.tail_local-b.head_local).normalized()
        u = axis.cross(Vector((0,1,0))).normalized()
        v = u.cross(axis)
        rows = []
        for d,r in [(.067,.051),(.064,.076),(.07,.078),(.09,.076),(.092,.073),
                    (.145,.063),(.19,.058),(.194,.06),(.214,.059),(.216,.046)]:
            row = []
            for t in angles(20):
                p = b.head_local+axis*d+(u*cos(t)+v*sin(t))*r
                row.append((p,{"forearm_"+side:1}))
            rows.append(row)
        panel.loft(rows,["Seal","Edge","Leather","Edge","Leather","Leather",
                         "Edge","Leather","Rubber","Rubber"],True)
        # The outer cuff follows the forearm. A soft inner seal turns with the
        # hand so the wrist stays covered at full pronation without moving fingers.
        rows = []
        for d,r in [(-.028,.026),(-.016,.039),(-.006,.043),(.009,.041),(.023,.037),(.034,.029)]:
            rows.append([(b.tail_local + axis*d + (u*cos(t)+v*sin(t))*r,
                          {"hand_"+side:1}) for t in angles(16)])
        panel.loft(rows,["Rubber","Leather","Leather","Leather","Rubber"])
    else:
        x = .131 if side=="L" else -.131
        rows = []
        for z,r in [(.279,.052),(.279,.069),(.283,.071),(.301,.071),(.305,.068),(.305,.054)]:
            rows.append([((x+r*cos(t),.047+1.12*r*sin(t),z),{"shin_"+side:1}) for t in angles(24)])
        panel.loft(rows,["Rubber","Edge","Leather","Edge","Rubber","Rubber"],True)
    return panel


def front(x,z,lift):
    p,w = surface.at((x,-.38,z),(0,1,0))
    p.y -= lift
    return p,w


def patch(panel,cx,cz,width,height,depth,color,slant=0):
    # Shaped flaps, turned edges and a slightly raised centre.
    rows = []
    for t in (-1,-.89,0,.89,1):
        row = []
        for a,b in [(-1,-.005),(-1,depth-.004),(-.91,depth),(0,depth+.002),
                    (.91,depth),(1,depth-.004),(1,-.005),(0,-.007)]:
            x = a*width*.5*(.9 if abs(t)==1 else 1)
            row.append(front(cx+x+slant*t*height*.5,cz+t*height*.5, b-(.003 if abs(t)==1 else 0)))
        rows.append(row)
    panel.loft(rows,["Fold",color,color,"Fold"])


def fittings():
    panel = Panel()
    # Wide belt stitched to the waist. Ray from within to miss either arm.
    rows = []
    for z,lift in [(.886,-.005),(.886,.009),(.89,.013),(.912,.013),(.935,.013),(.939,.009),(.939,-.005)]:
        row = []
        for t in angles(40):
            ray = Vector((cos(t),sin(t),0))
            p,w = surface.at((0,.043,z),ray)
            row.append((p+lift*ray,w))
        rows.append(row)
    panel.loft(rows,["Seal","Edge","Leather","Leather","Edge","Seal","Seal"],True)
    # Recessed metal frames on the buckle and zipper pull.
    def frame(cx,cz,width,height,rim,base,angle):
        rows = []
        for inset,depth in [(0,0),(0,.008),(.002,.01),(rim,.01),(rim,0)]:
            a,b = width/2-inset,height/2-inset
            row = []
            for x,z in [(-a,-b+.003),(-a+.003,-b),(a-.003,-b),(a,-b+.003),
                        (a,b-.003),(a-.003,b),(-a+.003,b),(-a,b-.003)]:
                row.append(front(cx+x*cos(angle)+z*sin(angle),cz+z*cos(angle)-x*sin(angle),base+depth))
            rows.append(row)
        panel.loft(rows,["Edge","Metal","Metal","Webbing","Edge"],True)
    frame(0,.912,.081,.066,.009,.012,0)
    # Split the zip at the belt and hip cut so each end follows its own fabric.
    def zipper(obj,start,end,steps):
        for left,right,color,lift in [(-.018,.018,"Fold",.004),(-.015,.015,"Webbing",.007),
                                     (-.002,.002,"Leather",.009)]:
            rows = []
            for z in np.linspace(start,end,steps):
                cx = (z-.923)*.427-.05
                row = [front(cx+x,z,y) for x,y in [(left,-.003),(left,lift),(right,lift),(right,-.003)]]
                rows.append(row)
            obj.loft(rows,[color]*(steps-1))
    zipper(panel,.933,1.266,19)
    frame(.067,1.198,.031,.062,.006,.006,.41)
    zipper(panel,.809,.893,7)
    hip = Panel()
    zipper(hip,.69,.81,8)
    pocket = Panel()
    patch(pocket,.112,.711,.122,.178,.018,"Canvas",-.061)
    patch(pocket,.109,.772,.129,.061,.029,"Canvas",-.061)
    return panel,hip,pocket


def attach(obj,extra):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    extra.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.join()


def details(objects,pieces):
    def body(part):
        return bpy.data.objects[("Part_"+part+"__" if pieces else "")+"PLAYER_Mesh"]
    # Keep all arm surfaces on PLAYER_Mesh for the game's first-person split.
    for side,label in (("L","left"),("R","right")):
        for arm,limb in ((True,"arm"),(False,"leg")):
            attach(body(label+"_"+limb),limb_trim(side,arm).build("Trim"))
    belt,hip,pocket = fittings()
    for part,panel,name in [("torso",belt,"Fasteners"),("right_leg",hip,"Fly"),("left_leg",pocket,"Pockets")]:
        objects.append(panel.build(("Part_"+part+"__" if pieces else "")+"PLAYER_Skin_"+name))


def uv_map(ob):
    mesh = ob.data
    uv = mesh.uv_layers.active or mesh.uv_layers.new()
    if ob.name.startswith(("Cap_", "Wound_")):
        return
    # Project each face onto its dominant plane. Wrap whole triangles within a
    # swatch to keep stitches and surgical cuts from sampling adjacent colours.
    slots = [m.name.removeprefix("Dispatch_") for m in mesh.materials]
    keys = [slots[f.material_index] for f in mesh.polygons]
    used = list(dict.fromkeys(PALETTE[k][1] for k in keys))
    mesh.materials.clear()
    for key in used:
        mesh.materials.append(mats[key])
    for f,key in zip(mesh.polygons,keys):
        f.material_index = used.index(PALETTE[key][1])
        slot = list(PALETTE).index(key)
        axis = max(range(3),key=lambda k:abs(f.normal[k]))
        for i in f.loop_indices:
            p = mesh.vertices[mesh.loops[i].vertex_index].co
            def coord(k):
                return .5 + (p[k]*4 - floor(f.center[k]*4) - .5)*.44
            uv.data[i].uv = ((slot%4+coord((axis+1)%3))/4,(slot//4+coord((axis+2)%3))/4)


def occlusion(objects):
    # Bake soft contact shadows at folds, under the yoke and inside the gasket.
    pts,faces = [],[]
    for ob in objects:
        base = len(pts)
        pts.extend(v.co for v in ob.data.vertices)
        faces.extend(tuple(i+base for i in f.vertices) for f in ob.data.polygons)
    tree = BVHTree.FromPolygons(pts,faces)
    rays = []
    for j in range(32):
        z = ((j+.5)/32)**.5
        r = (1-z*z)**.5
        rays.append(Vector((cos(j*2.4)*r,sin(j*2.4)*r,z)))
    for ob in objects:
        mesh = ob.data
        attr = mesh.color_attributes.new(name="Contact",type="FLOAT_COLOR",domain="POINT")
        for v in mesh.vertices:
            p = v.co + v.normal*.001
            rot = v.normal.to_track_quat("Z","Y")
            shade = 0
            for ray in rays:
                dist = tree.ray_cast(p,rot@ray,.10)[3]
                if dist is not None:
                    shade += 1-dist/.10
            value = max(.23,1-1.08*shade/len(rays))
            if ob.name.endswith("_Mask"):
                radius = (v.co.x**2+(v.co.z-1.472)**2)**.5
                value *= 1-.53*ramp(radius,.046,.086)
            attr.data[v.index].color = (value,value,value,1)


def prints(objects):
    conversion = Matrix.Rotation(pi/2,4,"X")
    for pose,suffix in [("stand",""),("crouch","_crouching")]:
        raw = json.loads((WORK/"poses.json").read_text())[pose]
        matrices = {n:conversion@Matrix(m)@conversion.inverted() for n,m in raw.items()}
        copies = []
        for ob in objects:
            obj = ob.copy()
            obj.data = ob.data.copy()
            obj.parent = None
            obj.modifiers.clear()
            bpy.context.scene.collection.objects.link(obj)
            for v in obj.data.vertices:
                v.co = sum(((matrices[n]@v.co)*w for n,w in weights(obj,v).items()),Vector())
            obj.vertex_groups.clear()
            obj.data.update()
            copies.append(obj)
        height = max(v.co.z for ob in copies for v in ob.data.vertices)
        print("PRINT",pose,height)
        assert abs(height-(1.035 if suffix else 1.60)) < .035
        path = MODELS/"fabricator"/("printed_player"+suffix+".glb")
        export(copies,path,False)
        for obj in copies:
            bpy.data.objects.remove(obj,do_unlink=True)


def export(objects,path,skinned=True):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    if skinned:
        rig.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path),use_selection=True,export_format="GLB",
                              export_animations=False,export_skins=skinned,export_yup=True,
                              export_vertex_color="ACTIVE")
    if not GRAY:
        # The four GLBs share one external sRGB texture, including during printing.
        doc,blob = read_glb(path)
        doc["images"] = [{"uri":Path(os.path.relpath(ATLAS,path.parent)).as_posix()}]
        doc["textures"] = [{"source":0}]
        for mat in doc["materials"]:
            if mat["name"].startswith("Dispatch_"):
                mat["pbrMetallicRoughness"]["baseColorTexture"] = {"index":0}
        write_glb(path,doc,blob)


def read_glb(path):
    b = path.read_bytes()
    n = struct.unpack_from("<I",b,12)[0]
    return json.loads(b[20:20+n]),b[28+n:]


def write_glb(path,d,blob):
    d["buffers"][0]["byteLength"] = len(blob)
    data = json.dumps(d,separators=(",",":")).encode()
    data += b" "*(-len(data)%4)
    blob += b"\0"*(-len(blob)%4)
    path.write_bytes(struct.pack("<4sIII4s",b"glTF",2,28+len(data)+len(blob),len(data),b"JSON") +
                     data + struct.pack("<I4s",len(blob),b"BIN\0") + blob)


def restore_rig(source,path):
    # Retain the exact rest transforms, inverse binds and TEST keys across the round trip.
    original, raw = read_glb(source)
    d, blob = read_glb(path)
    joints = original["skins"][0]["joints"]
    assert joints == d["skins"][0]["joints"]
    for i in joints:
        assert d["nodes"][i]["name"] == original["nodes"][i]["name"]
        d["nodes"][i] = original["nodes"][i]
    def data(doc,idx):
        return doc["bufferViews"][doc["accessors"][idx]["bufferView"]]
    src = data(original,original["skins"][0]["inverseBindMatrices"])
    dst = data(d,d["skins"][0]["inverseBindMatrices"])
    a,b,n = src["byteOffset"],dst["byteOffset"],src["byteLength"]
    assert n == dst["byteLength"]
    blob = blob[:b]+raw[a:a+n]+blob[b+n:]
    if "animations" in original:
        d["animations"] = original["animations"]
        copied = {}
        for anim in d["animations"]:
            for sample in anim["samplers"]:
                for key in ("input","output"):
                    idx = sample[key]
                    if idx not in copied:
                        view = data(original,idx)
                        start = view["byteOffset"]
                        copied[idx] = len(d["accessors"])
                        d["accessors"].append(dict(original["accessors"][idx],bufferView=len(d["bufferViews"])))
                        d["bufferViews"].append(dict(view,byteOffset=len(blob)))
                        blob += raw[start:start+view["byteLength"]]
                    sample[key] = copied[idx]
    write_glb(path,d,blob)


def dress(pieces):
    global rig,mats,surface
    bpy.ops.wm.read_factory_settings(use_empty=True)
    source = WORK / ("pieces.glb" if pieces else "base.glb")
    bpy.ops.import_scene.gltf(filepath=str(source),bone_heuristic="BLENDER")
    rig = bpy.data.objects["PLAYER_Rig"]
    rig.animation_data_clear()
    for b in rig.pose.bones:
        b.matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()
    mats = appearance()
    objects = []
    for ob in list(rig.children):
        if ob.name.endswith("PLAYER_Mesh"):
            tailor(ob)
            objects.append(ob)
        elif ob.name.startswith(("Cap_", "Wound_")):
            objects.append(ob)
        else:
            bpy.data.objects.remove(ob,do_unlink=True)
    if not pieces:
        surface = Surface(objects[0])
    for name,panel in {**hood(),"Collar":mantle()}.items():
        part = "torso" if name=="Collar" else "head"
        prefix = "Part_"+part+"__" if pieces else ""
        objects.append(panel.build(prefix+"PLAYER_Skin_"+name))
    if not GRAY:
        details(objects,pieces)
        occlusion(objects)
    for ob in objects:
        uv_map(ob)
    bpy.context.view_layer.update()
    report = audit(objects,size=(.97,.395,1.60),size_tolerance=.035,budget=30000)
    print("CHECK",report["triangles"],report["issues"])
    assert not report["issues"]
    path = WORK/"gray.glb" if GRAY else DONOR if pieces else LIVE
    export(objects,path)
    restore_rig(source,path)
    if not pieces and not GRAY:
        prints(objects)


def inventory_icon():
    from render_review import studio
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(MODELS/"fabricator/printed_player.glb"))
    scene = studio(list(bpy.context.scene.objects))
    scene.render.resolution_x = scene.render.resolution_y = 256
    scene.camera.location = (0,-4,.79)
    scene.camera.rotation_euler = (Matrix.Rotation(pi/2,3,"X") @ Matrix.Rotation(pi/2,3,"Z")).to_euler()
    scene.camera.data.ortho_scale = 1.78
    scene.view_settings.view_transform = "Standard"
    scene.render.filepath = str(ROOT/"assets/inventory/corpse_player.png")
    bpy.ops.render.render(scene=scene.name, write_still=True)


if not GRAY:
    fabric()
dress(False)
if not GRAY:
    dress(True)
    inventory_icon()
