"""Build the front-I/O teaching specimens. Run with blender_rt_headless, preloading
geo,sweep,audit,blockout. Dimensions are display millimetres, not 1:1 PC parts.
X is pin pitch, +Y is away from the user, +Z is up. The loose plug mates at y=0.
The source assemblies retain separately named parts; the runtime has one mesh per item.
"""
import hashlib
import json
import math
import tempfile
from pathlib import Path

import bpy
from mathutils import Matrix, Vector

GEO = K.dsh_geo_api
SWEEP = K.dsh_sweep_api
AUDIT = K.dsh_audit_api
SOURCE = Path(__file__).resolve().parent
STAGE = Path(tempfile.gettempdir()) / 'IOMacro_work'
STAGE.mkdir(parents=True, exist_ok=True)
PREFIX = 'IOMacro_'
PITCH = 20.32
# Fit Godot's fixed hit boxes. The far row starts at 1; close row ends in a key.
JFP_GRID = [(2*c+r+1, (c-2)*PITCH, (0.5-r)*PITCH) for c in range(5) for r in range(2)]
assert [p for p, x, y in JFP_GRID if p != 10] == list(range(1, 10))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.context.scene.unit_settings.system = 'METRIC'


def material(name, hex_color, metal, rough):
    value = [int(hex_color[i:i+2], 16)/255 for i in (0,2,4)]
    rgb = [(v/12.92 if v <= .04045 else ((v+.055)/1.055)**2.4) for v in value]
    mat = bpy.data.materials.new(PREFIX + name)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = mat.diffuse_color
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = rough
    return mat


NYLON = material('Graphite PBT', '333b41', .09, .43)
DARK = material('Contact well', '151d23', .04, .57)
EDGE = material('Moulded edges', '4b555b', .12, .38)
BRASS = material('Gold flash', 'e6bd6e', .51, .32)
TIP = material('Polished bevel', 'ffe2a2', .42, .25)
TIN = material('Tinned terminal', 'c9c8bc', .53, .32)
INK = material('Pad printed legend', 'e5e7db', .04, .61)
BLUE = material('USB blue', '28659a', .06, .47)
JACKET = material('Graphite PVC', '3c4143', .03, .56)
AMBER = material('Amber insulation', 'cd9750', .02, .51)
CREAM = material('Ivory insulation', 'c5bba0', .02, .53)
TEAL = material('Teal insulation', '669c9e', .03, .53)
TRACE = material('Soldermask traces', '38655b', .12, .52)
VIA = material('Via annulus', 'aa9b6c', .36, .51)
CERAMIC = material('Capacitor dielectric', '987c60', .07, .49)
SEAM = material('PCB laminate', '607367', .27, .52)


def group(name):
    global group_name, coll
    group_name = name
    coll = PREFIX + name
    GEO['collection'](coll)


def named(label):
    return PREFIX + group_name + '_' + label


def meters(coords):
    return tuple(v*.001 for v in coords)


def paint(ob, mat):
    if mat:
        ob.data.materials.append(mat)
    return ob


def box(label, at, size, mat, bevel=0):
    intervals = [meters((pos-span/2,pos+span/2)) for pos, span in zip(at,size)]
    ob = GEO['box'](named(label), *intervals, coll=coll, bevel_mm=bevel, seg=2)
    return paint(ob,mat)


def cylinder(label, p0, p1, radius, mat, radius2=None, seg=16):
    ob = GEO['cyl'](named(label), meters(p0), meters(p1), radius*.001, r2=(radius2*.001 if radius2 else None), coll=coll, segs=seg)
    return paint(ob,mat)


def rect_ring(x,y,w,h,ch):
    a,b=w/2,h/2
    c=min(ch,a*.9,b*.9)
    return [(x+u,y+v) for u,v in [(-a+c,-b),(a-c,-b),(a,-b+c),(a,b-c),(a-c,b),(-a+c,b),(-a,b-c),(-a,-b+c)]]


def loft(label, axis, center, stations, mat):
    rings=[]
    for pos,w,h,c in stations:
        outline=rect_ring(*center,w,h,c)
        rings.append([meters((u,v,pos) if axis=='Z' else (u,pos,v)) for u,v in outline])
    return paint(GEO['loft'](named(label),rings,coll=coll),mat)


