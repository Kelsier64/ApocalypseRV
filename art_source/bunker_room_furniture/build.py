"""Build the bunker's loose room furniture in metres. Points are (right, up, forward)."""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".godot/room-furniture-work"
sys.path[:0] = [str(ROOT / "scripts/blender"), str(ROOT / "art_source/bunker_facility_devices")]
import asset_audit
from build import Part, bolt, circle, panel, rod, turned

UP = (0, 1, 0)
RIGHT = (1, 0, 0)


def slab(p, x, h, z, w, height, depth, finish, bevel=.006):
    """Solid box centred on x and z with its underside at h."""
    def ring(y, inset):
        a, b = w/2-inset, depth/2-inset
        c = min(a, b)*.18
        return [(x+a-c,y,z-b),(x-a+c,y,z-b),(x-a,y,z-b+c),(x-a,y,z+b-c),
                (x-a+c,y,z+b),(x+a-c,y,z+b),(x+a,y,z+b-c),(x+a,y,z-b+c)]
    p.loft([ring(h,bevel), ring(h+bevel,0), ring(h+height-bevel,0), ring(h+height,bevel)], [finish]*4)


def tube(p, points, r, finish="Enamel", steps=10):
    """Bent tube with a rounded joint at every point."""
    rings = []
    for i, point in enumerate(points):
        ahead = Vector(points[min(i+1, len(points)-1)]) - Vector(points[max(i-1, 0)])
        rings.append(circle(point, ahead, r, steps))
    p.loft(rings, [finish]*len(rings))


def boards(p, x, h, z, w, depth, thick, count, finish="Wood"):
    each = depth/count
    for i in range(count):
        slab(p, x+(.004 if i % 2 else -.003), h, z-depth/2+each*(i+.5), w, thick, each-.008, finish, .004)


def chair():
    body = Part("SteelChair")
    for side in (-1, 1):
        x = side*.205
        tube(body, [(x,0,.19),(x,.22,.185),(x,.40,.17),(x,.435,.13),(x,.435,-.13),(x,.46,-.17),
                    (x,.60,-.20),(x,.84,-.235)], .012)
        tube(body, [(x,0,-.225),(x,.21,-.18),(x,.43,-.12)], .012)
        for z in (.19, -.225):
            turned(body, (x,0,z), UP, [(0,.016),(.004,.018),(.03,.017),(.034,.013)], ["Rubber"]*4, 10)
    rod(body, (-.205,.14,-.194), (.205,.14,-.194), .009)
    rod(body, (-.205,.17,.187), (.205,.17,.187), .009)
    slab(body, 0, .440, .012, .43, .022, .37, "Rolled", .007)
    # The back is one pressed sheet that bows slightly between the uprights.
    rings = []
    for i in range(9):
        t = i/8*2-1
        bow = -.020*(1-t*t)
        x = t*.212
        rings.append([(x,.63,-.196+bow),(x,.81,-.221+bow),(x,.81,-.231+bow),(x,.63,-.206+bow)])
    body.loft(rings, ["Rolled"]*9)
    return [body]


def bench():
    body = Part("MessBench")
    boards(body, 0, .415, 0, 1.6, .29, .032, 2)
    for x in (-.58, .58):
        for z in (-.115, .115):
            tube(body, [(x,0,z*1.12),(x,.39,z)], .015)
        slab(body, x, .388, 0, .045, .028, .28, "Enamel", .004)
        rod(body, (x,.12,-.125), (x,.12,.125), .010)
    rod(body, (-.58,.12,0), (.58,.12,0), .010)
    return [body]


def table():
    body = Part("MessTable")
    boards(body, 0, .712, 0, 1.8, .74, .034, 5)
    for x in (-.70, .70):
        for z in (-.27, .27):
            tube(body, [(x,0,z*1.12),(x,.69,z)], .019)
        slab(body, x, .682, 0, .055, .032, .68, "Enamel", .004)
        rod(body, (x,.17,-.295), (x,.17,.295), .013)
    for z in (-.25, .25):
        slab(body, 0, .678, z, 1.42, .036, .035, "Enamel", .004)
    rod(body, (-.70,.17,0), (.70,.17,0), .013)
    return [body]


