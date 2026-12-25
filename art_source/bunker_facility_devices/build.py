"""Build the bunker device parts in metres. Points below are (right, up, forward)."""
import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".godot/facility-work"
sys.path.insert(0, str(ROOT / "scripts/blender"))
import asset_audit

TAU = math.tau
FRONT = (0, 0, 1)
RIGHT = (1, 0, 0)


class Part:
    """One exported mesh per independently moving part. Each loft is a closed shell."""

    def __init__(self, name, pivot=(0, 0, 0)):
        self.name = name
        self.pivot = Vector(pivot)
        self.vertices = []
        self.faces = []
        self.finishes = []

    def face(self, indices, finish):
        self.faces.append(indices)
        self.finishes.append(finish)

    def loft(self, rings, finishes, closed=False):
        start = len(self.vertices)
        width = len(rings[0])
        for ring in rings:
            assert len(ring) == width
            for point in ring:
                x, h, z = Vector(point) - self.pivot
                self.vertices.append((x, -z, h))
        for j in range(len(rings) if closed else len(rings) - 1):
            a = start + j * width
            b = start + ((j + 1) % len(rings)) * width
            for i in range(width):
                k = (i + 1) % width
                self.face((a+i, a+k, b+k, b+i), finishes[j])
        if not closed:
            self.face(tuple(reversed(range(start, start+width))), finishes[0])
            last = start + (len(rings)-1)*width
            self.face(tuple(range(last, last+width)), finishes[-1])

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        slots = list(dict.fromkeys(self.finishes))
        for slot in slots:
            mesh.materials.append(bpy.data.materials.get(slot) or bpy.data.materials.new(slot))
        for face, finish in zip(mesh.polygons, self.finishes):
            face.material_index = slots.index(finish)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        uv = mesh.uv_layers.new(name="FinishUV")
        for face in mesh.polygons:
            axis = max(range(3), key=lambda i: abs(face.normal[i]))
            for loop in face.loop_indices:
                x, y, z = mesh.vertices[mesh.loops[loop].vertex_index].co
                if self.name == "Display":
                    uv.data[loop].uv = (x / .355 + .5, z / .245 + .5)
                else:
                    u, v = ((y,z), (x,z), (x,y))[axis]
                    uv.data[loop].uv = (u*2.7 + .41, v*2.7 + .17)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        x, h, z = self.pivot
        obj.location = (x, -z, h)
        return obj


def rect(x, h, z, w, height, radius):
    """Rounded sheet-metal perimeter, counterclockwise seen from the room."""
    points = []
    for corner, (sx, sy) in enumerate(((1,1), (-1,1), (-1,-1), (1,-1))):
        for i in range(5):
            a = math.pi/2 * (corner + i/4)
            points.append((x + sx*(w/2-radius) + radius*math.cos(a),
                           h + sy*(height/2-radius) + radius*math.sin(a), z))
    return points


def panel(p, x, h, back, front, w, height, radius, finish="Enamel", bevel=.003):
    layers = [(back, bevel), (back+bevel, 0), (front-bevel, 0), (front, bevel)]
    p.loft([rect(x,h,z,w-2*b,height-2*b,radius-b) for z,b in layers],
           [finish, finish, "Rolled" if finish == "Enamel" else finish, finish])


def circle(center, axis, radius, steps):
    axis = Vector(axis).normalized()
    u = axis.cross(Vector((0,1,0))).normalized()
    if u.length < .5:
        u = Vector((1,0,0))
    v = axis.cross(u)
    return [Vector(center) + radius*(u*math.cos(TAU*i/steps) + v*math.sin(TAU*i/steps))
            for i in range(steps)]


def turned(p, origin, axis, profile, finishes, steps=32, closed=False):
    p.loft([circle(Vector(origin)+Vector(axis)*travel, axis, r, steps) for travel,r in profile],
           finishes, closed)


def rod(p, start, end, r, finish="Steel", steps=10):
    direction = Vector(end)-Vector(start)
    length = direction.length
    bevel = min(length*.2, r*.18)
    turned(p, start, direction.normalized(),
           [(0,r-bevel), (bevel,r), (length-bevel,r), (length,r-bevel)], [finish]*4, steps)


