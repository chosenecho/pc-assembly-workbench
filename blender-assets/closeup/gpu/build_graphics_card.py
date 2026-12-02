"""Build the workbench cooler in millimetres. X length, Y card height, +Z intake.
Run with Blender in background. Godot bakes the resulting GLB via bake_gpu.gd.
The workbench supplies the keyed edge, I/O bracket, power socket and rotor pivots.
"""
import bpy
import json
import math
from mathutils import Matrix, Vector
from pathlib import Path

OUT = Path(__file__).resolve().parent
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
GROUPS = {}
CENTERS = (-103, 1, 105)
CY = 6
PIVOT_Z = 20


def material(name, rgb, metal, roughness):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = tuple(rgb) + (1,)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value = mat.diffuse_color
    shader.inputs['Metallic'].default_value = metal
    shader.inputs['Roughness'].default_value = roughness
    return mat


shell = material('Graphite satin housing', (.068,.081,.099), .46,.33)
trim = material('Titanium chamfer', (.23,.273,.31), .6,.29)
vent = material('Deep anthracite', (.027,.034,.043), .30,.43)
blade = material('Glass-filled impeller', (.079,.094,.114), .32,.29)
steel = material('Cut aluminium', (.41,.48,.53), .7,.32)
rear = material('Satin backplate', (.15,.177,.20), .65,.37)
ink = material('Pale silver screenprint', (.69,.76,.79), .24,.41)
copper = material('Heat-treated copper', (.54,.237,.101), .73,.31)
pcb = material('Black PCB laminate', (.031,.054,.049), .17,.53)
accent = material('Ice blue diffuser', (.35,.62,.71), .28,.30)


def mesh(name, verts, faces, mat):
    data = bpy.data.meshes.new(name)
    data.from_pydata(verts, [], faces)
    data.update()
    obj = bpy.data.objects.new(name, data)
    scene.collection.objects.link(obj)
    data.materials.append(mat)
    return obj


def activate(obj):
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


def bevel(obj, width, segments=2):
    if not width:
        return obj
    mod = obj.modifiers.new('Machined edges', 'BEVEL')
    mod.width = width
    mod.segments = segments
    mod.affect = 'EDGES'
    mod.limit_method = 'ANGLE'
    mod.angle_limit = math.radians(26)
    mod.harden_normals = True
    activate(obj)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    weighted = obj.modifiers.new('Face weighted normals','WEIGHTED_NORMAL')
    bpy.ops.object.modifier_apply(modifier=weighted.name)
    return obj


def slab(name, points, bottom, top, mat, edge=0):
    points = list(points)
    area = sum(p[0]*q[1]-p[1]*q[0] for p,q in zip(points, points[1:]+points[:1]))
    if area < 0:
        points.reverse()
    n = len(points)
    verts = [(x,y,z) for z in (bottom,top) for x,y in points]
    faces = [tuple(reversed(range(n))),tuple(range(n,2*n))]
    faces.extend((i,(i+1)%n,n+(i+1)%n,n+i) for i in range(n))
    return bevel(mesh(name,verts,faces,mat),edge)


def circle(radius, count=80, x=0, y=0):
    return [(x+radius*math.cos(i*math.tau/count), y+radius*math.sin(i*math.tau/count)) for i in range(count)]


def cut(obj, cutter):
    mod = obj.modifiers.new('Through opening', 'BOOLEAN')
    mod.operation = 'DIFFERENCE'
    mod.solver = 'EXACT'
    mod.object = cutter
    activate(obj)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter,do_unlink=True)


def keep(group, obj):
    GROUPS.setdefault(group, []).append(obj)
    return obj


def tube(name, points, radius, mat):
    curve = bpy.data.curves.new(name, 'CURVE')
    curve.dimensions = '3D'
    curve.resolution_u = 6
    curve.bevel_depth = radius
    curve.bevel_resolution = 2
    curve.use_fill_caps = True
    path = curve.splines.new('BEZIER')
    path.bezier_points.add(len(points)-1)
    for point, co in zip(path.bezier_points,points):
        point.co = co
        point.handle_left_type = point.handle_right_type = 'AUTO'
    obj = bpy.data.objects.new(name,curve)
    scene.collection.objects.link(obj)
    curve.materials.append(mat)
    return obj


