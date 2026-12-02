"""Rebuild the editable Blender master and temporary glTF inputs for bake_am5.gd.

Run with Blender -b --python build_am5.py. Rerun bake_am5.gd with the Godot
headless runner afterwards. All drawing coordinates are in millimetres in the
workbench part frame (x, board depth, height). Scene units are metres.
"""
from pathlib import Path
from math import cos, sin, pi, hypot
import json
import tempfile

import bmesh
import bpy
from mathutils import Matrix, Vector

BASE = Path(__file__).resolve().parent
STAGE = Path(tempfile.gettempdir()) / 'BenchMacroAM5'
STAGE.mkdir(exist_ok=True)
PREFIX = 'BenchMacro'
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.length_unit = 'MILLIMETERS'
scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.color_type = 'MATERIAL'
bpy.context.preferences.filepaths.save_version = 0


def material(name, srgb, metal, roughness):
    def linear(c):
        c /= 255
        return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4
    rgb = tuple(linear(int(srgb[i:i+2], 16)) for i in (0, 2, 4)) + (1.0,)
    m = bpy.data.materials.new(PREFIX + ' ' + name)
    m.diffuse_color = rgb
    m.use_nodes = True
    sh = m.node_tree.nodes.get('Principled BSDF')
    sh.inputs['Base Color'].default_value = rgb
    sh.inputs['Metallic'].default_value = metal
    sh.inputs['Roughness'].default_value = roughness
    return m


pcb = material('Solder mask', '225E50', .16, .49)
laminate = material('Substrate laminate', '497864', .10, .58)
nickel = material('Lapped nickel', 'B9BFC2', .66, .36)
edge_metal = material('Machined nickel edge', 'C6CCD0', .77, .25)
pedestal = material('IHS foot', '899193', .69, .39)
gold = material('Gold flash', 'DBB163', .61, .34)
ceramic = material('Ceramic dielectric', '96764F', .15, .53)
tin = material('Tin termination', 'B5B1A0', .61, .34)
lcp = material('Socket moulding', '373C3E', .06, .64)
well = material('Contact carrier', '514C40', .17, .52)
insert = material('Moulded recess', '282C30', .09, .59)
steel = material('Zinc nickel steel', '8C969B', .62, .33)
bright = material('Tool cut steel', 'AAB1B6', .68, .30)
black = material('Black anodized aluminium', '3B4651', .48, .44)
slate = material('Graphite brushed face', '55616D', .54, .41)
cut = material('Diamond cut facet', '9BA9B1', .64, .31)
fins = material('Extrusion fins', '394550', .47, .45)
bore = material('Recessed driver', '313941', .30, .56)

GROUPS = {}
GROUP = None


def begin(key):
    global GROUP
    GROUP = bpy.data.collections.new(PREFIX + ' ' + key)
    scene.collection.children.link(GROUP)
    GROUPS[key] = GROUP


def vertex(x, d, h):
    return x * .001, -d * .001, h * .001


def solid(name, levels, wall_materials, bottom=None, top=None):
    """A closed shell with actual stepped, beveled or tapered side faces."""
    n = len(levels[0]); rings = len(levels)
    assert n > 2 and rings >= 2 and all(len(row) == n for row in levels)
    faces = [tuple(range(n))]
    mats = [bottom or wall_materials[0]]
    for k, m in enumerate(wall_materials):
        for i in range(n):
            j = (i + 1) % n
            faces.append((k*n+i, k*n+j, (k+1)*n+j, (k+1)*n+i)); mats.append(m)
    faces.append(tuple(range((rings-1)*n, rings*n))); mats.append(top or wall_materials[-1])
    mesh = bpy.data.meshes.new(PREFIX + ' ' + name)
    mesh.from_pydata([vertex(*p) for row in levels for p in row], [], faces)
    slots = list(dict.fromkeys(mats))
    for m in slots:
        mesh.materials.append(m)
    for poly, m in zip(mesh.polygons, mats):
        poly.material_index = slots.index(m)
    bm = bmesh.new(); bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh); bm.free(); mesh.update()
    ob = bpy.data.objects.new(mesh.name, mesh); GROUP.objects.link(ob)
    return ob