def workbench():
    body = Part("VicedWorkbench")
    boards(body, 0, .846, .02, 1.70, .66, .054, 4)
    for x in (-.77, .77):
        for z in (-.26, .29):
            slab(body, x, 0, z, .07, .846, .07, "Enamel", .006)
        slab(body, x, .13, .015, .045, .05, .50, "Enamel", .004)
    slab(body, 0, .17, .015, 1.60, .026, .54, "Rolled", .005)
    slab(body, 0, .78, .30, 1.50, .066, .03, "Enamel", .004)
    # Drawer pedestal hangs from the bench frame on the left.
    slab(body, -.50, .36, .02, .44, .49, .54, "Enamel", .008)
    for i in range(3):
        h = .445+i*.152
        panel(body, -.50, h, .285, .301, .405, .138, .010, "Rolled")
        rod(body, (-.57,h+.02,.318), (-.43,h+.02,.318), .007)
        for x in (-.565, -.435):
            rod(body, (x,h+.02,.299), (x,h+.02,.319), .006)
    # Tool board stands behind the top on two posts.
    for x in (-.80, .80):
        slab(body, x, .80, -.320, .045, .98, .035, "Enamel", .004)
    panel(body, 0, 1.34, -.326, -.304, 1.62, .80, .015, "Iron")
    def hook(x, h):
        rod(body, (x,h,-.306), (x,h,-.262), .005)
    for i, length in enumerate((.36,.32,.28,.24,.21)):
        x = -.68+i*.085
        hook(x, 1.62)
        slab(body, x, 1.60-length, -.285, .020, length-.02, .010, "Steel", .002)
        for h in (1.60-length, 1.60):
            turned(body, (x,h,-.292), (0,0,1), [(0,.021),(.002,.024),(.012,.024),(.014,.021)], ["Steel"]*4, 12)
    for x, head in ((-.13,.13), (.05,.10)):
        hook(x, 1.60)
        rod(body, (x,1.22,-.283), (x,1.60,-.283), .013, "Wood")
        slab(body, x, 1.58, -.283, head, .045, .036, "Iron", .006)
    hook(.30, 1.60)
    turned(body, (.30,1.47,-.295), (0,0,1), [(0,.125),(0,.137),(.03,.137),(.03,.125)], ["Rubber"]*4, 28, True)
    hook(.58, 1.62)
    slab(body, .58, 1.56, -.284, .38, .05, .022, "Wood", .006)
    slab(body, .60, 1.46, -.284, .33, .10, .003, "Steel", .001)
    # Vise bolted over the right-hand front corner.
    slab(body, .56, .900, .21, .17, .028, .19, "Iron", .006)
    slab(body, .56, .926, .19, .10, .085, .13, "Cast", .012)
    slab(body, .56, 1.004, .155, .165, .045, .040, "Steel", .005)
    slab(body, .56, .950, .315, .15, .098, .040, "Cast", .008)
    rod(body, (.56,.965,.20), (.56,.965,.40), .018)
    rod(body, (.47,.965,.392), (.65,.965,.392), .007)
    # An open tin and a rag-sized tray keep the top from reading as new.
    turned(body, (.12,.900,-.10), UP, [(0,.048),(.004,.050),(.112,.050),(.112,.045),(.012,.044),(.012,.002)],
           ["Oxide"]*6, 18)
    return [body]