def text(group, label, center, size, mat, flip=False):
    curve = bpy.data.curves.new(label,'FONT')
    curve.body = label
    curve.size = size
    curve.align_x = 'CENTER'
    curve.align_y = 'CENTER'
    curve.resolution_u = 3
    obj = bpy.data.objects.new(label, curve)
    curve.materials.append(mat)
    scene.collection.objects.link(obj)
    obj.location = center
    if flip:
        obj.rotation_euler.y = math.pi
    keep(group,obj)
    return obj


def bolt(group,x,y,z,flip=False):
    # Recessed hex drive with a sloped perimeter and countersunk rim.
    loops = [(2.24,-.30),(2.55,.04),(2.28,.45),(.95,.45),(.72,.13)]
    verts=[]
    faces=[]
    slots=[]
    for radius,height in loops:
        for i in range(24):
            a=math.tau*i/24
            r=radius if len(verts)<72 else radius*math.cos(math.pi/6)/math.cos((a% (math.pi/3))-math.pi/6)
            verts.append((x+r*math.cos(a),y+r*math.sin(a),z+height*(-1 if flip else 1)))
    for j in range(4):
        for i in range(24):
            k=(i+1)%24
            faces.append((24*j+i,24*j+k,24*(j+1)+k,24*(j+1)+i)); slots.append(0 if j<3 else 1)
    faces.extend([tuple(reversed(range(24))),tuple(range(96,120))]); slots.extend([0,1])
    if flip:
        faces=[tuple(reversed(f)) for f in faces]
    obj=mesh('Socket-head screw',verts,faces,steel)
    obj.data.materials.append(vent)
    for p, index in zip(obj.data.polygons,slots):
        p.material_index=index
    keep(group,obj)


# The three apertures pass through a single chamfered casting with cylindrical walls.
outline=[(-160,-43),(-148,-54),(-82,-54),(-71,-50),(-35,-54),(35,-54),(54,-50),(77,-54),(149,-54),(167,-39),(167,49),(149,66),(69,66),(57,62),(32,65),(-105,65),(-117,61),(-147,61),(-160,48)]
front=slab('Intake casting',outline,16.1,22.4,shell)
for x in CENTERS:
    cut(front,slab('Inlet tool',circle(48.6,96,x,CY),11,29,vent))
bevel(front,1.05,3)
keep('IntakeShroud',front)
# Graphite bottom and top skirts fold back from the face; most of each side is open.
for side in [-1,1]:
    for x in [-139,-54,51,145]:
        y= CY+side*54
        keep('IntakeShroud',slab('Folded shroud ear',[(x-7,y),(x+8,y),(x+6,y+side*4),(x-5,y+side*4)],4,17.2,vent,1))
for x in (-51,53):
    for side in (-1,1):
        # Paired angled metal fins on the lands between fan openings.
        for j in range(3):
            y=CY+side*(26+j*7)
            outline=[(x-3.7,y-side*3),(x+1,y-side*2),(x+7,y+side*6),(x+3,y+side*5)]
            keep('IntakeShroud',slab('Raised angular rib',outline,22.23,25.0 if j==1 else 24.2,trim if j!=1 else accent,.36))
# Tapered reveal panels give the upper and lower edges a folded, faceted profile.
for side in (-1,1):
    for left,right in [(-153,-63),(-37,34),(65,154)]:
        baseline=CY+side*51.5
        profile=[(left,baseline+side*2.7),(left+9,baseline),(right-10,baseline),(right,baseline+side*3.4),(right-7,baseline+side*5.7),(left+10,baseline+side*5.7)]
        keep('IntakeShroud',slab('Folded face trim',profile,21.95,23.7,vent,.68))
        stripe=[(left+5,baseline+side*2.9),(left+13,baseline+side*.9),(right-18,baseline+side*.9),(right-14,baseline+side*1.7),(left+14,baseline+side*1.7)]
        keep('IntakeShroud',slab('Brushed edge',stripe,23.5,23.88,trim,.18))
# The embossed edge legend is visible on the installed card from above.
keep('IntakeShroud',slab('Cooling rail',[(-78,61.1),(37,61.1),(43,63.7),(40,65),(-70,65),(-78,63.6)],4,18.4,shell,.68))
side_mark=text('IntakePrint','GEFORCE RTX',(-18,65.08,11.0),7.4,ink)
side_mark.rotation_euler.x=-math.pi/2
for x in (-151,156):
    for y in (-39,48):
        bolt('FrontHardware',x,y,22.4)