def flat(poly, h):
    return [(x, d, h) for x, d in poly]


def plate(name, poly, low, high, m, top=None):
    return solid(name, [flat(poly, low), flat(poly, high)], [m], top=top)


def rect(x, d, w, l, corner=0):
    x0=x-w/2; x1=x+w/2; d0=d-l/2; d1=d+l/2; c=corner
    if c == 0:
        return [(x0,d0), (x1,d0), (x1,d1), (x0,d1)]
    return [(x0+c,d0),(x1-c,d0),(x1,d0+c),(x1,d1-c),(x1-c,d1),(x0+c,d1),(x0,d1-c),(x0,d0+c)]


def ring(x, d, r, n=36):
    return [(x+cos(i*2*pi/n)*r,d+sin(i*2*pi/n)*r) for i in range(n)]


def rotate(p, k):
    x,d = p
    return [(x,d),(-d,x),(-x,-d),(d,-x)][k % 4]


def profile_round(poly, radius):
    """Small real plan fillets on the IHS lobes and moulded components."""
    points=[]
    for i, (x,d) in enumerate(poly):
        ax,ad=poly[i-1]; bx,bd=poly[(i+1)%len(poly)]
        dist_a=hypot(ax-x, ad-d); dist_b=hypot(bx-x,bd-d)
        t=min(radius,dist_a*.28,dist_b*.28)
        a=(x+(ax-x)*t/dist_a, d+(ad-d)*t/dist_a)
        b=(x+(bx-x)*t/dist_b, d+(bd-d)*t/dist_b)
        for f in (0, .5, 1):
            points.append(((1-f)**2*a[0]+2*(1-f)*f*x+f*f*b[0],(1-f)**2*a[1]+2*(1-f)*f*d+f*f*b[1]))
    return points


def scaled(poly, f):
    return [(x*f,d*f) for x,d in poly]


def make_cpu():
    begin('ryzen_7700x')
    # The CPU's clipped corner and both engagement notches match the board keys.
    outline=[(-16,20),(20,20),(20,10),(18.2,10),(18.2,6),(20,6),(20,-20),(-20,-20),(-20,6),(-18.2,6),(-18.2,10),(-20,10),(-20,16)]
    solid('AM5 fibre substrate', [flat(outline,-3.25),flat(outline,-2.83),flat(outline,-1.85)], [laminate,pcb])
    edge=[(-14,14),(-12,18.4),(-6,18.4),(-4,14),(4,14),(6,18.4),(12,18.4)]
    cap=profile_round([rotate(p,-i) for i in range(4) for p in edge], .85)
    solid('Eight foot nickel heat spreader', [flat(scaled(cap,.965),-1.85),flat(scaled(cap,.965),-.90),flat(cap,-.53),flat(cap,2.86),flat(scaled(cap,.965),3.50)], [pedestal,pedestal,nickel,edge_metal],top=nickel)
    plate('A1 index', [(-18,15.5),(-18,12.5),(-15,15.5)], -1.85,-1.70,gold)
    for side in range(4):
        # SMDs in the four IHS recesses. End terminations are visible from above.
        for j, along in enumerate((-2.05,0,2.05)):
            body = [rotate(p,side) for p in rect(along,16.4,1.22,2.26,.14)]
            plate(f'SMD {side}-{j}',body,-1.85,-.78,ceramic)
            for k, delta in enumerate((-.90,.90)):
                end=[rotate(p,side) for p in rect(along,16.4+delta,1.30,.43,.07)]
                plate(f'SMD terminal {side}-{j}-{k}',end,-1.84,-.70,tin)


