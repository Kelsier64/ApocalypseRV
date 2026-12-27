"""Build the item storage box: a wartime pressed-steel trunk on wood skids, held shut by webbing.

Dimensions are in the item's own space: metres, +X right, +Y up, origin at the centre of the
1.0 x 0.6 x 0.7 m collider, latches toward -Z. Pass "-- --draft" to skip the bake and export.
"""
from math import cos, pi, sin
from pathlib import Path
import sys

import bpy

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/blender"))
from baked_prop import FINISHES, X, Z, box, finish_asset, lathe, loft, prism, tube  # noqa: E402

bpy.ops.wm.read_factory_settings(use_empty=True)
FINISHES.update({
    "Olive paint": ((.385, .400, .315), .86, 0, .70, (.58, .52, .47)),
    "Old steel": ((.42, .425, .40), .62, .40, .5, (.60, .60, .56)),
    "Webbing": ((.45, .41, .305), .97, 0, 0, (.54, .50, .39)),
    "Skid wood": ((.36, .30, .23), .88, 0, .25, (.50, .41, .30)),
})

HX, HZ, CORNER = .462, .312, .034  # Half size and corner radius of the tub; other parts sit on it.
LID = .010  # The lid's skirt stands this far outside the tub.
STRAP = .335


def ring(offset, y, steps=5):
    """Rounded rectangle around the tub, pushed outward by offset."""
    radius = max(CORNER + offset, .010)
    points = []
    for corner, (sx, sz) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
        for step in range(steps + 1):
            angle = pi/2*(corner + step/steps)
            points.append((sx*(HX + offset - radius) + radius*cos(angle), y, sz*(HZ + offset - radius) + radius*sin(angle)))
    return points


def shell(name, profile, finish):
    loft(name, [ring(offset, y) for y, offset in profile], finish)


def bead(y):
    """Pressed stiffening rib."""
    return [(y - .013, 0), (y - .007, .0055), (y, .0075), (y + .007, .0055), (y + .013, 0)]


def trunk():
    shell("Tub", [(-.268, -.010), (-.262, 0), *bead(-.175), *bead(-.055), (.130, 0)], "Olive paint")
    shell("Lid", [(.106, .009), (.106, .0145), (.118, .0145), (.122, LID), (.252, LID), (.270, .005), (.281, -.007), (.286, -.028),
                  (.286, -.052), (.293, -.062), (.293, -.140)], "Olive paint")
    for z in (-.205, .205):
        box("Skid", (-.450, -.300, z - .045), (.450, -.265, z + .045), "Skid wood", .006)
    for sx in (-1, 1):
        for sz in (-1, 1):
            corner_plate(sx, sz, -.262, -.196, 0)
            corner_plate(sx, sz, .150, .246, LID)
        strap(sx*STRAP)
        latch(sx*.185)
        handle(sx)
        hinge(sx*.185)
    hasp()
    plate()


def corner_plate(sx, sz, low, high, offset):
    """Riveted steel angle wrapped around one corner."""
    leg, radius = .058, CORNER + offset

    def section(out):
        r = radius + out
        cx, cz = HX + offset - radius, HZ + offset - radius
        points = [(cx - leg + radius, cz + r)]
        points += [(cx + r*sin(pi/2*i/5), cz + r*cos(pi/2*i/5)) for i in range(6)]
        return points + [(cx + r, cz - leg + radius)]

    outline = section(.0035) + section(-.002)[::-1]
    loft("Corner plate", [[(sx*x, y, sz*z) for x, z in outline] for y in (low, high)], "Old steel", bevel=.0012, segments=1)
    for y in (low + .016, high - .016):
        rivet((sx*(HX + offset - .046), y, sz*(HZ + offset + .003)), Z*sz)
        rivet((sx*(HX + offset + .003), y, sz*(HZ + offset - .046)), X*sx)


def rivet(at, axis, radius=.0062):
    lathe("Rivet", at, axis, [(-.001, radius), (.0015, radius*.95), (.0032, radius*.6), (.0038, radius*.2)], "Old steel", 8, smooth=70)


def ribbon(name, path, x, width, thick, finish, closed=False):
    """Flat strip along (y, z) points, lying outside the path."""
    count, rings = len(path), []
    for i, (y, z) in enumerate(path):
        before = path[i - 1] if i or closed else path[0]
        after = path[(i + 1) % count] if i < count - 1 or closed else path[-1]
        ty, tz = after[0] - before[0], after[1] - before[1]
        size = (ty*ty + tz*tz)**.5
        ny, nz = tz/size*thick, -ty/size*thick
        rings.append([(x - width/2, y, z), (x + width/2, y, z), (x + width/2, y + ny, z + nz), (x - width/2, y + ny, z + nz)])
    loft(name, rings, finish, closed=closed, smooth=50)