def bolt(p, x, h, z, r=.012):
    turned(p, (x,h,z), FRONT, [(0,r*1.34), (.002,r*1.34), (.003,r*1.22)],
           ["Iron","Steel","Steel"], 16)
    turned(p, (x,h,z+.002), FRONT, [(0,r*.92),(.0015,r),(.006,r),(.007,r*.82)],
           ["Steel","Steel","Rolled","Steel"], 6)


def wire_ring(p, center, radius, wire, depth):
    profile = [(depth+wire*math.sin(TAU*i/8), radius+wire*math.cos(TAU*i/8)) for i in range(8)]
    turned(p, center, FRONT, profile, ["Steel"]*8, 64, True)


def fan():
    body = Part("FanCase")
    center = (0,.36,0)
    # Rear pan, pressed mouth and shadowed scroll connect around the motor cavity.
    panel(body, 0,.36,-.09,-.027,.72,.72,.035,bevel=.006)
    outline = rect(0,.36,.054,.704,.704,.032)
    def rim(radius, z):
        return [(radius*x/math.hypot(x,y-.36), .36+radius*(y-.36)/math.hypot(x,y-.36), z)
                for x,y,_ in outline]
    # Subdivide the four straight sides before mapping them onto the round mouth.
    perimeter = []
    for i,a in enumerate(outline):
        b = outline[(i+1)%len(outline)]
        cuts = max(1, math.ceil((Vector(a)-Vector(b)).length/.045))
        perimeter.extend(Vector(a).lerp(Vector(b), j/cuts) for j in range(cuts))
    outline = perimeter
    body.loft([[(x,y,-.03) for x,y,_ in outline], outline, rim(.298,.057),
               rim(.29,.052), rim(.283,.035), rim(.277,-.029)],
              ["Enamel","Enamel","Rolled","Steel","Iron","Iron"], True)
    # The fixed shroud surrounds the blade tips through their full swept depth.
    turned(body,center,FRONT,[(.045,.289),(.051,.295),(.082,.295),(.086,.292),
                              (.086,.285),(.080,.282),(.045,.282)],
           ["Enamel","Enamel","Rolled","Steel","Rolled","Iron","Iron"],64,True)
    turned(body,center,FRONT,[(-.028,.102),(-.018,.114),(.025,.095),(.034,.075)],
           ["Iron","Iron","Steel","Iron"])
    for radius in (.098,.153,.208,.263,.292):
        wire_ring(body, center, radius, .0045 if radius < .27 else .007, .098)
    for i in range(4):
        a = TAU*(i+.5)/4
        def spoke(r,z):
            return (r*math.cos(a),.36+r*math.sin(a),z)
        rod(body,spoke(.043,.083),spoke(.297,.096),.005)
        rod(body,spoke(.297,.051),spoke(.297,.099),.007)
    turned(body,center,FRONT,[(.078,.044),(.083,.049),(.093,.049),(.096,.044)],
           ["Iron","Enamel","Rolled","Enamel"])
    for x in (-.317,.317):
        for h in (.043,.677):
            bolt(body,x,h,.054,.016)
    # Flexible feed terminates in a gasketed box on the lower sill.
    panel(body,.193,.067,.054,.084,.115,.079,.011,"Iron")
    panel(body,.193,.067,.079,.096,.120,.076,.011)
    rod(body,(.25,.068,.073),(.34,.068,.073),.012,"Iron")
    for x in (.253,.266,.313,.328):
        rod(body,(x,.068,.073),(x+.006,.068,.073),.016,"Steel",12)
    for x in (.149,.237):
        bolt(body,x,.067,.096,.006)
    rotor = Part("FanRotor",(0,.36,.10))
    turned(rotor,center,FRONT,[(.029,.055),(.035,.077),(.066,.078),(.076,.059)],
           ["Iron","Enamel","Rolled","Steel"])
    # Stamped paddles have a swept planform and a pitch change from heel to tip.
    for i in range(5):
        rings = []
        for radius, sweep, spread in ((.059,-.06,.28),(.117,.03,.38),(.211,.23,.34),(.263,.31,.23),(.27,.32,.19)):
            section = []
            for offset,depth in ((-spread,.038),(0,.056),(spread,.067),(spread,.062),(0,.051),(-spread,.033)):
                a = TAU*i/5 + sweep + offset
                section.append((radius*math.cos(a), .36+radius*math.sin(a), depth))
            rings.append(section)
        rotor.loft(rings, ["Blade","Blade","Blade","Rolled","Rolled"])
    return [body, rotor]


