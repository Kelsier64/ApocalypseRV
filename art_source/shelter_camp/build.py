"""Build the bedding, luggage and blanket screen of the relay stations' halls. Points are (right, up, forward)."""
import json
import math
import sys
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / ".godot/shelter-camp-work"
sys.path[:0] = [str(ROOT / "scripts/blender"), str(ROOT / "art_source/bunker_facility_devices")]
import asset_audit
from build import Part, rod, turned

UP = (0, 1, 0)
RIGHT = (1, 0, 0)


def slab(p, x, h, z, w, height, depth, finish, bevel=.006, corner=.18):
    """Solid box centred on x and z with its underside at h."""
    def ring(y, inset):
        a, b = w/2-inset, depth/2-inset
        c = min(a, b)*corner
        return [(x+a-c,y,z-b),(x-a+c,y,z-b),(x-a,y,z-b+c),(x-a,y,z+b-c),
                (x-a+c,y,z+b),(x+a-c,y,z+b),(x+a,y,z+b-c),(x+a,y,z-b+c)]
    p.loft([ring(h,bevel), ring(h+bevel,0), ring(h+height-bevel,0), ring(h+height,bevel)], [finish]*4)


def drape(t, u):
    """Folds that open towards the hem. t runs along the rail, u from the rail down."""
    return u*(.030*math.sin(t*19+.6) + .016*math.sin(t*43+2.1)) + .008*math.sin(t*7)


def screen():
    frame = Part("BlanketScreen")
    for x in (-.86, .86):
        rod(frame, (x,.018,-.25), (x,.018,.25), .018, "Enamel")
        rod(frame, (x,.03,0), (x,1.76,0), .016, "Enamel")
    rod(frame, (-.876,1.76,0), (.876,1.76,0), .016, "Enamel")
    rod(frame, (-.86,.32,0), (.86,.32,0), .010, "Enamel")
    # One blanket thrown over the rail, longer on the room side.
    count, steps, half, thick = 44, 9, .80, .009
    rings = []
    for i in range(count+1):
        t = i/count*2-1
        x = t*half
        front_hem = .40+.035*math.sin(t*2.3+.4)
        back_hem = .98+.05*math.sin(t*1.7+1.9)
        outer, inner = [], []
        for j in range(steps+1):
            u = 1-j/steps
            y = 1.775-(1.775-front_hem)*u
            z = .024+.012*u+drape(t, u)*.9+.020*u
            outer.append((x, y, z+thick))
            inner.append((x, y-(.0 if j < steps else thick), z))
        back_outer, back_inner = [], []
        for j in range(steps+1):
            u = j/steps
            y = 1.775-(1.775-back_hem)*u
            z = -.024-.012*u-drape(t+.7, u)*.55-.016*u
            back_outer.append((x, y, z-thick))
            back_inner.append((x, y-(.0 if j else thick), z))
        rings.append(outer+[(x,1.791,.010),(x,1.791,-.010)]+back_outer+back_inner[::-1]+inner[::-1])
    frame.loft(rings, ["Blanket"]*(count+1))
    return [frame]