def prism(label, outline, z0, z1, mat):
    return paint(GEO['prism'](named(label),[meters(v) for v in outline],'Z',z0*.001,z1*.001,coll=coll),mat)


def legend(word, x, y, z, width, mat=INK):
    curve=bpy.data.curves.new(named('Legend'),'FONT')
    curve.body=word
    curve.size=.005
    curve.align_x='CENTER'
    curve.align_y='CENTER'
    ob=bpy.data.objects.new(named('PadPrint_'+word),curve)
    bpy.data.collections[coll].objects.link(ob)
    bpy.context.view_layer.update()
    factor=width*.001/ob.dimensions.x
    ob.scale=(factor, factor, factor)
    ob.location=meters((x,y,z))
    deps=bpy.context.evaluated_depsgraph_get()
    shape=bpy.data.meshes.new_from_object(ob.evaluated_get(deps),depsgraph=deps)
    text=bpy.data.objects.new(ob.name+'_ink',shape)
    bpy.data.collections[coll].objects.link(text)
    text.matrix_world=ob.matrix_world.copy()
    text.location=ob.location
    text.scale=ob.scale
    bpy.data.objects.remove(ob,do_unlink=True)
    paint(text,mat)


def pin(label, x, y, base, end, width):
    # One solid, with a four-sided coined tip and tiny clipped longitudinal corners.
    shoulder=end-width*.68
    ob=loft(label,'Z',(x,y),[(base,width,width,.10*width),(shoulder,width,width,.10*width),(end,width*.36,width*.36,width*.035)],BRASS)
    ob.data.materials.append(TIP)
    for face in ob.data.polygons:
        if face.center.z >= shoulder*.001:
            face.material_index=1
    return ob


def jfp():
    group('JFP1')
    # Individual moulding bosses expose both insulating shoulders and the missing post.
    box('Wafer',(0,0,1.65),(102,40.6,3.3),DARK,1.2)
    for index,x,y in JFP_GRID:
        loft('Boss_%02d'%index,'Z',(x,y),[(2.7,20,20,3.6),(6.8,20,20,3.4),(8.1,17.6,17.6,3.2)],NYLON)
        if index<10:
            loft('Swage_%02d'%index,'Z',(x,y),[(8.09,8.5,8.5,1.6),(8.75,7.2,7.2,1.15)],EDGE)
            pin('Contact_%02d'%index,x,y,8.70,24.0,4.55)
    # Etched pin-one triangle. A blind mould surface under key 10 carries no metal.
    prism('Pin_one_triangle',[(-52.3,14),(-52.3,6.5),(-47.0,10.25)],.15,.44,INK)


def header(group_id, columns, rows, pitch, row_pitch, key=None, shroud=False, pwm=False):
    group(group_id)
    w=(columns-1)*pitch+pitch*1.12
    d=(rows-1)*row_pitch + (8 if pwm else pitch)
    if shroud:
        # 55.3 x 14.1 mm mating insert, plus clearance and two shroud walls.
        w,d=57.5,15.9
    box('Wafer',(0,0,2.1),(w+1.2,d+1.9,4.2),BLUE if shroud else NYLON,1.0)
    for row in range(rows):
        for col in range(columns):
            if (col,row)==key:
                continue
            x=(col-(columns-1)/2)*pitch
            y=(.5*(rows-1)-row)*row_pitch
            pin('Contact_%d_%d'%(col,row),x,y,4.0,14.2 if pwm else 13.4,1.8 if shroud else 2.05)
    if shroud:
        for sign in (-1,1):
            box('EndWall',(sign*(w/2+.2),0,8.3),(1.9,d+2.9,13),BLUE,.56)
        box('RearWall',(0,d/2+.6,8.3),(w,1.8,13),BLUE,.45)
        for sign in (-1,1):
            box('NotchedWall',(sign*(w/4+2.1),-d/2-.6,8.3),(w/2-4.2,1.8,13),BLUE,.45)
    if pwm:
        # Conventional keyed PWM header has the guide along only the first three pins.
        box('FenceFoot',(-4.05,-5.35,2.1),(20.2,6.2,4.2),NYLON,.55)
        box('PolarizingFence',(-4.05,-7.30,7.7),(18.2,1.95,13.6),EDGE,.65)
        box('RetainingLip',(-4.05,-7.08,13.45),(18.2,2.10,1.5),NYLON,.37)