def speaker():
    body = Part("SpeakerCase")
    # Backplate and pivot cheeks carry the compression driver and horn bell.
    panel(body,0,.125,-.11,-.087,.42,.25,.017,bevel=.004)
    x,h = -.05,.132
    panel(body,x,h,-.090,-.061,.17,.15,.022,"Iron")
    for side in (-1,1):
        xx=x+side*.079
        panel(body,xx,h,-.067,.010,.024,.112,.009)
        rod(body,(xx-.020,h,-.008),(xx+.021,h,-.008),.021,"Steel",12)
    turned(body,(x,h,0),FRONT,[(-.075,.059),(-.052,.074),(-.03,.075),(-.012,.046)],
           ["Iron","Enamel","Steel","Iron"])
    # The bell doubles back from its rolled lip to the recessed throat.
    sections = [(-.027,.087,.063,.023),(.003,.12,.086,.026),(.043,.204,.139,.037),
                (.096,.309,.203,.040),(.104,.316,.211,.042),(.110,.312,.207,.041),
                (.108,.294,.189,.038),(.099,.289,.184,.037),(.040,.182,.118,.031),
                (-.004,.093,.058,.021),(-.015,.067,.042,.017)]
    body.loft([rect(x,h,z,w,H,r) for z,w,H,r in sections],
              ["Iron","Enamel","Enamel","Rolled","Steel","Rolled","Rolled","Horn","Horn","Iron","Iron"])
    turned(body,(x,h,0),FRONT,[(-.016,.019),(-.004,.022),(.018,.019),(.035,.011),(.039,.005)],
           ["Iron","Steel","Horn","Rolled","Rolled"],24)
    panel(body,.149,.112,-.09,.005,.095,.131,.013,"Iron")
    panel(body,.149,.112,-.001,.017,.098,.133,.012)
    for yy in (.061,.162):
        bolt(body,.174,yy,.017,.006)
    rod(body,(.143,.177,-.031),(.143,.236,-.031),.012,"Iron")
    rod(body,(.143,.179,-.031),(.143,.199,-.031),.016,"Steel",6)
    for yy in (.029,.222):
        bolt(body,-.182,yy,-.087,.010)
    lamp = (.141,.119,.017)
    turned(body,lamp,FRONT,[(0,.022),(.004,.023),(.009,.021),(.012,.016)],
           ["Iron","Steel","Steel","Glass"],24)
    glow = Part("SpeakerLamp",(.141,.119,.030))
    turned(glow,lamp,FRONT,[(.011,.015),(.014,.0155),(.019,.012),(.021,.005)],
           ["Amber"]*4,24)
    return [body,glow]


def terminal():
    body = Part("TerminalCase")
    panel(body,0,.195,-.095,-.061,.51,.39,.022,bevel=.004)
    panel(body,0,.195,-.067,.046,.492,.375,.024,bevel=.007)
    panel(body,0,.195,.043,.054,.486,.368,.024,"Iron")
    # Recess the glass behind two lips: the case pressing and the rubber CRT mask.
    x,h = -.017,.223
    profiles = [(0,.195,.052,.488,.370,.024),(0,.195,.069,.486,.369,.024),
                (0,.195,.079,.472,.355,.023),(x,h,.079,.399,.283,.032),
                (x,h,.090,.390,.278,.035),(x,h,.093,.379,.269,.037),
                (x,h,.085,.357,.247,.035),(x,h,.068,.344,.237,.034)]
    body.loft([rect(*v) for v in profiles],
              ["Enamel","Rolled","Enamel","Enamel","Rolled","Iron","Iron","Iron"],True)
    for xx in (-.216,.216):
        for yy in (.046,.346):
            bolt(body,xx,yy,.079,.008)
    panel(body,-.020,.050,.078,.085,.291,.035,.008,"Iron",.0015)
    for i in range(8):
        panel(body,-.140+i*.034,.050,.083,.095,.029,.024,.005,
              "Key" if i < 6 else "Blade",.0025)
    for i in range(9):
        yy=.135+i*.019
        panel(body,.201,yy,.078,.081,.028,.007,.0025,"Iron",.0008)
        panel(body,.201,yy+.003,.080,.085,.030,.004,.0018,"Rolled",.0007)
    # A shallow curved glass face with planar artwork UVs; its perimeter hides under the mask.
    glass = Part("Display",(x,h,.068))
    glass.loft([rect(x,h,.060,.355,.245,.033),rect(x,h,.069,.355,.245,.033),
                rect(x,h,.075,.312,.207,.030),rect(x,h,.080,.21,.143,.024),
                rect(x,h,.082,.10,.066,.014)], ["Glass"]*5)
    return [body,glass]