def filters():
    body = Part("FilterSkid")
    for z in (-.31, .31):
        slab(body, 0, 0, z, 2.10, .10, .09, "Iron", .008)
    for x in (-.98, 0, .98):
        slab(body, x, .03, 0, .08, .07, .60, "Iron", .006)
    slab(body, 0, .095, 0, 2.02, .016, .66, "Rolled", .004)
    for i, x in enumerate((-.68, 0, .68)):
        turned(body, (x,.105,0), UP, [(0,.225),(.05,.225),(.06,.235),(.10,.255),(1.02,.255),(1.04,.275),
                                      (1.085,.275),(1.10,.262),(1.18,.215),(1.23,.12),(1.24,.05)],
               ["Iron","Iron","Enamel","Enamel","Enamel","Cast","Cast","Enamel","Enamel","Enamel","Enamel"], 32)
        for h in (.42, .86):
            turned(body, (x,h,0), UP, [(0,.254),(.003,.262),(.032,.262),(.035,.254)], ["Steel"]*4, 32)
        for k in range(8):
            a = math.tau*(k+.5)/8
            rod(body, (x+.262*math.cos(a),1.13,.262*math.sin(a)), (x+.262*math.cos(a),1.205,.262*math.sin(a)), .009, "Steel", 6)
        # Riser to the overhead header, then the service face.
        rod(body, (x,1.33,0), (x,1.60,0), .045, "Cast", 16)
        turned(body, (x,1.40,0), UP, [(0,.045),(0,.075),(.022,.075),(.022,.045)], ["Oxide" if i == 1 else "Cast"]*4, 18, True)
        panel(body, x, .66, .235, .262, .17, .11, .008, "Label")
        rod(body, (x,.98,.24), (x,.98,.30), .012)
        turned(body, (x,.98,.292), (0,0,1), [(0,.043),(.004,.047),(.026,.047),(.030,.042)], ["Iron","Steel","Steel","Label"], 20)
        rod(body, (x,.23,.22), (x,.23,.36), .032, "Cast", 14)
        rod(body, (x,.23,.34), (x,.33,.34), .010)
        turned(body, (x,.325,.34), UP, [(0,.052),(.006,.060),(.012,.052),(.006,.045)], ["Oxide"]*4, 20, True)
    turned(body, (-1.02,1.60,0), RIGHT, [(0,.052),(.004,.075),(2.036,.075),(2.04,.052)], ["Iron","Cast","Cast","Iron"], 20)
    turned(body, (-1.00,.23,.36), RIGHT, [(0,.030),(.003,.045),(1.997,.045),(2.0,.030)], ["Iron","Cast","Cast","Iron"], 16)
    for x in (-.34, .34):
        turned(body, (x,1.60,0), RIGHT, [(0,.074),(0,.105),(.05,.105),(.05,.074)], ["Cast"]*4, 20, True)
    return [body]


def emergency():
    body = Part("EmergencyCase")
    center = (0,.09,0)
    panel(body, 0, .09, -.06, -.045, .17, .18, .02, "Iron")
    turned(body, center, (0,0,1), [(-.05,.070),(-.045,.076),(-.015,.076),(-.008,.070),(-.008,.056)],
           ["Enamel","Enamel","Enamel","Rolled","Iron"], 28)
    for i in range(3):
        a = math.pi*i/3
        arc = [(.069*math.cos(t)*math.cos(a), .09+.069*math.cos(t)*math.sin(a), -.012+.069*math.sin(t))
               for t in [math.pi*k/10 for k in range(11)]]
        tube(body, arc, .0035, "Steel", 6)
    rod(body, (0,.16,-.035), (0,.24,-.035), .010, "Iron")
    lens = Part("EmergencyLens")
    turned(lens, center, (0,0,1), [(-.012,.052),(.002,.053),(.026,.045),(.042,.026),(.047,.006)], ["Lens"]*5, 24)
    return [body, lens]


def build(factory, size, budget):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    objects = [part.finish() for part in factory()]
    bpy.context.view_layer.update()
    report = asset_audit.audit(objects, size=size, size_tolerance=.02, budget=budget)
    (WORK / f"{factory.__name__}-audit.json").write_text(json.dumps(report, indent=2))
    print("BUILT", factory.__name__, report["triangles"], report.get("size"), report["issues"], flush=True)
    bpy.ops.export_scene.gltf(filepath=str(WORK / f"{factory.__name__}.glb"),
                              export_format="GLB", export_yup=True, export_animations=False)


WORK.mkdir(exist_ok=True, parents=True)
requested = sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else []
for factory, size, budget in ((chair, None, 4000), (bench, None, 3000), (table, None, 4000),
                              (workbench, None, 9000), (filters, None, 14000), (emergency, None, 4000)):
    if not requested or factory.__name__ in requested:
        build(factory, size, budget)