def type_e_header():
    group('TYPE_E')
    box('Foot',(0,0,2),(39,15,4),DARK,1.2)
    ring=loft('DrawnShield','Z',(0,0),[(2,36,14,2.1),(11.8,36,14,2.1),(13.2,34.8,13.3,2.1)],TIN)
    cut=loft('Opening','Z',(0,0),[(3.0,31,9,1.65),(13.5,31,9,1.65)],None)
    GEO['boolean'](ring,cut)
    box('ContactCarrier',(0,0,6.4),(27,2.8,6.6),DARK,.55)
    for i in range(10):
        box('EdgeFinger',((i-4.5)*2.45,-1.46,7.45),(1.0,.33,3.25),BRASS,.13)
    for sign in (-1,1):
        box('BoardStake',(sign*18.5,0,1.5),(4,7,2),TIN,.45)


def socket_housing(label, cols, rows, pitch, row_pitch, width, height, depth, aperture, key=None, mat=NYLON):
    outer=loft('Housing','Y',(0,0),[(0,width-1,height-.7,1.55),(.9,width,height,1.7),(depth-1.4,width,height,1.7),(depth,width-1.7,height-1.2,1.7)],mat)
    for row in range(rows):
        for col in range(cols):
            if (col,row)==key:
                continue
            x=(col-(cols-1)/2)*pitch
            z=(row-(rows-1)/2)*row_pitch
            a=aperture
            # Funnel cut opens into a real blind recess. Contact leaves line its walls.
            cut=loft('Punch','Y',(x,z),[(-.5,a*1.17,a*1.17,.10*a),(.35,a*1.14,a*1.14,.1*a),(1.6,a*.87,a*.87,.10*a),(depth*.62,a*.87,a*.87,.10*a)],None)
            GEO['boolean'](outer,cut)
            for sign in (-1,1):
                xx=x+sign*a*.33
                loft('FoldedLeaf','Y',(xx,z),[(1.66,.13*a,.62*a,.035*a),(2.6,.21*a,.59*a,.04*a),(depth*.47,.12*a,.55*a,.03*a)],TIN)
            box('StampedBase',(x,2.65,z-a*.32),(a*.69,1.9,a*.14),BRASS,.10)
    return outer


def power():
    group('POWER_SW')
    socket_housing('Switch',2,1,PITCH,0,40.3,16,24,10.5)
    for side in (-1,1):
        x=side*PITCH/2
        box('RearCrimpWindow',(x,18.6,8.0),(7.6,5.0,.34),DARK,.38)
        box('RetentionTang',(x,18.6,8.18),(4.6,3.2,.32),TIN,.4)
        cylinder('WireGland',(x,23.5,0),(x,25.5,0),3.0,DARK,2.2)
    legend('POWER SW',0,8.0,8.11,32.8)