def pipe():
    body = Part("PipeCasting")
    axis = (0,.100,.005)
    panel(body,0,.100,-.080,-.050,.19,.20,.018,bevel=.004)
    for xx in (-.073,.073):
        for yy in (.024,.176):
            bolt(body,xx,yy,-.050,.010)
    # The wrapper already has a dedicated box collider for this wall plate.
    body.plate_faces = len(body.faces)
    # Hollow cast lengths terminate at a paired flange and gasket on the left.
    def casting(profile,finishes, steps=40):
        turned(body,axis,RIGHT,profile,finishes,steps,True)
    casting([(-.27,.062),(-.266,.068),(.264,.068),(.27,.063),(.27,.050),(-.27,.050)],
            ["Rolled","Cast","Rolled","Iron","Iron","Iron"])
    for start in (-.157,-.130):
        casting([(start,.064),(start,.082),(start+.004,.085),(start+.018,.085),
                 (start+.021,.081),(start+.021,.064)],
                ["Cast","Oxide","Cast","Rolled","Cast","Cast"])
    casting([(-.138,.065),(-.138,.080),(-.129,.080),(-.129,.065)],["Iron"]*4)
    for i in range(8):
        a = TAU*(i+.5)/8
        yy,zz = .1+.074*math.cos(a), .005+.074*math.sin(a)
        rod(body,(-.165,yy,zz),(-.101,yy,zz),.006,"Steel",8)
        rod(body,(-.166,yy,zz),(-.157,yy,zz),.009,"Oxide",6)
        rod(body,(-.110,yy,zz),(-.101,yy,zz),.009,"Steel",6)
    # The saddle straps the right length against the wall plate.
    for xx in (.051,.075):
        casting([(xx,.066),(xx,.074),(xx+.008,.074),(xx+.008,.066)],
                ["Iron","Enamel","Rolled","Iron"])
    panel(body,.066,.103,-.055,-.029,.042,.136,.009,"Iron")
    # Wet tracks spread onto the lower barrel on either side of the seam.
    for dx, width, span in ((-.18,.014,1.38),(-.096,.013,1.56),(-.085,.006,.93)):
        rings=[]
        for j in range(9):
            a=1.22+span*j/8
            x=dx+.0023*math.sin(j*1.3)
            w=width*(1-.09*j)
            rings.append([(x+s*w,.1+r*math.cos(a),.005+r*math.sin(a))
                          for s,r in ((-1,.066),(1,.066),(1,.0686),(-1,.0686))])
        body.loft(rings,["Wet"]*9)
    # Narrow broken deposits cling to the underside of the two flange rims.
    for dx, angle, span, width in ((-.142,1.2,.85,.003),(-.128,.91,1.44,.002),
                                  (-.151,1.4,.93,.0035),(-.136,1.79,.71,.002)):
        rings=[]
        for j in range(6):
            a=angle+span*j/5
            x=dx+.002*math.sin(j*1.7)
            w=width*(1-.12*j)
            rings.append([(x+s*w,.1+r*math.cos(a),.005+r*math.sin(a))
                          for s,r in ((-1,.079),(1,.079),(1,.0857),(-1,.0857))])
        body.loft(rings,["Scale"]*6)
    # Loose front strap has open ends to let it slide on the two saddle ears.
    band = Part("LooseBand",(0,.07,.075))
    rings=[]
    for i in range(25):
        a=math.radians(28+124*i/24)
        rings.append([(x,.100+r*math.cos(a),.005+r*math.sin(a))
                      for x,r in ((-.023,.070),(.023,.070),(.023,.077),(-.023,.077))])
    band.loft(rings,["Oxide"]*24+["Steel"])
    panel(band,0,.102,.079,.084,.032,.029,.005,"Steel",.001)
    bolt(band,0,.102,.082,.006)
    # Origin at the impact point; the U and keeper lie flat when they reach the floor.
    clamp = Part("FallingClamp")
    path=[(-.034,.009,-.036),(-.034,.009,.005)]
    for i in range(1,19):
        a=math.pi*(1-i/18)
        path.append((.034*math.cos(a),.009,.005+.034*math.sin(a)))
    path.append((.034,.009,-.036))
    rings=[]
    for i,point in enumerate(path):
        tangent = Vector(path[min(i+1,len(path)-1)])-Vector(path[max(i-1,0)])
        rings.append(circle(point,tangent,.0047,10))
    clamp.loft(rings,["Steel"]*len(rings))
    panel(clamp,0,.009,-.029,-.019,.086,.014,.004,"Oxide",.001)
    for x in (-.034,.034):
        rod(clamp,(x,.009,-.036),(x,.009,-.027),.008,"Steel",6)
    drop=Part("WaterDrop")
    turned(drop,(0,0,0),(0,1,0),[(-.024,.004),(-.021,.013),(-.010,.018),(.001,.016),(.014,.009),(.027,.002)],
           ["Water"]*6,16)
    return [body,band,clamp,drop]