def make_socket():
    begin('socket_body')
    base=rect(0,0,50,51,2.25)
    solid('Moulded socket base',[flat(scaled(base,.969),-1.8),flat(base,-1.04),flat(base,1.10),flat(scaled(base,.992),1.36)],[lcp,lcp,lcp])
    carrier=rect(0,0,36,37,1.24)
    solid('LGA contact carrier',[flat(carrier,1.36),flat(carrier,2.25),flat(scaled(carrier,.987),2.51)],[insert,well],top=well)
    # The original contact grid leaves a small exposed central no-land island.
    plate('Central island',rect(0,0,5.9,7.5,.55),2.51,2.54,insert)
    for i in range(3):
        plate('Island tooling rib '+str(i),rect(0,(i-1)*1.9,4.9,.65,.16),2.54,2.68,lcp)
    for side in (-1,1):
        # Three distinct guide shoes leave the CPU and every spring contact exposed.
        shoe=[(20.1,-18.4),(20.75,-20.6),(23.0,-20.6),(23.7,-18.8),(23.7,-11.6),(22.75,-10.4),(20.1,-10.4)]
        for end in (-1,1):
            s=[(x*side,d*end) for x,d in shoe]; cx=21.9*side; cd=-15.5*end
            inset=[(cx+(x-cx)*.90,cd+(d-cd)*.972) for x,d in s]
            solid(f'Corner guide {side} {end}',[flat(s,1.36),flat(s,4.66),flat(inset,5.05)],[lcp,lcp])
        guide=[(18.4,6.3),(20.45,6.3),(21.8,7.0),(21.8,9.1),(20.45,9.7),(18.4,9.7)]
        s=[(x*side,d) for x,d in guide]
        solid(f'CPU key {side}',[flat(s,1.36),flat(s,4.97),flat([(x+.22*side,d) for x,d in s],5.5)],[lcp,steel])
        # Fixed hinge bearings are below and behind the separate moving plate.
        s=rect(12.5*side,-23.2,9.8,3.8,.72)
        solid(f'Hinge saddle {side}',[flat(s,1.36),flat(s,3.48),flat([(x,-23.2+(d+23.2)*.71) for x,d in s],4.8)],[steel,bright])
        plate(f'End abutment {side}',rect(8.8*side,22.7,9.9,2.9,.61),1.36,3.02,lcp)
    triangle=[(-20.4,20.4),(-16.8,20.4),(-20.4,16.8)]
    plate('A1 pocket guide',triangle,1.36,5.5,lcp)
    anchor=[(-24.55,24.65),(-18.8,24.65),(-24.55,18.9)]
    plate('A1 index moulding',anchor,1.36,5.48,lcp)
    plate('A1 gold index',[(-24.2,24.4),(-19.8,24.4),(-24.2,20.0)],5.48,5.825,gold)


def make_contact():
    begin('socket_contact')
    # Cantilever spring, in its own mesh so Godot can instance the full array.
    # Contacts change lay across the centre line and finish at the old pin height.
    ribbon=[(-.295,-.14),(-.22,-.15),(.03,-.09),(.21,.025),(.255,.10),(.21,.145),(.12,.105),(-.06,.005),(-.26,-.055)]
    low=[(x,d,-.15+.255*(x+.295)/.55) for x,d in ribbon]
    solid('LGA gold spring',[low,[(x,d,h+.027) for x,d,h in low]],[gold])


def screw_head(name,x,d,low,r):
    # Six-lobed internal drive with a real recessed floor, chamfer and bright lip.
    n=48
    outer=ring(x,d,r,n)
    drive=[(x+(r*.41+r*.075*cos(6*i*2*pi/n))*cos(i*2*pi/n),d+(r*.41+r*.075*cos(6*i*2*pi/n))*sin(i*2*pi/n)) for i in range(n)]
    solid(name,[flat(outer,low),flat(outer,low+.50),flat(ring(x,d,r*.91,n),low+.78),flat(drive,low+.78),flat(drive,low+.25)], [steel,bright,steel,bore],top=bore)