def cable_plugs():
    group('HD_AUDIO')
    socket_housing('Audio',5,2,7.9,7.4,42,17.7,21,4.75,key=(3,1))
    legend('HD AUDIO',0,9.7,8.94,27)
    for side in (-1,1):
        box('FingerGrip',(side*21.05,12,0),(.9,9.5,8.8),EDGE,.35)
    group('USB19_PLUG')
    socket_housing('USB3',10,2,5.3,5.7,55.3,14.1,24.5,3.62,key=(9,1),mat=BLUE)
    # Overmould finishes behind the keyed blue mating insert.
    box('Overmould',(0,16.4,0),(58.6,17.2,16.7),NYLON,2.1)
    box('PolarizingRib',(0,5.4,7.6),(6.1,9.6,1.4),BLUE,.52)
    for y in (14.4,18.2,22):
        for side in (-1,1):
            box('FingerGrip',(side*23.5,y,8.25),(6.6,1.05,1.05),EDGE,.42)
    legend('USB 3.0',0,15.7,8.49,19)
    group('TYPE_E_PLUG')
    tongue=loft('MatingShield','Y',(0,0),[(0,30.5,8.6,1.65),(9,30.8,8.8,1.65)],TIN)
    punch=loft('Socket','Y',(0,0),[(-1,26.7,5.65,.95),(7,26.7,5.65,.95)],None)
    GEO['boolean'](tongue,punch)
    box('ContactInsulator',(0,3.35,0),(25.2,5.8,1.55),DARK,.37)
    for i in range(10):
        box('Finger',((i-4.5)*2.2,2.5,.87),(.9,3.25,.23),BRASS,.1)
    box('Overmould',(0,15.5,0),(36.8,18,14),NYLON,2.0)
    for y in (19,21.5,24):
        box('RearGrip',(0,y,6.95),(28.5,.95,.65),EDGE,.27)
    legend('TYPE-E',0,12.6,7.10,18.1)
    group('PWM_PLUG')
    socket_housing('PWM',4,1,7.6,0,33.5,11.8,20.6,5.15)
    for x in (-14.7,6.6):
        box('PolarizingRunner',(x,10,6.5),(2.35,18.4,2.3),EDGE,.54)
    for i in range(4):
        x=(i-1.5)*7.6
        box('WireWindow',(x,12.8,5.95),(3.5,5.8,.24),DARK,.31)
        box('RetentionTang',(x,13.2,6.05),(1.85,3.15,.25),TIN,.23)


def bezier(a,b,c,d,n):
    v=list(map(Vector,(a,b,c,d)))
    return [v[0]*(1-t)**3+3*v[1]*t*(1-t)**2+3*v[2]*t*t*(1-t)+v[3]*t**3 for t in (j/n for j in range(n+1))]


def swept(label, points, radius, mat, sides=10):
    profile=dict(type='circle',radius=radius*.001,segments=sides)
    args=dict(path=[meters(p) for p in points], profile=profile)
    name=named(label)
    receipt=json.loads(SWEEP['build'](name=name, collection=coll, **args))
    assert receipt.get('ok'), (name,receipt)
    return paint(bpy.data.objects[name],mat)


# The wire display meshes are authored directly in the tray frame relative to the
# loose source centre. A gravity bend after the overmould rests them on the tray.
TILT=-.56

def wire_harness(name, depth, exits, colors, radius, bundled=False):
    group(name)
    for i,(offset,mat) in enumerate(zip(exits,colors)):
        angle=TILT
        dx=offset
        start=Vector((dx, depth*math.cos(angle), depth*math.sin(angle)))
        k=i-(len(exits)-1)/2
        turn=Vector((-10+k*3.6,35+k*2,-15.8))
        # A small unjacketed fan-out allows the independent conductors to read.
        first=bezier(start,start+Vector((0,5.0,-2.8)),turn+Vector((12,1.7,0)),turn,10)
        mid=Vector((-47+k*.6,24+k*(2*radius+.65),-16.5))
        second=bezier(turn,turn+Vector((-14,-1.9,0)),mid+Vector((13,7,0)),mid,13)
        end=Vector((-81,6+k*(2*radius+.5),-16.4))
        third=bezier(mid,mid+Vector((-11,-6,0)),end+Vector((14,1,0)),end,14)
        swept('Lead_%d'%i, first+second[1:]+third[1:], radius,mat,12)
    if bundled:
        # Real high-speed front-I/O cables have a moulded flexible boot at the exit.
        for i in range(3):
            start=Vector((0,(depth+i*1.65)*math.cos(TILT),(depth+i*1.65)*math.sin(TILT)))
            axis=Vector((0,math.cos(TILT),math.sin(TILT)))
            cylinder('BootRib',start-axis*.48,start+axis*.48,4.5-i*.31,JACKET,seg=20)