def collision_proxy(source, obj):
    """Reduce the fixed casting in Blender, keeping the gameplay collider in its original frame."""
    mesh = obj.data.copy()
    if hasattr(source, "plate_faces"):
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.delete(bm, geom=list(bm.faces)[:source.plate_faces], context="FACES")
        bm.to_mesh(mesh)
        bm.free()
    proxy = bpy.data.objects.new("StaticCollision", mesh)
    bpy.context.collection.objects.link(proxy)
    decimate = proxy.modifiers.new("Simplify fixed contact surfaces", "DECIMATE")
    # Retain the narrow alternator fins and the runner ends on the floor unit.
    decimate.ratio = .50 if source.name == "StandbyGenerator" else .20
    decimate.use_collapse_triangulate = True
    bpy.context.view_layer.objects.active = proxy
    bpy.ops.object.modifier_apply(modifier=decimate.name)


def generator():
    body = Part("StandbyGenerator")
    # Two runners carry a pressed drip tray, with the motor on the left and
    # the finned alternator bolted to the bell housing on the right.
    for x in (-.39, .39):
        panel(body, x,.045,-.31,.31,.13,.09,.018,"Iron")
    panel(body,0,.118,-.32,.32,1.12,.08,.025,"Enamel")
    panel(body,-.18,.43,-.27,.24,.67,.55,.05,bevel=.009)
    panel(body,.315,.205,-.17,.20,.32,.10,.018,"Cast")
    turned(body,(0,.41,0),RIGHT,[(.13,.218),(.17,.235),(.22,.225),(.24,.182),
                                 (.45,.178),(.49,.157),(.51,.126)],
           ["Cast","Rolled","Cast","Iron","Cast","Enamel","Rolled"])
    for i in range(8):
        start = .23 + .028*i
        turned(body,(0,.41,0),RIGHT,[(start,.176),(start+.005,.193),(start+.012,.193),(start+.016,.177)],
               ["Cast","Steel","Cast","Cast"])
    # Raised tank and filler neck. The battery hatch, breaker and gauge face
    # the aisle, beside the engine cover's pressed ventilation louvres.
    panel(body,-.18,.761,-.25,.22,.68,.15,.034,bevel=.007)
    turned(body,(-.36,.835,.09),(0,1,0),[(0,.045),(.023,.045),(.025,.063),(.053,.063),(.059,.056)],
           ["Iron","Steel","Iron","Oxide","Oxide"],16)
    panel(body,-.315,.418,.235,.255,.29,.39,.016,"Iron")
    panel(body,-.315,.418,.252,.265,.274,.374,.012)
    for i in range(7):
        y = .33 + i*.036
        panel(body,-.315,y,.263,.271,.211,.020,.006,"Iron",.002)
        panel(body,-.315,y+.009,.268,.282,.219,.012,.005,"Rolled",.002)
    panel(body,.012,.389,.237,.259,.248,.282,.019,"Iron")
    panel(body,.012,.389,.255,.269,.235,.269,.015)
    panel(body,.012,.45,.267,.285,.082,.023,.008,"Steel")
    for x in (-.081,.106):
        for h in (.28,.497):
            bolt(body,x,h,.268,.008)
    turned(body,(.0,.604,.235),FRONT,[(0,.065),(.016,.069),(.029,.063),(.03,.052)],
           ["Iron","Steel","Rolled","Label"])
    rod(body,(-.022,.577,.268),(.027,.637,.268),.0035,"Iron")
    # Exhaust rises behind the head; a stepped silencer finishes the stack.
    turned(body,(.075,.82,-.12),(0,1,0),[(0,.024),(.055,.024),(.062,.046),
                                          (.162,.046),(.169,.025),(.200,.025)],
           ["Iron","Oxide","Cast","Cast","Steel","Iron"])
    return [body]