def make_brackets():
    begin('retention_brackets')
    for side in (-1,1):
        path=[(-25.5,-2.3),(-24,-4.25),(-17.5,-4.25),(-14.4,-2.55),(-6.6,-2.55),(-4.4,-3.6),(4.4,-3.6),(6.6,-2.55),(14.4,-2.55),(17.5,-4.25),(24,-4.25),(25.5,-2.3),(25.5,2.3),(24,4.25),(17.5,4.25),(14.6,2.7),(6,2.7),(4.1,4.25),(-4.1,4.25),(-6,2.7),(-14.6,2.7),(-17.5,4.25),(-24,4.25),(-25.5,2.3)]
        shape=[(x,(38+d)*side) for x,d in profile_round(path,.65)]
        upper=[(x*.987,(38+(d*side-38)*.87)*side) for x,d in shape]
        solid(f'Clip rail {side}',[flat(shape,0),flat(shape,3.95),flat(upper,4.52)],[insert,lcp])
        hook=rect(0,39.2*side,7.7,4.75,.64)
        inner=rect(0,38.9*side,6.35,3.95,.42)
        solid(f'Cooler hook {side}',[flat(inner,4.52),flat(inner,5.23),flat(hook,5.63),flat(hook,6.28)],[lcp,lcp,lcp])
        for x in (-20.5,20.5):
            plate(f'Screw collar {x} {side}',ring(x,38*side,3.1),4.52,5.24,lcp)
            screw_head(f'Bracket drive {x} {side}',x,38*side,5.24,2.7)


def make_lever():
    begin('socket_lever')
    # This 1.88 mm nickel wire is an editable swept mesh with 13 path stations.
    # Its curled fingertip ends at the existing Godot pinch point (0,3,+18).
    with bpy.data.libraries.load(str(BASE / 'BenchMacro_Lever.blend')) as (_, target):
        target.objects = ['BenchMacroFormedLever']
    arm = target.objects[0]
    GROUP.objects.link(arm)
    arm.data.materials.clear(); arm.data.materials.append(bright)
    # Forged eccentric lobe on the cross-shaft. Sections run along the hinge axis.
    sections = []
    for x, r, offset in [(5.15,1.04,0), (5.65,1.46,.20), (9.55,1.46,.20), (10.05,1.04,0)]:
        sections.append([(x,-21 + r*cos(i*2*pi/24),-2.5 + offset + r*sin(i*2*pi/24)) for i in range(24)])
    solid('Eccentric shaft lobe',sections,[steel,bright,steel])


