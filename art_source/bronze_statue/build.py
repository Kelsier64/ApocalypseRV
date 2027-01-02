"""Build the rigid soldier at the boot origin, Blender -Y forward, metres."""
from math import cos, sin, tau, radians
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Vector as V, Euler, Matrix

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from asset_audit import audit

WORK = ROOT / ".godot/art-work/bronze-statue"
WORK.mkdir(parents=True, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
sys.path.insert(0,str(Path(__file__).parent))
import patina

OUTPUT = ROOT / "assets/models/bronze_statue"
OUTPUT.mkdir(parents=True,exist_ok=True)


def loft(name, rings, closed=False):
    """Bridge profiles, closing the ends or turning the last ring back into the first."""
    n, m = len(rings[0]), len(rings)
    faces = []
    for i in range(m if closed else m-1):
        for j in range(n):
            a, b = i*n+j, i*n+(j+1)%n
            faces.append((a, b, (b+n)%(m*n), (a+n)%(m*n)))
    if not closed:
        faces.extend([list(reversed(range(n))), list(range(n*(m-1), n*m))])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([p for ring in rings for p in ring], [], faces)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def oval(n, phase=0):
    return [(cos(tau*(j+phase)/n), sin(tau*(j+phase)/n)) for j in range(n)]


def layers(name, rows, n=12):
    return loft(name, [[(x+u*w, y+v*d, z) for u,v in oval(n)] for z,x,y,w,d in rows])


def tube(name, rows, n=10, guide=(1,0,0)):
    # Parallel transport keeps the outside of a bent sleeve continuous at the elbow.
    path = [V(r[:3]) for r in rows]
    axis = V(guide)
    rings = []
    for i, p in enumerate(path):
        t = (path[min(i+1,len(path)-1)] - path[max(0,i-1)]).normalized()
        side = t.cross(axis).normalized()
        axis = side.cross(t).normalized()
        a, b = rows[i][3], rows[i][-1]
        rings.append([p+axis*(u*a)+side*(v*b) for u,v in oval(n,.5)])
    return loft(name, rings)


def panel(name, center, size, angles=(0,0,0), point=0):
    """Chamfered cast panel. Local -Y is the outside of a pocket."""
    w,d,h = (v/2 for v in size)
    bevel = min(.006,w*.25,d*.42,h*.36)
    r = Euler(tuple(radians(a) for a in angles)).to_matrix()
    rings = []
    for z,b in [(-h,bevel),(-h+bevel,0),(h-bevel,0),(h,bevel)]:
        a,c = w-b,d-b
        t = min(bevel,a*.35,c*.35)
        outline = [(-a+t,-c),(0,-c),(a-t,-c),(a,-c+t),(a,c-t),
                   (a-t,c),(0,c),(-a+t,c),(-a,c-t),(-a,-c+t)]
        if not point:
            outline = [(x,y) for x,y in outline if x]
        # Crown the center of a pointed flap so its cap has no collinear triplets.
        rings.append([V(center)+r@V((x,y*1.06 if x==0 else y,z-(point if z<0 and x==0 else 0)))
                      for x,y in outline])
    return loft(name,rings)


def webbing():
    # Sloped chest flaps follow the taper from the ribs up to the shoulders.
    for s in (-1,1):
        angle = s*17
        panel("Chest pouch",(.097*s-.008,-.166,1.374),(.112,.061,.148),(16,0,angle))
        panel("Chest pleat",(.106*s-.008,-.199,1.363),(.026,.018,.12),(16,0,angle))
        panel("Chest flap",(.107*s-.008,-.211,1.428),(.123,.035,.041),(9,0,angle),.013)
        panel("Shoulder board",(s*.179-.015,-.081,1.563),(.157,.097,.033),(0,s*17,0))
        layers("Stud",[(1.578,s*.114-.015,-.081,.014,.014),
                       (1.603,s*.114-.015,-.081,.012,.012)],9)
        panel("Belt pouch",(.16*s,-.077,1.129),(.117,.082,.146),(-8,0,s*48))
        panel("Belt flap",(.186*s,-.10,1.17),(.123,.038,.057),(-8,0,s*48),.009)
        panel("Latch",(.201*s,-.114,1.132),(.025,.019,.068),(-8,0,s*48))
    panel("Buckle",(0,-.125,1.161),(.081,.025,.078))
    panel("Buckle inset",(0,-.139,1.161),(.059,.008,.056))
    panel("Placket",(-.006,-.161,1.326),(.036,.025,.268),(20,0,0))
    panel("Upper placket",(-.011,-.202,1.49),(.035,.03,.113),(-8,0,0))
    panel("Lower placket",(0,-.12,1.037),(.042,.022,.196),(-9,0,0))
    for s in (-1,1):
        panel("Collar leaf",(.052*s-.02,-.196,1.559),(.082,.029,.069),(12,-s*18,s*33),.015)


def field_kit(s,x,y,lean,knee_y,foot):
    # Cargo pockets sit over the outer seam of each thigh.
    a = 34 if s == 1 else 21
    panel("Cargo",(.211*s,knee_y*.49,.778),(.05,.155,.176),(-a,0,0))
    panel("Cargo flap",(.225*s,knee_y*.49+.057,.845),(.048,.164,.052),(-a,0,0))
    panel("Cargo strap",(.237*s,knee_y*.49,.763),(.012,.03,.15),(-a,0,0))
    layers("Boot strap",[(.282,x,y-lean*.61,.067,.078),(.317,x,y-lean*.8,.071,.082)],10)
    # Cross straps follow the slope of the shaft and the top of the boot.
    for j in range(4):
        t = j/3
        panel("Lace",(x,y-.062-t*.012-lean*(.23+t*.32),.188+t*.079),
              (.075,.02,.013),(13,0,0))
    for j in range(3):
        v = -.132+j*.034
        panel("Lace",foot(0,v,.104+j*.02),(.078,.024,.015),(29 if s==1 else 43,0,0))


def crumple():
    # Offset alternate folds at the elbow, waist and knee. Leave the cuffs,
    # pocket seats and extremities in the approved pose.
    for obj in bpy.context.scene.objects:
        name = obj.name.split(".")[0]
        if name not in ("Reaching sleeve","Trailing sleeve","Breeches","Tunic"):
            continue
        n = {"Breeches":11,"Tunic":16}.get(name,12)
        verts = obj.data.vertices
        for k in range(1,len(verts)//n-1):
            ring = list(verts)[k*n:(k+1)*n]
            middle = sum((v.co for v in ring),V())/n
            for j,v in enumerate(ring):
                wave = sin(3*tau*j/n+k*2.65) + .53*sin(5*tau*j/n-k*4.4)
                amount = .006 if name=="Tunic" else .011
                v.co += (v.co-middle).normalized()*wave*amount
                v.co.z += .008*cos(tau*j*2/n+k*2.7)
        obj.data.update()


def trunk():
    webbing()
    layers("Tunic", [
        (.939,0,.041,.254,.18), (1.041,0,.034,.208,.142),
        (1.156,0,.018,.17,.117), (1.225,0,.005,.18,.12),
        (1.32,-.005,-.023,.218,.149), (1.44,-.01,-.057,.241,.153),
        (1.526,-.015,-.079,.257,.118), (1.574,-.018,-.088,.193,.094),
        (1.599,-.02,-.10,.081,.076)],16)
    layers("Belt", [(1.128,0,.021,.189,.135),(1.194,0,.01,.185,.132)],16)
    layers("Collar", [(1.542,-.018,-.09,.111,.114),
                      (1.615,-.024,-.118,.104,.106),(1.655,-.026,-.14,.089,.093)])


def legs():
    # In the turned pelvis frame, the left knee advances and the back heel lifts.
    for s in (-1,1):
        x, y = (.075,-.116) if s == 1 else (-.046,.183)
        knee_x, knee_y = (.105,-.165) if s == 1 else (-.095,-.087)
        # Keep the planted shin almost vertical. The lifted heel angles the rear shin.
        lean = .021 if s == 1 else .092
        layers("Breeches", [
            (.293,x,y-lean*.72,.055,.062),(.347,x,y-lean,.088,.098),
            (.377,x,y-lean,.102,.105),(.398,x,y-lean,.092,.096),
            (.421,(x+knee_x)/2,(y+knee_y)/2,.105,.108),
            (.477,knee_x,knee_y+lean*.55,.107,.1),
            (.51,knee_x,knee_y+lean*.44,.097,.096),(.583,knee_x,knee_y,.105,.107),
            (.607,knee_x,knee_y-.006,.098,.106),
            (.648,knee_x,knee_y+.008,.109,.116),(.75,s*.108,knee_y*.57,.109,.119),
            (.929,s*.096,knee_y*.059+.036,.103,.107),(1.012,s*.091,.046,.10,.119)], 11)
        # A single footprint drives the heel, instep and square toe.
        outline = [(-.05,.067),(.05,.067),(.062,.028),(.062,-.069),
                   (.077,-.138),(.072,-.2),(.044,-.225),(-.041,-.225),
                   (-.071,-.203),(-.078,-.136),(-.058,-.058),(-.06,.028)]
        def foot(u,v,h):
            lift = max(0,v+.179)*.32 if s == -1 else 0.
            return (x+u-s*.116*v, y+v, h+lift)
        field_kit(s,x,y,lean,knee_y,foot)
        loft("Sole", [[foot(u,v,z) for u,v in outline] for z in (0,.034)])
        loft("Boot", [[foot(u*w,v*d+dy,z) for u,v in outline]
                      for z,w,d,dy in [(.028,.96,.99,0),(.075,.92,.94,0),
                                       (.101,.88,.65,.01),(.146,.8,.39,.01)]])
        layers("Gaiter", [(.118 if s==1 else .17,x,y-.009,.056,.066),
                           (.20,x,y-lean*.29,.05,.061),(.298,x,y-lean*.68,.062,.073),
                           (.343,x,y-lean*.94,.07,.079)],10)


def sleeves():
    # The reach bends under the chin. The opposite elbow breaks the outline behind the hip.
    tube("Reaching sleeve", [(-.194,.039,1.49,.079),(-.257,-.021,1.456,.098),
        (-.283,-.095,1.402,.109),(-.306,-.13,1.379,.097),(-.338,-.228,1.319,.105),
        (-.327,-.303,1.333,.101),(-.276,-.375,1.388,.089),
        (-.211,-.448,1.43,.073),(-.166,-.495,1.456,.057)],12)
    tube("Right cuff",[(-.216,-.444,1.428,.073),(-.162,-.506,1.465,.061)])
    tube("Trailing sleeve",[(.091,-.164,1.498,.084),(.155,-.159,1.464,.106),
        (.246,-.105,1.382,.113),(.34,-.034,1.301,.112),(.386,.012,1.226,.102),
        (.392,.022,1.187,.119),(.394,.03,1.156,.098),(.393,.032,1.121,.115),(.383,.025,1.061,.082),(.363,.007,1.01,.057)],12)
    tube("Left cuff",[(.374,.023,1.037,.062),(.35,-.017,.968,.05)])
    tube("Dropped palm",[(.351,-.004,.992,.036,.04),(.332,-.044,.921,.028,.055),
                         (.319,-.057,.882,.024,.05)])
    for i in range(4):
        yy = -.098+i*.025
        tube("Dropped finger",[(.323,yy,.897,.014),(.306,yy-.019,.854,.013),
             (.3,yy-.025,.795+abs(i-1)*.012,.01)],7)
    tube("Left thumb",[(.34,-.07,.947,.019),(.341,-.122,.902,.015),(.329,-.134,.866,.012)],8)


def reach():
    # Local U runs from little finger to thumb, V from wrist to knuckles.
    # Tilt the palm back at the wrist and roll the index finger up towards the chin.
    origin = V((-.195,-.557,1.495))
    frame = Euler((radians(34),radians(-41),radians(3))).to_matrix()
    patina.hand_frame(origin,frame)
    def p(u,v,h):
        return origin + frame @ V((u,-h,v))
    loft("Palm", [[p(u*w, v, h+d*t-.009*max(0,t)**6) for u,t in oval(18)]
                  for v,w,d,h in [(-.084,.039,.036,-.022),(-.037,.061,.039,-.003),
                                  (-.01,.069,.041,0),(.011,.073,.039,0),(.033,.072,.035,.003),(.051,.068,.026,.002),
                                  (.061,.054,.019,0)]])
    for name,x,tip,length,r in [
        ("Little",-.055,-.114,.123,.014),("Ring",-.02,-.052,.157,.016),
        ("Middle",.016,.019,.173,.017),("Index",.05,.090,.157,.0165)]:
        rows = []
        for t,h,w in [(0,.0,1.08),(.32,.001,.98),(.39,.002,1.04),(.45,.004,.92),
                      (.66,.014,.96),(.72,.019,.86),(.87,.037,.94),(.96,.045,.72),(1,.047,.43)]:
            rows.append((*p(x+(tip-x)*t,.04+(length-.04)*t,h),r*w))
        tube(name,rows,10,frame @ V((1,0,0)))
    tube("Thumb",[(*p(u,v,h),r) for u,v,h,r in [
        (.031,-.025,.009,.036),(.067,-.021,.026,.029),(.094,-.018,.041,.023),
        (.115,-.015,.064,.019),(.123,-.013,.076,.011)]],9,frame @ V((0,0,1)))


def head():
    # A recessed bowl behind a broken rim. Both the lip and the dark interior
    # are actual surfaces, so the void stays open from an oblique view.
    base = V((-.126,-.178,1.733))
    tilt = Euler((radians(3),radians(-9),radians(-17))).to_matrix()
    def local(x,y,z):
        return base + tilt @ V((x,y,z))
    rings = []
    for k,(y,w,h,z) in enumerate( [(.11,.061,.087,.035),(.071,.109,.129,.032),
            (.006,.122,.155,.021),(-.072,.107,.132,.002),(-.11,.082,.082,-.012),
            (-.121,.073,.069,-.012),(-.106,.067,.064,-.012),(-.038,.076,.079,-.006),
            (.032,.059,.06,-.004),(.056,.032,.034,0)]):
        rag = 4 <= k <= 7
        ring = []
        for i,(u,v) in enumerate(oval(24)):
            chip = 1+rag*(.094*sin(14.4*i)+.082*cos(9.2*i))
            taper = 1+min(0,v)*(.32 if rag else .21)
            ring.append(local(u*w*taper*chip,y+.014*u*u,z+v*h*chip))
        rings.append(ring)
    loft("Hollow face", rings)
    # Inverted mess pot seats on the brim. Hook the ladle over the lower bar
    # of the soldier's left ear, with the scoop facing forwards.
    def utensil(name, center, basis, scale):
        bpy.ops.import_scene.gltf(filepath=str(ROOT / f"assets/models/scavenge_loot/field_{name}.glb"))
        obj = bpy.context.object
        obj.data.transform(Matrix.Translation(local(*center)) @ tilt.to_4x4() @
                           basis.to_4x4() @ Matrix.Diagonal((scale,scale,scale,1)) @ obj.matrix_world)
        obj.matrix_world = Matrix.Identity(4)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.000001)
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bm.to_mesh(obj.data)
        bm.free()
        if name == "ladle":
            obj.vertex_groups.new(name="Ladle").add(list(range(len(obj.data.vertices))),1,'REPLACE')
            global hook
            hook = local(.218,0,.145) - V((.034,0,0))
    utensil("pot",(0,0,.223),Matrix.Rotation(tau/2,3,'X'),1.095)
    loft("Flared brim",[[local(min(u*r,.195+.23*abs(v*r)),v*r*1.07,z) for u,v in oval(32)] for r,z in [
        (.115,.106),(.181,.092),(.237,.068),(.26,.052),(.26,.043),
        (.231,.057),(.176,.081),(.115,.093)]],True)
    utensil("ladle",(.218,0,.145-.191*.74),Matrix(((0,-1,0),(0,0,-1),(1,0,0))),.74)


def finish():
    bpy.ops.object.select_all(action="SELECT")
    patina.assign()
    bpy.context.view_layer.objects.active = bpy.data.objects["Tunic"]
    bpy.ops.object.join()
    model = bpy.context.object
    model.name = "BronzeStatue"
    # Center the widest span of the elbows on the line of travel.
    model.data.transform(Matrix.Translation((-.034,0,0)))
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.quads_convert_to_tris(quad_method="BEAUTY",ngon_method="BEAUTY")
    bpy.ops.uv.smart_project(island_margin=.002, angle_limit=radians(68))
    bpy.ops.object.mode_set(mode="OBJECT")
    patina.bake(model,WORK)
    report = audit([model],budget=12000)
    print(report)
    assert not report["issues"] and not report["objects"][0]["boundary_edges"]
    # Keep the baked UVs. Only the spoon pivots, about the pot ear.
    model.vertex_groups.active_index = model.vertex_groups["Ladle"].index
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_mode(type='VERT')
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.vertex_group_select()
    bpy.ops.mesh.separate(type='SELECTED')
    bpy.ops.object.mode_set(mode="OBJECT")
    spoon = next(o for o in bpy.context.scene.objects if o != model)
    spoon.name = "Ladle"
    assert 0 < len(spoon.data.polygons) < len(model.data.polygons)
    spoon.data.transform(Matrix.Translation(-hook))
    spoon.location = hook
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=str(OUTPUT/"bronze_statue.glb"),use_selection=True,
                              export_animations=False,export_yup=True)


# The stance is built into the mesh. Local -Y remains the line of approach.
legs()
leg_parts = set(bpy.context.scene.objects)
trunk()
for part in bpy.context.scene.objects:
    lower = part in leg_parts
    yaw = radians(-43 if lower else -34)
    offset = (-.037,.004,0) if lower else (-.031,.008,0)
    part.data.transform(Matrix.Translation(offset) @ Matrix.Rotation(yaw,4,'Z'))
sleeves()
crumple()
reach()
head()
finish()