def steam_pipe():
    body = Part("SteamPipe")
    for x in (-.37, .37):
        panel(body,x,.16,0,.11,.16,.32,.019)
        for h in (.045,.275):
            bolt(body,x,h,.11)
    axis = (0,.16,.17)
    turned(body,axis,RIGHT,[(-.51,.079),(-.48,.09),(.48,.09),(.51,.079)],["Cast"]*4)
    for x in (-.36,-.14,.14,.36):
        turned(body,axis,RIGHT,[(x-.022,.087),(x-.017,.113),(x+.017,.113),(x+.022,.087)],
               ["Iron","Oxide","Rolled","Cast"])
    # A short blown relief nozzle points away from the wall.
    turned(body,(0,.16,.22),FRONT,[(0,.068),(.07,.081),(.09,.069),(.14,.057),
                                  (.15,.061),(.15,.045),(.065,.04)],
           ["Cast","Enamel","Rolled","Oxide","Steel","Iron","Iron"],32)
    return [body]


def flex(body, points, radius, finish):
    rings = []
    normal = Vector((0, 0, 1))
    for i, point in enumerate(points):
        tangent = (Vector(points[min(i+1,len(points)-1)]) - Vector(points[max(0,i-1)])).normalized()
        normal = (normal - tangent*normal.dot(tangent)).normalized()
        side = tangent.cross(normal)
        rings.append([Vector(point) + radius*(normal*math.cos(TAU*j/12) + side*math.sin(TAU*j/12))
                      for j in range(12)])
    body.loft(rings,[finish]*len(rings))


def broken_cable():
    body = Part("BrokenCable")
    panel(body,-.45,.83,0,.12,.32,.40,.026)
    panel(body,-.45,.83,.118,.14,.29,.36,.022)
    for x in (-.56,-.34):
        for h in (.69,.97):
            bolt(body,x,h,.14,.009)
    points = [(-.45,.65,.07),(-.44,.53,.10),(-.42,.33,.16),(-.34,.12,.21),
              (-.19,.034,.29),(.04,.026,.36),(.22,.032,.43)]
    flex(body,points,.025,"Rubber")
    for i in range(3):
        flex(body,[points[-1],(.26,.028+i*.007,.43+i*.011),(.30,.015,.44+i*.024)],.006,"Oxide")
    # Shallow standing water with a ragged wet lip and two raised ripple rings.
    pool = Part("StandingWater")
    outline = []
    for i in range(64):
        a = TAU*i/64
        radius = .97+.025*math.sin(5*a)+.015*math.sin(9*a)
        outline.append((math.cos(a)*radius, .82+.78*math.sin(a)*radius))
    pool.loft([[(x,y,z) for x,z in outline] for y in (.002,.014)],["Pool"]*2)
    for r in (.09,.17):
        turned(pool,(.29,0,.46),(0,1,0),[(.014,r-.009),(.020,r),(.014,r+.009)],
               ["Water"]*3,40,True)
    return [body,pool]