def pcb_detail():
    group('WORKSURFACE')
    # Component clusters stay outboard of all three target groups and screen labels.
    for side in (-1,1):
        for i in range(4):
            x=side*(158+i*3.0)
            points=[(x,91,.27),(x,77,.27),(x+side*8,69,.27),(x+side*8,36-i*2.2,.27),(x+side*4,32-i*2.2,.27)]
            # Raised masked PCB traces are shallow with square edges and mitred bends.
            for a,b in zip(points,points[1:]):
                a,b=Vector(a),Vector(b)
                mid=(a+b)*.5
                ob=box('Trace',(0,0,0),((b-a).length,.65,.21),TRACE)
                ob.location=meters(mid)
                ob.rotation_euler.z=math.atan2((b-a).y,(b-a).x)
            cylinder('ViaLand',(x,91,.12),(x,91,.45),1.13,VIA)
            cylinder('ViaBore',(x,91,.44),(x,91,.49),.57,DARK)
        for i in range(5):
            x=side*(148 if i<3 else 156)
            y=49+(i%3)*5.7
            box('SMDCap',(x,y,.82),(5.2,2.9,1.56),CERAMIC,.33)
            for s in (-1,1):
                box('EndTermination',(x+s*2.48,y,.80),(1.32,3.10,1.58),TIN,.25)
        # A dark SOIC package with two rows of gull-wing feet and pin-one dimple.
        x=side*159
        box('IC',(x,7,1.45),(11,12.5,2.6),NYLON,.86)
        for j in range(4):
            for s in (-1,1):
                box('GullWing',(x+s*6.3,2.5+j*2.9,.55),(2.8,1.35,1.0),TIN,.3)
        cylinder('IndexDot',(x-3.5,10.1,2.73),(x-3.5,10.1,2.77),.76,EDGE)
    # Four plated fasteners replace the default cylinders, at exactly the old centres.
    for x in (-176,176):
        for y in (-99,102):
            cylinder('Washer',(x,y,-.4),(x,y,.52),4.8,SEAM,seg=24)
            head=cylinder('Screw',(x,y,.49),(x,y,1.67),3.67,TIN,3.18,24)
            drive=cylinder('HexPunch',(x,y,.81),(x,y,2.0),1.82,None,seg=6)
            GEO['boolean'](head,drive)
    for side in (-1,1):
        for i in range(3):
            x=side*(170-i*4)
            box('TrayGrip',(x,-61,.12),(1.25,48-i*5,.52),EDGE,.22)


jfp()
# A loose plug's upper row turns toward the player when its mating face points down.
# Pin 8 (audio) / 20 (USB) and their blind cavities must meet on that same row.
header('JAUD1',5,2,7.9,7.4,key=(3,1))
header('USB19',10,2,5.3,5.7,key=(9,1),shroud=True)
header('PWM',4,1,7.6,0,pwm=True)
type_e_header()
power()
cable_plugs()
wire_harness('POWER_WIRES',25.4,[-PITCH/2,PITCH/2],[JACKET,AMBER],1.72)
wire_harness('AUDIO_WIRES',20.9,[-7,-3.5,0,3.5,7],[JACKET,CREAM,JACKET,TEAL,JACKET],1.15)
wire_harness('USB19_CABLE',24.2,[-3.4,3.4],[JACKET,JACKET],2.85,True)
wire_harness('TYPEE_CABLE',24.1,[0],[JACKET],3.15,True)
wire_harness('PWM_UPPER',20.4,[-11.4,-3.8,3.8,11.4],[JACKET,AMBER,JACKET,CREAM],1.24)
wire_harness('PWM_LOWER',20.4,[-11.4,-3.8,3.8,11.4],[JACKET,TEAL,JACKET,CREAM],1.24)
pcb_detail()

# Make an independently checkable receipt for the actual shafts, shells and pin gauge.
critical=[o.name for o in bpy.data.objects if o.name.startswith(PREFIX+'JFP1_Contact_') or o.name in (PREFIX+'POWER_SW_Housing',PREFIX+'PWM_PLUG_Housing',PREFIX+'USB19_PLUG_Housing',PREFIX+'HD_AUDIO_Housing')]
mesh_gate=AUDIT['mesh'](objects=critical,eps_area=1e-13,min_dist=1e-8,self_intersect=True,summary_only=True)
if isinstance(mesh_gate,str):
    mesh_gate=json.loads(mesh_gate)
