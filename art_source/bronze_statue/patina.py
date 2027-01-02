"""Bake object-space stains and edge wear into a shared sRGB atlas in Blender."""
import bpy
import numpy as np

SIZE = 1536
CAST, EDGE, SHADE, HAND, VOID, IRON, STEEL, LIP = range(8)
SLOTS = (0, 0, 0, 1, 0, 2, 2, 0)
HAND_PARTS = {"Palm","Little","Index","Middle","Ring","Thumb"}


def hand_frame(origin,frame):
    global wrist, axes
    wrist, axes = origin, frame


def assign():
    tags = [bpy.data.materials.new("Region"+str(i)) for i in range(len(SLOTS))]
    for obj in bpy.context.scene.objects:
        mesh = obj.data
        name = obj.name.split(".")[0]
        region = CAST
        if name in HAND_PARTS:
            region = HAND
        elif name in {"Lace","Stud","Shoulder board","Buckle","Latch","Boot strap","Collar leaf"}:
            region = EDGE
        elif name in {"Sole","Gaiter","Boot","Belt","Buckle inset","Right cuff","Left cuff"}:
            region = SHADE
        elif name in {"field_pot","Flared brim","field_ladle"}:
            region = IRON
        indices = [p.material_index for p in mesh.polygons]
        mesh.materials.clear()
        for mat in tags:
            mesh.materials.append(mat)
        for p,idx in zip(mesh.polygons,indices):
            tag = region
            if region == IRON and (idx in (1,2) or name=="Flared brim" and p.index//32==3):
                tag = STEEL
            if name == "Hollow face":
                if min(p.vertices) >= 6*24:
                    tag = VOID
                elif min(p.vertices) >= 5*24:
                    tag = LIP
            p.material_index = tag


def atlas(mesh):
    # Each texel stores its 3D position, region and distance to a raised edge.
    mesh.calc_loop_triangles()
    coords = np.array([v.co[:] for v in mesh.vertices],np.float32)
    uv = np.array([x.uv[:] for x in mesh.uv_layers.active.data],np.float32)*SIZE-.5
    normals = np.array([p.normal[:] for p in mesh.polygons])
    owners = {}
    edges = set()
    for p in mesh.polygons:
        for key in p.edge_keys:
            other = owners.setdefault(key,p.index)
            if normals[other]@normals[p.index] < .84:
                edges.add(key)
    pos = np.zeros((SIZE,SIZE,3),np.float32)
    border = np.zeros((SIZE,SIZE),np.float32)
    tags = np.full((SIZE,SIZE),-1,np.int8)
    for tri in mesh.loop_triangles:
        ids = list(tri.vertices)
        xyz = coords[ids]
        pts = uv[list(tri.loops)]
        low = np.maximum(0,np.ceil(pts.min(axis=0)).astype(int))
        high = np.minimum(SIZE-1,np.floor(pts.max(axis=0)).astype(int))
        if np.any(low>high):
            continue
        (a,b),(c,d) = pts[1:]-pts[0]
        det = a*d-b*c
        if abs(det) < 1e-7:
            continue
        y,x = np.mgrid[low[1]:high[1]+1,low[0]:high[0]+1]
        u,v = x-pts[0,0],y-pts[0,1]
        s,t = (u*d-v*c)/det,(v*a-u*b)/det
        valid = (s>=0)&(t>=0)&(s+t<=1)
        if not valid.any():
            continue
        y,x,s,t = y[valid],x[valid],s[valid],t[valid]
        bary = np.stack((1-s-t,s,t),axis=1)
        pos[y,x] = bary@xyz
        tags[y,x] = tri.material_index
        area = tri.area*2
        for i in range(3):
            j,k = (i+1)%3,(i+2)%3
            if tuple(sorted((ids[j],ids[k]))) in edges:
                altitude = area/max(np.linalg.norm(xyz[j]-xyz[k]),1e-7)
                border[y,x] = np.maximum(border[y,x],1-bary[:,i]*altitude/.004)
    used = tags>=0
    return used,pos[used],tags[used],border[used]


def noise(p,scale):
    # Smooth trilinear value noise. Coordinates stay continuous across UV seams.
    grid = np.random.default_rng(205).uniform(-1,1,(64,64,64)).astype(np.float32)
    q = p*scale
    base = np.floor(q)
    f = q-base
    f = f*f*(3-2*f)
    x,y,z = base.astype(np.int32).T
    u,v,w = f.T
    result = np.zeros(len(p),np.float32)
    for i in (0,1):
        for j in (0,1):
            for k in (0,1):
                result += grid[(x+i)%64,(y+j)%64,(z+k)%64]*(u if i else 1-u)*(v if j else 1-v)*(w if k else 1-w)
    return result


def mix(a,b,t):
    return a+(b-a)*t[:,None].clip(0,1)


def palm_lines(points):
    # Three shallow arcs on the palm side, fading before the outside edge.
    u,h,v = points.T
    def arc(mid,curve,slope,center,radius):
        d = v-mid-curve*u*u-slope*u
        return (1-abs(d)/.005).clip(0,1)*(3-3*abs(u-center)/radius).clip(0,1)
    a = arc(.021,2.4,.2,-.009,.054)
    b = arc(.001,-2.1,-.21,-.007,.047)
    c = (1-abs(u-.018-11*(v+.022)**2)/.0045).clip(0,1)*(2-abs(v+.024)*52).clip(0,1)
    return np.maximum.reduce([a,b,c])*(h<-.012)


def paint(p,tag,ridge):
    broad = noise(p,6.5)
    stain = noise(p,23)
    vein = noise(p,76)
    dust = noise(p,198)
    wear = (ridge*(1.3+stain+vein*.72)).clip(0,1)
    # Copper salts bloom in patches. Keep rubbed bronze and dark valleys visible.
    salts = (.76+broad*.56+stain*.43+vein*.36+dust*.29).clip(0,1)
    color = mix(np.array([55,48,39]),np.array([56,94,87]),salts)
    color += (broad*10+stain*13+vein*14+dust*15)[:,None]
    color *= np.where(tag==SHADE,.66,1)[:,None]
    color[tag==EDGE] *= 1.18
    color = mix(color,np.array([150,109,64]),wear*.9)
    color[tag==LIP] = np.array([178,123,72])+(vein[tag==LIP]*48)[:,None]
    color[tag==VOID] = np.array([9,7,6])+(vein[tag==VOID]*7)[:,None]
    metal = (tag==IRON)|(tag==STEEL)
    steel = np.array([29,29,30])+(9*broad+10*stain+14*dust+34*(tag==STEEL))[:,None]
    color[metal] = mix(steel[metal],np.array([129,113,91]),wear[metal]*.68)
    hand = tag==HAND
    local = (p[hand]-np.array(wrist))@np.array(axes)
    u,h,v = local.T
    bright = (v-.065)*9+(u>.095)*.55
    copper = mix(np.array([139,64,40]),np.array([223,137,87]),bright)
    copper += (stain[hand]*13+vein[hand]*15+dust[hand]*12+wear[hand]*22)[:,None]
    copper *= (1-.78*palm_lines(local))[:,None]
    color[hand] = copper
    return color.clip(1,254)/255


def bake(model,work):
    mesh = model.data
    used,p,t,r = atlas(mesh)
    rgba = np.ones((SIZE,SIZE,4),np.float32)
    rgba[:,:,:3] = (.19,.23,.2)
    rgba[used,:3] = paint(p,t,r)
    # Extend the edge pixels under mip filtering.
    for step in range(6):
        for axis,offset in [(0,-1),(0,1),(1,1),(1,-1)]:
            added = np.roll(used,offset,axis)&~used
            rgba[added] = np.roll(rgba,offset,axis)[added]
            used |= added
    tex = bpy.data.images.new("statue_patina",width=SIZE,height=SIZE,alpha=False)
    tex.pixels.foreach_set(rgba.ravel())
    tex.filepath_raw = str(work/"statue_patina.png")
    tex.file_format = "PNG"
    tex.save()
    tex.pack()
    indices = [SLOTS[p.material_index] for p in mesh.polygons]
    mesh.materials.clear()
    for name,metal,rough in [("Verdigris",.29,.76),("Copper",.51,.39),("Black iron",.43,.57)]:
        mat = bpy.data.materials.new(name)
        tree = mat.node_tree
        bsdf = next(n for n in tree.nodes if n.type=="BSDF_PRINCIPLED")
        bsdf.inputs["Metallic"].default_value = metal
        bsdf.inputs["Roughness"].default_value = rough
        node = tree.nodes.new("ShaderNodeTexImage")
        node.image = tex
        tree.links.new(node.outputs["Color"],bsdf.inputs["Base Color"])
        mesh.materials.append(mat)
    for poly,index in zip(mesh.polygons,indices):
        poly.material_index = index