def hanging_wire():
    body = Part("HangingWire")
    panel(body,0,2.57,-.11,.11,.33,.16,.018)
    points = [(0,2.51,0),(.065,2.35,.02),(.16,2.12,.06),(.19,1.83,.10),
              (.13,1.52,.12),(-.02,1.22,.09),(-.13,.90,.05),(-.15,.57,.02),
              (-.095,.25,.06),(-.05,.09,.10)]
    flex(body,points,.026,"Rubber")
    for i in range(3):
        flex(body,[points[-1],(-.045+i*.019,.055,.11),(-.064+i*.036,.005,.13+i*.018)],.006,"Oxide")
    return [body]


def collapse():
    import random
    rng = random.Random(73)
    body = Part("Collapse")
    # Interlocking broken slabs and exposed reinforcement span the retired portal.
    def shard(x, h, z, width, height, depth, rake):
        # Broken faces are clipped independently. Tilt around the tunnel axis.
        outline = [(-.50,-.34),(-.31,-.50),(.32,-.46),(.50,-.18),
                   (.44,.37),(.18,.50),(-.39,.41),(-.49,.13)]
        points = [(a+rng.uniform(-.06,.06),b+rng.uniform(-.09,.09)) for a,b in outline]
        rings = []
        angle = math.radians(rake)
        for offset,scale in ((-.50,.82),(-.32,1),(.28,1),(.50,.76)):
            ring = []
            for a,b in points:
                dx, dy = a*width*scale,b*height*scale
                ring.append((x+dx*math.cos(angle)-dy*math.sin(angle),
                             max(0,h+dx*math.sin(angle)+dy*math.cos(angle)),
                             z+(offset+rng.uniform(-.06,.06))*depth))
            rings.append(ring)
        body.loft(rings,["Fracture","Concrete","Fracture","Concrete"])

    # A sheared lintel wedges across two fallen wall panels. Each side of
    # the portal gets its own scree slope and exposed bent reinforcement.
    shard(-.56,1.19,0,1.44,2.85,.61,-19)
    shard(.61,1.06,-.11,1.5,2.81,.72,17)
    shard(.06,2.23,.06,2.58,.71,.69,14)
    for side in (-1,1):
        shard(-.19,1.19,side*.30,2.03,.51,.56,-36)
        shard(.59,.59,side*.44,1.40,.66,.72,26)
        for i in range(18):
            x = rng.uniform(-1.09,1.09)
            z = rng.uniform(.29,.90)
            width = rng.uniform(.24,.66)
            height = rng.uniform(.18,.54)
            h = max(height*.42,(.90-z)*1.22)
            shard(x,h,side*z,width,height,width*.8,rng.uniform(-41,41))
        for x in (-.43,-.23,.09):
            flex(body,[(x,1.45,side*.19),(x+.16,1.29,side*.39),
                       (x+.13,1.03,side*.53),(x+.03,.87,side*.63)],.014,"Oxide")
    return [body]


def lamp(p, name, x, h, z, r):
    """A caged signal lamp: its socket belongs to the case, the lens is its own part."""
    turned(p,(x,h,z),FRONT,[(-.004,r*1.45),(.004,r*1.5),(.009,r*1.3),(.011,r*1.05)],
           ["Iron","Steel","Steel","Iron"],24)
    lens = Part(name,(x,h,z))
    turned(lens,(x,h,z),FRONT,[(.006,r),(.017,r*.97),(.027,r*.75),(.033,r*.35)],["RedLens"]*4,24)
    return lens