print('Critical mesh gate',str(mesh_gate)[:1600])
assert len(critical)==13 and mesh_gate.get('verdict')=='pass',critical
# Probe the actual Blender housing along every assembly centre line. A through
# mouth reaches its rear floor; the blocked cell hits plastic at the front face.
probe_count=0
for model,cols,rows,pitch,spacing,key in [('POWER_SW',2,1,PITCH,0,None),('HD_AUDIO',5,2,7.9,7.4,(3,1)),('USB19_PLUG',10,2,5.3,5.7,(9,1)),('PWM_PLUG',4,1,7.6,0,None)]:
    housing=bpy.data.objects[PREFIX+model+'_Housing']
    for row in range(rows):
        for col in range(cols):
            x=(col-(cols-1)/2)*pitch
            z=(row-(rows-1)/2)*spacing
            hit,point,_,_=housing.ray_cast(Vector(meters((x,-1,z))),Vector((0,1,0)))
            assert hit and ((point.y<.001) if (col,row)==key else (point.y>.008)),(model,col,row,point)
            probe_count+=1
pin_names=[n for n in critical if 'JFP1_Contact_' in n]
assert len(pin_names)==9 and not any(n.endswith('_10') for n in pin_names)
# Neighbouring exposed contacts are physically disjoint. The base / crimp junctions
# are intentional insert moulding. Pair geometry is measured in the same pin frame as Godot.
for index,x,y in JFP_GRID[:-1]:
    obj=bpy.data.objects[PREFIX+'JFP1_Contact_%02d'%index]
    bb=[obj.matrix_world @ Vector(pt) for pt in obj.bound_box]
    assert abs((min(p.x for p in bb)+max(p.x for p in bb))*.5-x*.001)<1e-6
    assert abs((min(p.y for p in bb)+max(p.y for p in bb))*.5-y*.001)<1e-6
pin_gate=AUDIT['interference'](a=pin_names[0],b=pin_names[1])
if isinstance(pin_gate,str): pin_gate=json.loads(pin_gate)

# Save an editable component-by-component source with each group in a separate tray.
collections=sorted([c for c in bpy.data.collections if c.name.startswith(PREFIX)],key=lambda c:c.name)
for i,c in enumerate(collections):
    offset=Vector(((i%4)*.44,(i//4)*.245,0))
    for ob in c.objects:
        ob.location+=offset
bpy.context.view_layer.update()
bpy.context.preferences.filepaths.save_version=0
bpy.ops.wm.save_as_mainfile(filepath=str(SOURCE/'IOMacro.blend'),compress=True)
# Preserve normals/material slots from every part as one ArrayMesh per Godot item.
items=[]
for i,c in enumerate(collections):
    objects=list(c.objects)
    offset=Vector(((i%4)*.44,(i//4)*.245,0))
    for ob in objects:
        ob.location-=offset
        GEO['apply_mods'](ob)
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objects: ob.select_set(True)
    active=next((ob for ob in objects if ob.location.length<1e-7 and ob.scale==Vector((1,1,1))),objects[0])
    bpy.context.view_layer.objects.active=active
    if len(objects)>1: bpy.ops.object.join()
    bpy.context.view_layer.update()
    active.data.transform(active.matrix_world.copy())
    active.matrix_world=Matrix.Identity(4)
    active.name=c.name
    active.data.name=c.name
    items.append(active)
file_path=STAGE/'IOMacro.glb'
result=K.dsh_blockout_api['export'](objects=[ob.name for ob in items],name='IOMacro',glb=str(file_path))
assert result['ok'],result
receipt={'units':'display mm','pitch_mm':PITCH,'probed_cavities':probe_count,'contacts':JFP_GRID[:-1],'missing':10,'shell_gate':mesh_gate,'adjacent_pins':pin_gate,'items':[ob.name for ob in items],'blend_md5':hashlib.md5((SOURCE/'IOMacro.blend').read_bytes()).hexdigest(),'glb_md5':hashlib.md5(file_path.read_bytes()).hexdigest()}
(STAGE/'IOMacro-audit.json').write_text(json.dumps(receipt,indent=2),encoding='utf-8')
print('HEADLESS '+json.dumps({'items':len(items),'contact_count':len(pin_names),'shell_gate':mesh_gate.get('state'),'pin_clearance':pin_gate.get('verdict'),'glb':str(file_path),'md5':receipt['glb_md5']}))