def strap(x):
    side, skirt = HZ + .0085, HZ + .0150
    front = [(-.250, -side), (-.055, -side), (.090, -side), (.106, -skirt), (.250, -skirt), (.272, -skirt + .006), (.285, -skirt + .022),
             (.290, -skirt + .050), (.2935, -skirt + .085)]
    path = front + [(y, -z) for y, z in front[::-1]] + [(-.2705, side - .020), (-.2705, -side + .020)]
    ribbon("Strap", path, x, .046, .0038, "Webbing", closed=True)
    # The free end runs through the buckle and hangs below it.
    face = side + .0035
    ribbon("Strap end", [(-.118, -face - .009), (-.085, -face - .004), (-.040, -face - .001), (.010, -face - .002), (.040, -face)],
           x + .002, .044, .0036, "Webbing")
    ribbon("Keeper", [(-.032, -face - .004), (-.018, -face - .004)], x, .054, .0035, "Webbing")
    w, low, high, z = .031, .018, .066, -face - .005
    tube("Buckle", [(x - w, low, z), (x + w, low, z), (x + w, high, z), (x - w, high, z)], .0036, "Old steel", 8, closed=True, side=Z)
    tube("Buckle bar", [(x - w, .042, z), (x + w, .042, z)], .0030, "Old steel", 8, side=Z)
    tube("Buckle tongue", [(x, .042, z - .003), (x, .012, z - .005)], .0024, "Old steel", 6)


def latch(x):
    """Over-centre draw latch: lever on the tub, wire bail, hook on the lid."""
    face = -HZ
    box("Latch base", (x - .024, -.030, face - .004), (x + .024, .076, face + .002), "Old steel", .0015)
    prism("Latch lever", [(-.034, face - .017), (-.026, face - .020), (.030, face - .012), (.062, face - .015), (.062, face - .004),
                          (.020, face - .004), (-.022, face - .013)], x - .017, x + .017, "Old steel", .0016)
    lathe("Latch pin", (x - .023, .054, face - .011), X, [(0, .0045), (.046, .0045)], "Old steel", 10)
    lid = face - LID
    box("Hook plate", (x - .021, .142, lid - .0035), (x + .021, .192, lid + .002), "Old steel", .0012)
    prism("Hook", [(.146, lid - .002), (.164, lid - .002), (.176, lid - .013), (.170, lid - .016), (.156, lid - .010)], x - .012, x + .012,
          "Old steel", .001)
    tube("Bail", [(x - .021, .054, face - .013), (x - .021, .160, lid - .010), (x + .021, .160, lid - .010), (x + .021, .054, face - .013)],
         .0028, "Old steel", 6, side=Z)
    for sx in (-.012, .012):
        rivet((x + sx, .184, lid - .003), -Z, .0045)


def hasp():
    lid, face = -HZ - LID, -HZ
    box("Hasp plate", (-.024, .150, lid - .0035), (.024, .210, lid + .002), "Old steel", .0012)
    box("Hasp", (-.017, .012, lid - .0085), (.017, .152, lid - .0045), "Old steel", .0012)
    lathe("Hasp pin", (-.024, .152, lid - .006), X, [(0, .0052), (.048, .0052)], "Old steel", 10)
    box("Staple plate", (-.024, .010, face - .012), (.024, .068, face + .002), "Old steel", .0012)
    tube("Staple", [(0, .026 + .013*(1 - cos(pi*i/6)), lid - .004 - .016*sin(pi*i/6)) for i in range(7)], .0032, "Old steel", 8)
    for sx in (-.015, .015):
        rivet((sx, .200, lid - .003), -Z, .0048)


def plate():
    """Blank data plate between the ribs."""
    face = -HZ
    box("Data plate", (-.062, -.140, face - .003), (.062, -.088, face + .002), "Old steel", .0012)
    box("Data field", (-.048, -.130, face - .0042), (.048, -.098, face), "Old steel", .0008)
    for x in (-.055, .055):
        rivet((x, -.114, face - .0028), -Z, .0040)


def handle(side):
    """Drop handle that hangs flat against the end."""
    face, hang = HX, HX + .0225
    low, high = sorted((side*(face - .002), side*(face + .004)))
    box("Handle plate", (low, .024, -.112), (high, .092, .112), "Old steel", .0015)
    for z in (-.086, .086):
        low, high = sorted((side*(face + .002), side*(hang + .008)))
        box("Handle lug", (low, .050, z - .013), (high, .074, z + .013), "Old steel", .003)
        rivet((side*(face + .003), .036, z), X*side, .0052)
    for z in (-.040, .040):
        rivet((side*(face + .003), .058, z), X*side, .0052)
    tube("Handle bail", [(side*hang, .062, -.086), (side*hang, -.012, -.086), (side*hang, -.026, -.072), (side*hang, -.026, .072),
                         (side*hang, -.012, .086), (side*hang, .062, .086)], .0060, "Old steel", 8)
    lathe("Grip", (side*hang, -.026, -.062), Z, [(0, .0100), (.006, .0125), (.062, .0135), (.118, .0125), (.124, .0100)], "Skid wood", 14)


def hinge(x):
    lid = HZ + LID
    box("Hinge leaf", (x - .040, .040, HZ - .002), (x + .040, .104, HZ + .004), "Old steel", .0012)
    box("Hinge leaf", (x - .040, .124, lid - .002), (x + .040, .180, lid + .0035), "Old steel", .0012)
    lathe("Hinge barrel", (x - .042, .113, HZ + .019), X, [(0, .0075), (.084, .0075)], "Old steel", 12)
    for sx in (-.024, .024):
        rivet((x + sx, .062, HZ + .003), Z)
        rivet((x + sx, .160, lid + .003), Z)


finish_asset("item_box", trunk, 1024, 12000, ROOT / "assets/models/item_box", ROOT / ".godot/art-work/item_box", "--draft" in sys.argv)