def alarm_sensor():
    body = Part("AlarmSensorCase")
    panel(body,0,.13,-.060,-.046,.17,.26,.014,bevel=.003)
    panel(body,0,.13,-.050,.006,.145,.232,.018,bevel=.006)
    # The head turns between two cheeks that stand off the case.
    for side in (-1,1):
        panel(body,side*.056,.10,-.004,.066,.016,.080,.007,"Iron",.002)
        rod(body,(side*.047,.10,.045),(side*.071,.10,.045),.013,"Steel",12)
    for side in (-1,1):
        for yy in (.020,.240):
            bolt(body,side*.070,yy,-.046,.006)
    rod(body,(-.040,.243,-.030),(-.040,.330,-.030),.010,"Iron")
    glow = lamp(body,"AlarmSensorLamp",.0,.200,.006,.021)
    head = Part("AlarmSensorHead",(0,.10,.045))
    turned(head,(-.044,.10,.045),RIGHT,[(0,.026),(.005,.033),(.083,.033),(.088,.026)],
           ["Iron","Enamel","Rolled","Iron"],24)
    turned(head,(0,.10,.045),FRONT,[(.020,.022),(.052,.022),(.056,.025),(.066,.025),(.066,.019),(.054,.017)],
           ["Iron","Iron","Steel","Steel","Iron","RedLens"],24)
    return [body,glow,head]


def alarm_box():
    body = Part("AlarmBoxCase")
    panel(body,0,.21,-.070,-.054,.34,.42,.014,bevel=.004)
    panel(body,0,.21,-.060,.040,.300,.380,.016,bevel=.005)
    # An overlapping door, hinged on the left, in the red of a fire fitting.
    panel(body,.004,.205,.034,.056,.270,.345,.014,"Red",.004)
    panel(body,.004,.105,.052,.060,.205,.095,.008,"Iron",.002)
    for yy in (.090,.320):
        rod(body,(-.143,yy-.028,.046),(-.143,yy+.028,.046),.009,"Steel",12)
    for i in range(4):
        panel(body,.004,.078+i*.018,.057,.063,.165,.007,.0025,"Rolled",.001)
    for side in (-1,1):
        for yy in (.014,.406):
            bolt(body,side*.156,yy,-.054,.007)
    rod(body,(-.070,.398,-.010),(-.070,.520,-.010),.014,"Iron")
    rod(body,(-.070,.396,-.010),(-.070,.420,-.010),.020,"Steel",6)
    glow = lamp(body,"AlarmBoxLamp",.004,.300,.056,.024)
    turned(body,(.146,.215,.0),RIGHT,[(0,.034),(.012,.034),(.017,.028)],["Iron","Steel","Iron"],20)
    lever = Part("AlarmBoxLever",(.170,.215,.0))
    turned(lever,(.160,.215,.0),RIGHT,[(0,.020),(.022,.020),(.026,.014)],["Steel","Rolled","Steel"],16)
    rod(lever,(.172,.222,.0),(.172,.318,.022),.008,"Steel",12)
    rod(lever,(.172,.310,.020),(.172,.362,.032),.015,"Red",14)
    return [body,glow,lever]


def build(factory, size):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    parts = factory()
    objects = [p.finish() for p in parts]
    bpy.context.view_layer.update()
    fixed = [o for o in objects if o.name not in ("WaterDrop","FallingClamp")]
    reports = [asset_audit.audit(fixed,size=size,size_tolerance=.003,budget=20000)]
    for obj in objects:
        if obj not in fixed:
            reports.append(asset_audit.audit([obj], ground=min(v.co.z for v in obj.data.vertices)))
    (WORK / f"{factory.__name__}-audit.json").write_text(json.dumps(reports,indent=2))
    issues = [issue for report in reports for issue in report["issues"]]
    print(factory.__name__, sum(r["triangles"] for r in reports), issues, flush=True)
    if issues:
        raise RuntimeError("Asset audit failed")
    if factory not in (terminal, steam_pipe, broken_cable, hanging_wire, collapse, alarm_sensor, alarm_box):
        collision_proxy(parts[0], objects[0])
    bpy.ops.export_scene.gltf(filepath=str(WORK / f"{factory.__name__}.glb"),
                               export_format="GLB",export_yup=True, export_animations=False)


if __name__ == "__main__":
    WORK.mkdir(exist_ok=True, parents=True)
    requested = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
    for factory,size in ((fan,(.72,.195,.72)),(speaker,(.42,.22,.25)),
                         (terminal,(.51,.19,.39)),(pipe,(.54,.171,.2)),
                         (generator,(1.12,.64,1.02)), (steam_pipe,(1.02,.37,.32)),
                         (broken_cable,None), (hanging_wire,None), (collapse,None),
                         (alarm_sensor,None), (alarm_box,None)):
        if not requested or factory.__name__ in requested:
            build(factory,size)