def make_vrm():
    begin('vrm_banks')
    def bank(index, length, width):
        # Local u follows each VRM row, v points towards the socket-side fins.
        def map_points(pts):
            return [(-90+v,-83+u) if index==0 else (-38+u,-130+v) for u,v in pts]
        def levels(outlines,heights):
            return [flat(map_points(pts),h) for pts,h in zip(outlines,heights)]
        def name(s): return ('Rear ' if index==0 else 'Top ') + s
        u=length*.5; v=width*.5
        base=[(-u,-v+3.4),(-u+4.7,-v),(u-8,-v),(u,-v+6),(u,v-3.0),(u-3.3,v),(-u+4.8,v),(-u,v-4.6)]
        solid(name('VRM extrusion plinth'),levels([base,base],[3.5,8.3]),[black])
        profile=[(-u+.4,-v+4.1),(-u+5,-v+.4),(u-8.4,-v+.4),(u-.65,-v+6.4),(u-.65,-.45),(u-13.4,2.0),(-u+9.0,2.0),(-u+.4,.20)]
        inset=[(a*.972,-v+1.0+(b+v-.4)*.82) for a,b in profile]
        solid(name('armoured spine'),levels([profile,profile,inset],[8.3,19.65,23.55]),[black,slate],top=slate)
        # Interrupted longitudinal fins leave deep open air channels, with
        # stepped lead-in ramps instead of a stripe drawn on a solid block.
        channel_spans=[(-u+5.5,-u*.25-2),(-u*.25+.5,u*.42-2),(u*.42+.5,u-4.8)]
        for j in range(4):
            axis=3.45+j*(v-4.45)/3
            top_h=24.05-j*.95
            for k,(a,b) in enumerate(channel_spans):
                a+=j*.68 if k==0 else j*.48
                b-=j*.46 if k==2 else -j*.48
                w=1.45
                bottom=[(a,axis-w/2),(b,axis-w/2),(b,axis+w/2),(a,axis+w/2)]
                shoulder=[(a+.5,axis-w/2),(b-.55,axis-w/2),(b-.55,axis+w/2),(a+.5,axis+w/2)]
                crown=[(a+4.3,axis-.46),(b-3.5,axis-.46),(b-3.5,axis+.46),(a+4.3,axis+.46)]
                solid(name(f'fin {j+1}.{k+1}'),levels([bottom,shoulder,crown],[8.3,top_h-3.4,top_h]),[fins,slate],top=cut if j==0 else slate)
        # Two directional panels share a diagonal joint exposing the black trough.
        split=u*.04
        end=u-8.9
        panels=[[(-end+2,-v+2.4),(split-3.0,-v+2.4),(split-8.2,-.15),(-end+5,-.15),(-end,-2.7),(-end,-v+5.5)],[(split-.5,-v+2.4),(end-2.8,-v+2.4),(end,-v+4.3),(end,-2.15),(end-4.1,-.15),(split-5.65,-.15)]]
        for k,panel in enumerate(panels):
            cx=sum(x for x,y in panel)/len(panel); cy=sum(y for x,y in panel)/len(panel)
            top_poly=[(cx+(x-cx)*.993,cy+(y-cy)*.93) for x,y in panel]
            solid(name(f'milled panel {k+1}'),levels([panel,top_poly],[23.55,24.20]),[cut],top=slate if k==0 else black)
    bank(0,121,26); bank(1,75,24)


def export():
    # The master is laid out like a workbench. Each exported mesh uses its
    # original functional origin, so the runtime needs no compensating rotation.
    staging={'ryzen_7700x':(39,-76,4), 'socket_body':(-34,-74,5.4), 'retention_brackets':(-34,-74,5.4), 'vrm_banks':(0,0,0), 'socket_contact':(65,-35,0), 'socket_lever':(-63,-74,18)}
    for key,collection in GROUPS.items():
        delta=Vector(vertex(*staging[key]))
        for ob in collection.objects: ob.location += delta
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                space=area.spaces.active; space.clip_start=.0001
                space.region_3d.view_distance=.21
                space.region_3d.view_location=(-.018,.083,.008)
                space.region_3d.view_rotation=Vector((-.5,.65,-1)).to_track_quat('-Z','Y')
                space.shading.color_type='MATERIAL'; space.overlay.show_floor=False
    bpy.ops.wm.save_as_mainfile(filepath=str(BASE/'BenchMacro_AM5.blend'),compress=True)
    for key,collection in GROUPS.items():
        bpy.ops.object.select_all(action='DESELECT')
        objects=list(collection.objects)
        for ob in objects:
            ob.location=(0,0,0); ob.select_set(True)
        bpy.context.view_layer.objects.active=objects[0]
        bpy.ops.object.join()
        ob=bpy.context.view_layer.objects.active; ob.name=PREFIX+'_'+key
        bpy.ops.export_scene.gltf(filepath=str(STAGE/(key+'.glb')),export_format='GLB',use_selection=True,export_yup=True,export_cameras=False,export_lights=False,export_animations=False)
    print('HEADLESS '+json.dumps({'master':str(BASE/'BenchMacro_AM5.blend'),'staging':str(STAGE),'assets':list(GROUPS)}))


make_cpu(); make_socket(); make_contact(); make_brackets(); make_vrm(); make_lever(); export()