# The board stops ahead of the rear exhaust window, except the 16-pin socket tab.
board=[(-161,-45),(-148,-55),(-138,-55),(-138,-50),(-45,-50),(-38,-55),(52,-55),(66,-43),(66,38),(114,38),(118,44),(118,58),(84,58),(80,64),(-148,64),(-160,51)]
keep('CircuitBoard',slab('Keyed main PCB',board,-.85,.85,pcb,.34))
back=[(-162,-43),(-150,-54),(146,-54),(166,-39),(166,47),(150,63),(124,63),(119,57),(83,57),(78,63),(-141,63),(-161,48)]
plate=slab('Aluminium backplate',back,-15,-12.7,rear)
window=[(74,-43),(145,-43),(155,-33),(155,33),(145,43),(79,43),(71,35),(71,-35)]
cut(plate,slab('Flow through window',window,-23,-6,vent))
bevel(plate,.95,3)
keep('FlowThroughBackplate',plate)
# Four through-vent bars at a diagonal leave full-depth open slots.
for x in (78,97,116,135):
    keep('FlowThroughBackplate',slab('Louver',[(x-10,-44),(x-4,-44),(x+20,44),(x+14,44)],-15.1,-11.4,trim,.65))
for x,y in [(-153,-38),(-152,44),(-74,-46),(21,-46),(59,44),(143,-47),(151,45)]:
    bolt('RearHardware',x,y,-15,True)
# Restraining X spring, four service screws, and printed silkscreen.
for dx,dy in [(-1,-1),(-1,1),(1,1),(1,-1)]:
    x,y=-61,2
    points=[(x+dx*a,y+dy*b) for a,b in [(0,4),(5,0),(22,15),(24,19),(20,22),(16,21)]]
    keep('RearHardware',slab('GPU spring arm',points,-17.2,-14.8,vent,.65))
    bolt('RearHardware',x+dx*20,y+dy*18.5,-17.2,True)
keep('RearHardware',slab('Spring center',circle(7,24,-61,2),-17.5,-14.9,vent,.6))
text('RearPrint','GEFORCE RTX',(-2,10,-15.12),10,ink,True)
text('RearPrint','4070  /  GAMING X TRIO',(-2,-.2,-15.12),3.6,ink,True)
for j in range(5):
    x=-114+j*2.8
    keep('RearPrint',slab('Stamp',[(x,-32),(x+1.1,-32),(x+9,-19),(x+7.8,-19)],-15.22,-15.04,trim))
for x in (-143,-86,-32,34,59,146):
    for y in (-43,43):
        keep('StandOffs',slab('Backplate standoff',circle(2.65,12,x,y),-12.8,2.3,vent,.3))
# Fins are separate folded aluminium sheets with a measurable air gap between adjacent sheets.
for bank,(x0,x1) in enumerate([(-154,-53),(-48,50),(55,157)]):
    for idx in range(38):
        x=x0+(x1-x0)*idx/37
        y0=-45+max(0,abs(x)-143)*.40
        y1=55-max(0,abs(x)-143)*.45
        low=1.65 if x<69 else -10.15
        if 84<x<120:
            y1=43
        section=[(y0+3.8,low),(y1-2.5,low),(y1,low+2),(y1,11.6),(y1-2.5,14.0),(y0+1.5,14.0),(y0,12.4),(y0,low+3)]
        sheet=slab('Folded fin sheet',section,-.46,.46,steel)
        sheet.data.transform(Matrix(((0,0,1,x),(1,0,0,0),(0,1,0,0),(0,0,0,1))))
        keep('FinStacks',sheet)
# Exposed return bends are visible from either edge and through the plate window.
for i in range(4):
    y=-24+i*15
    path=[(-60,y,3.6),(-80,y-5,6),(-123,y-6,7.5),(-147,y-3,8),(-152,y+3,7.5),(-146,y+9,7.5),(-120,y+12,8),(109,y+12,8),(149,y+10,8),(157,y+6,6),(156,y+2,0),(148,y-1,-4),(110,y-1,-4)]
    keep('HeatPipes',tube('Nickel copper heatpipe',path,2.15,copper if i%2==0 else trim))