def bedroll():
    body = Part("Bedroll")
    # A thin pad straight on the floor.
    count = 26
    rings = []
    for i in range(count+1):
        t = i/count*2-1
        x = t*.93
        edge = min(1, (1-abs(t))*9+.35)
        half = .34*(.94+.06*edge)+.006*math.sin(t*11)
        top = .065*edge+.006*math.sin(t*8+1)
        rings.append([(x,0,-half),(x,top*.6,-half-.012),(x,top,-half+.035),(x,top+.004,0),
                      (x,top,half-.035),(x,top*.6,half+.012),(x,0,half)])
    body.loft(rings, ["Ticking"]*(count+1))
    # The blanket is pushed back in ridges near the shoulder and spills on the floor at one side.
    rings = []
    count = 40
    for i in range(count+1):
        s = i/count
        x = .90-1.28*s
        ridge = max(0, (s-.62)/.38)
        lift = .080+.050*ridge*(.5+.5*math.sin(s*47))+.010*math.sin(s*13)
        near = .39+.05*math.sin(s*6+.5)+.04*ridge
        far = .36+.02*math.sin(s*9)
        body_line = [(-far,.002),(-far+.012,.045),(-.31,lift*.93),(-.16,lift+.012*math.sin(s*17)),
                     (0,lift+.016*math.sin(s*11+1)),(.16,lift+.012*math.sin(s*21+2)),(.30,lift*.95),
                     (near-.03,.040),(near,.002)]
        rings.append([(x,y+.010,z) for z,y in body_line]+[(x,max(0,y-.004),z*.985) for z,y in reversed(body_line)])
    body.loft(rings, ["Blanket"]*(count+1))
    # Rolled coat for a pillow.
    turned(body, (-.72,.135,-.25), (0,0,1), [(0,.030),(.012,.062),(.07,.075),(.25,.079),(.43,.074),(.488,.060),(.50,.030)],
           ["Coat"]*7, 18)
    for z in (-.12, .13):
        turned(body, (-.72,.135,z), (0,0,1), [(0,.078),(.003,.083),(.022,.083),(.025,.078)], ["Strap"]*4, 18)
    return [body]


def case(p, x, h, z, w, height, depth, finish):
    """A suitcase standing on its long edge, handle up."""
    slab(p, x, h, z, w, height, depth, finish, .018, .30)
    for edge in (-.5, .5):
        # Pressed rims either side of the opening seam.
        slab(p, x, h+.006, z+edge*.028, w+.008, height-.012, .008, "Strap", .003, .3)
    for side in (-1, 1):
        slab(p, x+side*w*.31, h+height-.004, z, .045, .010, .050, "Zinc", .002)
        slab(p, x+side*w*.31, h+height*.52, z+depth/2-.003, .034, height*.46, .007, "Strap", .002)
    rod(p, (x-.062,h+height-.004,z), (x-.062,h+height+.030,z), .006, "Zinc", 8)
    rod(p, (x+.062,h+height-.004,z), (x+.062,h+height+.030,z), .006, "Zinc", 8)
    rod(p, (x-.070,h+height+.030,z), (x+.070,h+height+.030,z), .010, "Strap", 8)


def luggage():
    body = Part("Luggage")
    case(body, -.20, 0, -.13, .62, .42, .17, "Hide")
    case(body, -.12, 0, .075, .50, .35, .15, "Fibre")
    # A tied canvas holdall slumped beside them.
    rings = []
    count = 20
    for i in range(count+1):
        t = i/count*2-1
        swell = (1-abs(t)**3.2)**.5 if abs(t) < 1 else 0
        r = .03+.115*swell+.006*math.sin(t*13)
        cx, z = .33, -.02+t*.27
        ring = []
        for k in range(16):
            a = math.tau*k/16
            y = r*1.02+r*math.sin(a)*(.86 if math.sin(a) < 0 else 1.0)
            ring.append((cx+1.12*r*math.cos(a), max(.0, y-.02*swell), z))
        rings.append(ring)
    body.loft(rings, ["Coat"]*(count+1))
    return [body]


def build(factory, budget):
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    objects = [part.finish() for part in factory()]
    for item in objects:
        cloth = {i for i, slot in enumerate(item.data.materials) if slot.name in ("Blanket", "Ticking", "Coat")}
        for face in item.data.polygons:
            face.use_smooth = face.material_index in cloth and len(face.vertices) == 4
    bpy.context.view_layer.update()
    report = asset_audit.audit(objects, size=None, size_tolerance=.02, budget=budget)
    (WORK / f"{factory.__name__}-audit.json").write_text(json.dumps(report, indent=2))
    print("BUILT", factory.__name__, report["triangles"], report.get("size"), report["issues"], flush=True)
    bpy.ops.export_scene.gltf(filepath=str(WORK / f"{factory.__name__}.glb"),
                              export_format="GLB", export_yup=True, export_animations=False)


WORK.mkdir(exist_ok=True, parents=True)
for factory, budget in ((screen, 6000), (bedroll, 5000), (luggage, 4000)):
    build(factory, budget)