for i in range(3):
    y=54+i*2.7
    keep('HeatPipes',tube('Shoulder return', [(-111,43,5+i*2.7),(-105,y,5+i*2.7),(-89,y+1,5+i*2.7),(-54,y,5+i*2.7),(-46,46,5+i*2.7),(-42,32,5+i*2.7)],1.32,copper if i==1 else steel))
for x in CENTERS:
    for i in range(3):
        a=i*math.tau/3+.3
        def xy(radius,offset):
            return (x+radius*math.cos(a)-offset*math.sin(a),CY+radius*math.sin(a)+offset*math.cos(a))
        keep('MotorCarriers',slab('Motor support',[xy(8,-2),xy(48,-1.9),xy(48,1.9),xy(8,2)],14.2,15.3,vent,.30))
    keep('MotorCarriers',slab('Bearing seat',circle(9,32,x,CY),13.8,16,vent,.5))
text('IntakePrint','GAMING X TRIO',(0,-49.1,23.84),3.5,ink)
# One closed airfoil re-used at nine azimuths. The leading and trailing edges
# change pitch along the span; the tip has a different sweep angle than the root.
def airfoil(angle):
    verts=[]
    faces=[]
    ns,nc=14,7
    stride=nc+1
    layer=(ns+1)*stride
    for side in (1,-1):
        for s in range(ns+1):
            t=s/ns
            for c in range(nc+1):
                u=c/nc
                radius=11.4+35*t-1.15*t**6*(2*u-1)**2
                mid=angle+math.radians(-12+5*t+31*t*t)
                width=math.radians(32-6*t+3*math.sin(math.pi*t))
                theta=mid+(u-.5)*width
                height=(.5-u)*(6.4-3.8*t)+1.4*math.sin(math.pi*u)*math.sin(math.pi*t)+.5*t
                thickness=.32+.28*math.sin(math.pi*u)*math.sin(math.pi*t)
                verts.append((radius*math.cos(theta),radius*math.sin(theta),height+side*thickness))
    for s in range(ns):
        for c in range(nc):
            n=s*stride+c
            quad=(n,n+stride,n+stride+1,n+1)
            faces.extend((quad,tuple(i+layer for i in reversed(quad))))
    edge=list(range(stride))+[s*stride+nc for s in range(1,ns+1)]+[ns*stride+c for c in reversed(range(nc))]+[s*stride for s in reversed(range(1,ns))]
    for i,n in enumerate(edge):
        k=edge[(i+1)%len(edge)]
        faces.append((n,k,k+layer,n+layer))
    obj=mesh('Variable-pitch blade',verts,faces,blade)
    for face in obj.data.polygons[:2*ns*nc]:
        face.use_smooth=True
    return obj

for i in range(9):
    keep('Rotor',airfoil(i*math.tau/9))
    if i%3 != 2:
        angles=[i*math.tau/9+math.radians(d) for d in range(30,59,4)]
        band=[(r*math.cos(a),r*math.sin(a)) for r,order in [(46.30,angles),(45.36,reversed(angles))] for a in order]
        keep('Rotor',slab('Blade tip brace',band,.25,1.22,blade,.15))
keep('Rotor',slab('Motor hub',circle(13.3,64),-3.9,2.7,blade,1.1))
keep('Rotor',slab('Hub rim',circle(11.8,64),2.4,3.18,trim,.31))
keep('Rotor',slab('Hub center',circle(10.85,64),3.08,3.42,vent,.21))
text('Rotor','msi',(0,.45,3.5),7,ink)

# Bake component transforms and convert X/Y/Z into glTF's +Y-up frame.
orientation=Matrix.Rotation(math.pi/2,4,'X') @ Matrix.Scale(.001,4)
manifest={}
for group, objects in GROUPS.items():
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objects:
        ob.select_set(True)
    activate(objects[0]); bpy.ops.object.convert(target='MESH')
    bpy.ops.object.join()
    ob=bpy.context.object
    ob.data.transform(orientation @ ob.matrix_world)
    ob.matrix_world=Matrix.Identity(4)
    ob.name=group
    ob.data.name=group
    manifest[group]=len(ob.data.polygons)

bpy.ops.export_scene.gltf(filepath=str(OUT/'graphics_card.glb'),export_format='GLB',export_animations=False,export_yup=True,export_extras=False)
print('HEADLESS '+json.dumps(manifest))
