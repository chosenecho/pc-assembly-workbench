"""Build the North service-part library. Run in a fresh Blender 4.5+ background process.
    blender -b -P build_caseparts.py
Coordinates below are design millimetres. Independent GLBs use metres and glTF Y-up.
The native chassis source and packed walnut texture are loaded from this repository.
"""
import bpy
import json
import math
import hashlib
from pathlib import Path
from mathutils import Vector, geometry
from collections import Counter

OUT = Path(__file__).resolve().parent
NORTH = OUT.parents[2] / 'fractal-north' / 'fractal_north_open.blend'
SPEC = json.loads((OUT.parent / 'spec.json').read_text(encoding='utf8'))
assert 'caseparts' in SPEC['groups'] and NORTH.is_file()
(OUT / 'parts').mkdir(exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
S = bpy.context.scene
S.unit_settings.system = 'METRIC'
S.unit_settings.scale_length = 1.0
bpy.context.preferences.filepaths.save_version = 0
assets = []
roots = {}
source_offset = None

def meters(p):
    return Vector(p) * .001

def material(name, rgb, rough=.46, metal=0, alpha=1):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb,alpha)
    m.use_nodes = True
    b = next(node for node in m.node_tree.nodes if node.type=='BSDF_PRINCIPLED')
    b.inputs['Base Color'].default_value = (*rgb,1)
    b.inputs['Metallic'].default_value = metal
    b.inputs['Roughness'].default_value = rough
    b.inputs['Alpha'].default_value = alpha
    if alpha<1: m.surface_render_method = 'BLENDED'
    return m

coat=material('Graphite | micro-textured steel',(.042,.051,.059),.47,.66)
steel=material('Folded dark steel',(.086,.104,.119),.36,.78)
dark=material('Deep carbon | molded polymer',(.018,.022,.025),.48)
rubber=material('Graphite EPDM',(.023,.027,.030),.78)
silver=material('Stamped natural aluminium',(.54,.59,.62),.34,.8)
nickel=material('Nickel fasteners',(.43,.48,.5),.26,.84)
gold=material('Gold plated contacts',(.65,.39,.07),.29,.76)
pcb=material('Dark green FR4',(.042,.136,.092),.45,.25)
ivory=material('Warm white label stock',(.77,.78,.72),.61)
ink=material('Print | ink',(.027,.04,.047),.58)
teal=material('Print | teal',(.033,.37,.35),.41)
copper=material('Machined cold plate',(.63,.30,.13),.32,.8)
leather=material('Saddle leather',(.285,.112,.045),.64)
glass=material('Smoke grey toughened glass',(.105,.17,.18),.13,.08,.29)

def begin(slug,name,use,basis,source=None):
    global COL,root,source_offset
    COL=bpy.data.collections.new(slug); S.collection.children.link(COL)
    root=bpy.data.objects.new(slug,None); COL.objects.link(root)
    root.empty_display_type='PLAIN_AXES';root.empty_display_size=.01
    root['display_name']=name; root['basis']=basis
    source_offset=source
    roots[slug]=root
    assets.append(dict(id=slug,name=name,file='parts/'+slug+'.glb',use=use,basis=basis))

def obj(name,data,at=(0,0,0),rot=(0,0,0)):
    ob=bpy.data.objects.new(name,data);COL.objects.link(ob);ob.parent=root
    ob.location=meters(at);ob.rotation_euler=tuple(math.radians(a) for a in rot);return ob

def mesh(name,vs,fs,mat,at=(0,0,0),rot=(0,0,0),bevel=0):
    data=bpy.data.meshes.new(name);data.from_pydata([meters(v) for v in vs],[],fs);data.update()
    ob=obj(name,data,at,rot);data.materials.append(mat)
    if bevel:
        mod=ob.modifiers.new('Manufacturing edge radius','BEVEL');mod.width=bevel*.001;mod.segments=2
        mod.limit_method='ANGLE';mod.angle_limit=math.radians(28);mod.harden_normals=True
        mod=ob.modifiers.new('Corner normals','WEIGHTED_NORMAL');mod.keep_sharp=True
    return ob

def rr(w,h,r,xy=(0,0),n=4):
    r=min(r,w/2-.0001,h/2-.0001);x,y=xy; pts=[]
    for cx,cy,angle in [(w/2-r,h/2-r,0),(-w/2+r,h/2-r,90),(-w/2+r,-h/2+r,180),(w/2-r,-h/2+r,270)]:
        for i in range(n+1):
            t=math.radians(angle+90*i/n);pts.append((x+cx+r*math.cos(t),y+cy+r*math.sin(t)))
    return pts

def circle(r,xy=(0,0),n=20):
    return [(xy[0]+r*math.cos(2*math.pi*i/n),xy[1]+r*math.sin(2*math.pi*i/n)) for i in range(n)]

def plate(name,outline,thickness,mat,at=(0,0,0),rot=(0,0,0),holes=(),bevel=0):
    points=[]; rings=[]
    for loop in [outline,*holes]:
        area=sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(loop,loop[1:]+loop[:1]))
        if area<0:loop=list(reversed(loop))
        rings.append(list(range(len(points),len(points)+len(loop))));points.extend(Vector(p) for p in loop)
    verts,edges,faces,_,_,regions=geometry.delaunay_2d_cdt(points,[],rings,0,.00001)
    tris=[tuple(f) for f,ids in zip(faces,regions) if ids==[0]]
    if not tris: raise ValueError('Empty plate: '+name)
    active=sorted({i for f in tris for i in f});indices={v:k for k,v in enumerate(active)}
    verts=[verts[i] for i in active];tris=[tuple(indices[i] for i in tri) for tri in tris]
    N=len(verts);vs=[(p.x,p.y,z) for z in (-thickness/2,thickness/2) for p in verts]
    fs=[tuple(reversed(f)) for f in tris]+[tuple(i+N for i in f) for f in tris]
    counts=Counter(tuple(sorted((a,b))) for tri in tris for a,b in zip(tri,tri[1:]+tri[:1]))
    for tri in tris:
        for a,b in zip(tri,tri[1:]+tri[:1]):
            if counts[tuple(sorted((a,b)))]==1:fs.append((a,b,b+N,a+N))
    return mesh(name,vs,fs,mat,at,rot,bevel)

def box(name,dims,at,mat,bevel=.3,rot=(0,0,0)):
    x,y,z=[s/2 for s in dims];vs=[(i*x,j*y,k*z) for i,j,k in [(-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]]
    return mesh(name,vs,[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)],mat,at,rot,bevel)

def disk(name,r,h,at,mat,n=28,rot=(0,0,0),b=.12):
    ring=circle(r,n=n);vs=[(x,y,z) for z in (-h/2,h/2) for x,y in ring]
    fs=[tuple(reversed(range(n))),tuple(range(n,n*2))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
    ob=mesh(name,vs,fs,mat,at,rot,b)
    for p in list(ob.data.polygons)[2:]: p.use_smooth=True
    return ob

def rounded(name,w,h,r,t,at,mat,holes=(),rot=(0,0,0),b=0):
    return plate(name,rr(w,h,r),t,mat,at,rot,holes,b)

def beam(name,p,q,width,depth,mat):
    a,b=Vector(p),Vector(q);ob=box(name,(width,depth,(b-a).length),(a+b)/2,mat,min(width,depth)*.14)
    ob.rotation_euler=(b-a).to_track_quat('Z','Y').to_euler();return ob

def curve(name,pts,r,mat,bezier=True):
    data=bpy.data.curves.new(name,'CURVE');data.dimensions='3D';data.resolution_u=10
    data.bevel_depth=r*.001;data.bevel_resolution=3;data.use_fill_caps=True
    sp=data.splines.new('BEZIER' if bezier else 'POLY')
    if bezier:
        sp.bezier_points.add(len(pts)-1)
        for p,co in zip(sp.bezier_points,pts):p.co=meters(co);p.handle_left_type='AUTO';p.handle_right_type='AUTO'
    else:
        sp.points.add(len(pts)-1)
        for p,co in zip(sp.points,pts):p.co=(*meters(co),1)
    ob=obj(name,data);data.materials.append(mat);return ob

def words(body,at,mm,mat,align='LEFT'):
    data=bpy.data.curves.new(body,'FONT');data.body=body;data.size=mm*.001;data.align_x=align;data.resolution_u=3;data.extrude=.000015
    ob=obj('Print | '+body,data,at);data.materials.append(mat);return ob

def array(ob,count,offset):
    m=ob.modifiers.new('Repeated elements','ARRAY');m.count=count;m.use_relative_offset=False;m.use_constant_offset=True;m.constant_offset_displace=meters(offset);return ob

def source_parts(predicate):
    with bpy.data.libraries.load(str(NORTH),link=False) as (src,dst):
        dst.objects=[n for n in src.objects if predicate(n)]
    assert dst.objects
    for ob in dst.objects:
        COL.objects.link(ob);ob.parent=root;ob.location-=meters(source_offset)
        ob['source_component']=ob.name

def fastener(at,r=2):
    x,y,z=at;disk('Flush screw head',r,.35,(x,y,z+.14),nickel,16,b=.06)
    for angle in (0,90):box('Recess cross',(.37,1.15*r,.06),(x,y,z+.336),ink,.025,(0,0,angle))

def bounds():
    bpy.context.view_layer.update();d=bpy.context.evaluated_depsgraph_get();pts=[]
    for ob in root.children:
        ev=ob.evaluated_get(d);evaluated_mesh=ev.to_mesh()
        try:pts.extend(ev.matrix_world@v.co for v in evaluated_mesh.vertices)
        finally:ev.to_mesh_clear()
    return (Vector([min(v[i] for v in pts) for i in range(3)]),Vector([max(v[i] for v in pts) for i in range(3)]))

def finish():
    lo,hi=bounds();pivot=Vector(((hi.x+lo.x)/2,(hi.y+lo.y)/2,lo.z))
    for ob in root.children: ob.location-=pivot
    record=assets[-1];record['dimensions_mm']=[round(s*1000,3) for s in (hi-lo)]
    record['pivot']='水平包围盒中心、最低点；GLB +Y 向上'
    if source_offset:
        record['installed_origin_blender_mm']=[round(a+b*1000,3) for a,b in zip(source_offset,pivot)]
        root['installed_origin_blender_mm']=record['installed_origin_blender_mm']
    bpy.context.view_layer.update();bpy.ops.object.select_all(action='DESELECT')
    for ob in [root,*root.children]:ob.select_set(True)
    bpy.context.view_layer.objects.active=root
    result=bpy.ops.export_scene.gltf(filepath=str(OUT/record['file']),export_format='GLB',use_selection=True,export_yup=True,export_apply=True,export_extras=True,export_animations=False)
    assert 'FINISHED' in result
    record['md5']=hashlib.md5((OUT/record['file']).read_bytes()).hexdigest()
    print('BUILT',record['id'],record['dimensions_mm'],flush=True)

# Case-fit components. XY offsets in source_parts() restore their as-built local frame.
begin('north-glass-side-panel','硬件侧烟灰玻璃侧板','朝向主板的一侧。钢制前缘、黑色包边与背面滑扣可辨。','参照 North 源场景对侧板 423 × 432 mm 包络及开放侧框架；玻璃分区、扣位与包边为示意。',(-105.5,-5,28))
box('Smoke glass pane',(3.2,346,426),(-.7,37,216),glass,1.35)
box('Narrow steel forward section',(3.4,77,432),(-.6,-173,216),coat,.8)
for y in (-135,205):box('Bonded vertical frit rail',(1.3,11,427),(1.25,y,216),dark,.35)
for z in (7,425):box('Bonded horizontal frit rail',(1.3,342,11),(1.25,36,z),dark,.35)
for z in (1.4,430.6):box('Rolled panel edge',(6,422,2.8),(1.5,0,z),steel,.5)
for y in (-192,187):
    for z in (19,413):
        box('Spring clip riser',(5.5,13,2),(4.8,y,z),steel,.3)
        box('Spring clip sliding tang',(2,14,6.5),(7.0,y,z+2.2),coat,.38)
finish()

begin('north-steel-side-panel','背线侧钢制侧板','遮盖主板背面走线。背面可见折边与导向卡舌。','主板背面钢板直接取自项目 North 模型；内侧折边和卡舌按其包络补建。',(106.25,-5,28))
source_parts(lambda n:n=='Right steel side panel')
for z in (2.4,429.6):box('Panel hem',(7.5,416,2),(-3.5,0,z),steel,.38)
for y in (-206.7,207):box('Vertical return flange',(7.5,1.5,426),(-3.5,y,216),steel,.35)
for y in (-166,-35,170):
    for z in (4.1,427.9):box('Side guide tongue',(8,12,1.5),(-6.2,y,z),coat,.33)
finish()

begin('north-walnut-front-panel','胡桃木格栅前面板','前方可整体抽离木饰面，露出独立滤网。','直接复用项目 North 的成套木饰条、横梁、塑料框与已打包胡桃木纹理；背面定位柱为示意。',(0,-215,22))
source_parts(lambda n:n.startswith(('Molded front frame','Vertical front trim','Walnut fascia','Walnut slat')))
for x in (-98,98):
    for z in (28,220,411):
        disk('Snap pin core',2.1,5.0,(x,9.5,z),dark,12,rot=(90,0,0))
        disk('Snap pin head',3.1,2.8,(x,12.1,z),dark,12,rot=(90,0,0))
finish()

begin('north-top-mesh-cover','顶盖通风网板','向后提拉皮革拉手取下顶盖，露出顶排风安装位。','直接复用项目 North 顶盖边框与双向网格；拉环按常见 North 外观补建。',(0,26,465.63))
source_parts(lambda n:n.startswith(('Roof mesh perimeter','Roof mesh end rail','Vent mesh ')))
strap=[(165,3),(171,2.8),(176,4.3),(180.4,7.3),(184,9.3),(187.6,9.2),(190.5,7.6),(191.5,4.4),(190.4,2.7),(187.7,2.7),(188.7,4.6),(187.8,6.5),(185.6,7.2),(183.5,6.7),(178.5,3.2),(174.2,1.2),(165,1.2)]
plate('Loop | folded saddle leather',strap,15,leather,(0,-7,0),rot=(90,0,90))
disk('Pull tab rivet',2.9,1,(0,159,3.6),gold,20)
finish()

begin('north-front-dust-filter','前置防尘滤网','取下面板后可单独拿起滤网，滤面两向网丝可透视。','复用项目 North 的 64 排横丝和 45 排纵丝；边框、加强筋与上指槽为示意。',(0,-207.3,38.5))
source_parts(lambda n:n.startswith('Dust filter '))
rounded('Molded filter perimeter',187,415,4,3,(0,0,203.5),dark,[rr(176,404,2.8)],(90,0,0),.2)
for z in (136,271):box('Filter stiffener',(178,2.5,2),(0,.6,z),coat,.35)
rounded('Top lifting eye',33,11,3,2.2,(0,0,405),dark,[rr(21,4.2,1.7)],(90,0,0),.2)
finish()

begin('north-psu-bottom-filter','底部电源进风滤网','握后侧开口拉手，将滤网从电源舱底部抽出。','按源机箱 199 mm 底盘净宽、后部电源及脚垫包络布置；抽屉长度、网孔和拉手为示意。',(0,102,15.5))
rounded('Rigid drawer rim',144,190,5.5,2.5,(0,0,0),dark,[rr(134,180,3)],b=.26)
for y in (-34,33):box('Underside cross brace',(136,2.5,.9),(0,y,-.6),coat,.22)
array(box('Filter mesh | weft',(135,.4,.32),(0,-89,.0),steel,0),76,(0,2.37,0))
array(box('Filter mesh | warp',(.38,180,.32),(-66.5,0,.30),dark,0),57,(2.38,0,0))
rounded('Drawer grip loop',54,16,4.5,3.1,(0,99,0),dark,[rr(40,7,2)],b=.35)
for x in (-67,67):box('Slide tongue',(5,135,1.4),(x,-1,-1.1),steel,.23)
finish()

begin('north-pcie-slot-cover','后置 PCIe 通风挡片','单槽通风挡片可重复实例化。后端保留独立的折弯固定耳。','横格、钢板轮廓和节距直接取自源机箱第一槽；折弯固定耳为便于拆装辨认而补建。',(13,208.2,268))
source_parts(lambda n:n.startswith('PCIe slot cover 1 ') or n=='PCIe ventilation bridge')
rounded('Folded retention tab',13.5,10.2,1.3,1.4,(56,4.5,15.2),steel,[circle(2.05)],b=.18)
finish()

begin('north-cable-grommet','主板托盘理线胶圈','长方胶圈嵌入托盘孔，分瓣胶舌让线束穿过。','提取源机箱最低的一组胶圈边唇与八片分瓣胶舌，三个托盘孔均可重复使用。',(88,-73,152.75))
def indexed(n,base):
    if n==base:return 0
    return int(n[len(base)+1:]) if n.startswith(base+'.') else 999
source_parts(lambda n:indexed(n,'Cable grommet outer lip')<4 or indexed(n,'Split rubber grommet flap')<8)
finish()

# Free bench components. Actual SATA drive shells have adjacent, differently keyed connectors.
def drive_shell(width,length,height,at_z,mat):
    x,y=width/2,length/2
    outline=[(-x+3,-y),(x-3,-y),(x,-y+3),(x,y-2),(x-2,y),(x-4,y),(x-4,y-6.2),(x-45,y-6.2),(x-45,y),(-x+2,y),(-x,y-2),(-x,-y+3)]
    return plate('Die cast shell | recessed connector bay',outline,height,mat,(0,0,at_z),bevel=.24)

def sata(width,length,z):
    outer=width/2-4.5; face=length/2; x=outer-40
    for label,count,offset in [('Power',15,0),('Data',7,25.0)]:
        span=(count-1)*1.27+3.15; mid=x+offset+span/2
        box('SATA '+label+' | tongue',(span,5.15,.83),(mid,face-2.8,z),dark,.12)
        box('SATA '+label+' | L key',(.84,5.1,1.95),(x+offset+.40,face-2.8,z-.58),dark,.08)
        box('SATA '+label+' | upper shroud',(span+2.2,5.85,.70),(mid,face-2.9,z+1.98),coat,.12)
        for tip in (-1,1):box('Connector end wall',(.75,5.85,3.65),(mid+tip*(span/2+.7),face-2.9,z+.45),dark,.10)
        for i in range(count):
            lng=3.46 if i%5 in (0,1) else 3.05
            box('SATA '+label+' | contact '+str(i+1),(.65,lng,.10),(x+offset+1.45+i*1.27,face-2.86,z+.445),gold,.045)

def barcode(at,w,h):
    x,y,z=at; pattern=(1,2,1,1,3,2,1,2,2,1,3,2,1,1,2,3,1,1,2,1,3,1,2,2,1,2); pitch=w/(sum(pattern)+len(pattern));pos=x
    for count in pattern:
        bar=count*pitch;box('Printed serial bar',(bar,h,.027),(pos+bar/2,y,z),ink,0);pos+=bar+pitch

begin('sata-ssd-25','2.5 英寸 SATA 固态盘','薄型固态盘。插头朝向缺口端，长口接 15 针电源，短口接 7 针数据。','通用 2.5 英寸、约 100 × 69.85 × 7 mm 外形，底部孔距 61.72 × 76.6 mm；外壳与印刷自行设计。')
drive_shell(69.85,100,5.3,3.45,coat)
mount25=[(x,y) for x in (-30.86,30.86) for y in (-35,41.6)]
rounded('Bottom plate | tapped bosses',69.25,99.4,2.6,.8,(0,-.1,.40),steel,[circle(1.55,q,14) for q in mount25],b=.08)
rounded('Hairline top lid',69.8,99.6,2.5,.8,(0,0,6.45),steel,b=.12)
rounded('Printed black faceplate',57,64,2.7,.12,(0,-7,6.91),dark,b=.025)
box('Teal identity stripe',(3,64,.11),(-25.2,-7,7.01),teal,0)
words('SATA',(-20,6,7.02),8.8,ivory);words('SOLID STATE DRIVE',(-19,-3,7.02),3.15,ivory)
words('2.5   /   6 Gb/s',(-19,-15,7.02),3.4,ivory);words('SERVICE SERIES',(-19,-28,7.02),2.5,teal)
for x in (-30,30):
    for y in (-43,42):fastener((x,y,6.86),1.7)
sata(69.85,100,3.1);finish()

begin('sata-hdd-35','3.5 英寸 SATA 机械盘','台式机械硬盘。带冲压上盖、底面电机和逻辑板，可平放入 3.5 英寸托架。','通用 3.5 英寸约 146.99 × 101.6 × 26.1 mm 外形；底部安装孔横向 95.25 mm，使用约 101.6 mm 的纵向跨度。局部结构为示意。')
drive_shell(101.6,146.99,20.10,13.20,coat)
mount35=[(x,y) for x in (-47.625,47.625) for y in (-53.8,47.8)]
for x,y in mount35:
    rounded('Cast threaded support foot',6.35,10,1.1,3.8,(x,y,2.0),steel,[circle(1.64,n=16)],b=.12)
rounded('Lid gasket',100.7,146.4,4.1,.75,(0,0,23.50),rubber,b=.12)
rounded('Stamped aluminium cover',100.4,146.0,4.1,1.15,(0,0,24.30),silver,b=.25)
plate('Raised cover pressing',[(-45,-53),(-40,-65),(35,-65),(45,-54),(45,38),(37,61),(26,66),(-24,66),(-42,55),(-45,38)],.83,silver,(0,0,25.03),bevel=.30)
for x,y in [(-44,-63),(44,-63),(-44,-3),(44,-3),(-39,62),(39,62)]:fastener((x,y,24.98),2.18)
rounded('Product label',74,82,2.2,.12,(0,2,25.52),ivory,b=.03)
box('Label color band',(73,9,.1),(0,37,25.59),teal,.02)
words('ARCHIVE',(-32,18,25.61),8.3,ink);words('3.5  SERIAL ATA',(-31,10,25.61),3.5,ink)
for i,txt in enumerate(['DESKTOP HARD DRIVE','SATA 6 Gb/s   /   7200 RPM','HANDLE BY EDGES','DC 5 V   /   12 V']):words(txt,(-31,1-i*5,25.61),2.65,ink)
barcode((-31,-26,25.62),41,5.8);words('HDD  /  35',(-31,-34,25.61),2.15,ink)
disk('HDD spindle motor casting',24,2.4,(0,-27,2.8),steel,48)
disk('HDD spindle bearing',8.8,.8,(0,-27,1.54),nickel,32)
rounded('Logic board',80,52,3.1,1.15,(0,39,2.75),pcb,[circle(1.1,(-35,-20)),circle(1.1,(34,19))],b=.08)
for x,y,w,h in [(-15,34,15,15),(10,43,13,8),(22,29,7,7)]:box('Logic package',(w,h,1.05),(x,y,1.68),dark,.32)
for i in range(11):box('Board solder pad',(1.35,3,.20),(-29+i*4.6,57,2.08),gold,.04)
sata(101.6,146.99,6.1);finish()

begin('north-ssd-mounting-tray','2.5 英寸固态盘托板','四枚底部 M3 螺丝固定硬盘。折耳与后侧开口便于插线和抓取。','独立通用托板，以所配 2.5 英寸硬盘底面孔距 61.72 × 76.6 mm 对位；机箱扣位为示意。')
holes=[circle(1.8,q,18) for q in mount25]+[rr(19,54,4,(-13,2)),rr(19,54,4,(13,2))]
rounded('SSD carrier | pierced pan',76,106,4,1.4,(0,0,.7),steel,holes,b=.13)
for x in (-37.3,37.3):
    rounded('Folded side wall',88,6,1.4,1.3,(x,0,3.4),coat,[rr(17,2.4,1,(-22,0)),rr(17,2.4,1,(22,0))],(90,0,90),.12)
rounded('Latch tab',25,15,2.5,1.5,(0,-55,.75),steel,[circle(2.0,(0,-2),16)],b=.15)
for x in (-24,24):box('Rear locating tongue',(9,12,1.5),(x,54,1.3),steel,.40)
finish()

begin('north-hdd-drive-sled','3.5 英寸硬盘抽拉架','将硬盘放在缓冲垫上，底部上螺丝后沿导轨插入。手柄端与硬盘插头端相对。','按所配 3.5 英寸硬盘、95.25 × 101.6 mm 安装孔布置。源机箱中的硬盘笼为简化占位，此抽拉架为通用示意。')
holes=[circle(3.4,q,18) for q in mount35]+[rr(29,96,5,(x,-2)) for x in (-22,22)]+[rr(11,20,3,(0,y)) for y in (-47,0,47)]
rounded('HDD sled | stamped floor',107,154,4,1.4,(0,0,.7),steel,holes,b=.14)
for x,y in mount35:
    plate('Shock mounting bush',circle(4.8,n=24),2.8,rubber,(x,y,1.95),holes=[circle(1.8,n=16)],bevel=.16)
for x in (-52.9,52.9):
    rounded('Side retaining rail',145,12,2.2,1.25,(x,0,6.1),coat,[rr(20,4.5,1.8,(y,0)) for y in (-45,0,45)],(90,0,90),.12)
rounded('Front draw handle',69,15,4.7,3.4,(0,-81,3.8),dark,[rr(53,6.2,2.4)],b=.35)
for x in (-42,42):box('Latch shoulder',(14,11,5.5),(x,-73,3.15),dark,.95)
finish()

# Height-adjustable GPU support and optional 240 mm AIO.
begin('gpu-adjustable-support','显卡可调支撑柱','磁吸底座置于平整的电源仓顶，转动滚花套筒并用软垫承托显卡外端。','通用机箱内支撑柱示意，当前高度约 79 mm。升降行程、承载能力和机箱内部净空未作实物验证。')
disk('Non-slip magnetic base pad',14.5,2,(0,0,1),rubber,40)
disk('Machined magnetic base',15.2,4.6,(0,0,4.1),coat,48,b=.50)
disk('Base shoulder',11.4,3.2,(0,0,7.2),steel,36,b=.35)
disk('Telescoping lower body',7.2,37,(0,0,25),coat,32,b=.35)
def knurl(name,r,h,z):
    n=48;levels=[(-h/2,r-.7),(-h/2+.65,r),(h/2-.65,r),(h/2,r-.7)];vs=[]
    for iz,(dz,rad) in enumerate(levels):
        for i in range(n):
            d=rad-(.46 if i%2 else 0);t=2*math.pi*(i+(iz-1)*.33)/n;vs.append((d*math.cos(t),d*math.sin(t),dz))
    fs=[tuple(reversed(range(n))),tuple(range(3*n,4*n))]
    for k in range(3):
        fs.extend((k*n+i,k*n+(i+1)%n,(k+1)*n+(i+1)%n,(k+1)*n+i) for i in range(n))
    mesh(name,vs,fs,steel,(0,0,z))
knurl('Knurled locking nut',8.7,8.6,44.0)
disk('Upper adjustment stud',4.9,22,(0,0,58),nickel,28,b=.08)
pts=[]
for i in range(281):
    t=2*math.pi*i/20;pts.append((4.88*math.cos(t),4.88*math.sin(t),47.8+i*.067))
curve('Visible helical thread',pts,.35,steel,False)
disk('Top swivel flange',8.4,4.1,(0,0,69.1),steel)
rounded('Support saddle',26,18,4,3.7,(0,0,72.7),coat,b=.42)
rounded('Non-marring contact pad',25,17,3.6,3.4,(0,0,76.1),rubber,b=.45)
for x in (-8,-4,0,4,8):box('Grip rib',(.8,12,.55),(x,0,77.84),rubber,.18)
finish()

begin('aio-240-cooling-loop','240 mm 一体式水冷总成','选装件。泵头、铜底、封闭双管和裸冷排成套拿取。两个 120 mm 风扇位留给库中的风扇。','通用 120 × 2 风位、105 mm 风扇孔距及 AM5 54 × 90 mm 扣位；冷排主体 120 × 272 × 27 mm，管路为展示姿态。')
rx=-66
for y in (-129,129):rounded('Radiator end tank',119,14,3.8,26,(rx,y,13.5),coat,b=1.1)
for x in (-57,57):
    box('Rolled radiator outer wall',(3.0,253,26),(rx+x,0,13.5),coat,1.0)
    for z in (1.0,26.0):
        holes=[circle(1.75,(0,y),18) for y in (-112.5,-7.5,7.5,112.5)]
        rounded('Fan mounting rail',14.7,252,2.0,1.9,(rx+52.5*(1 if x>0 else -1),0,z),steel,holes,b=.13)
for k in range(11):box('Coolant flat tube',(1.55,245,16),(rx-50+10*k,0,13.5),coat,.28)
# One folded sheet per channel, repeated in Y. The louver faces exist on both fin banks.
for side_z in (5.0,21.6):
    for k in range(10):
        vs=[];fs=[];cx=rx-45+10*k
        for j in range(81):
            y=-120+3*j; x=cx+(-4.3 if j%2==0 else 4.3)
            vs.extend([(x,y-.15,side_z-2.15),(x,y+.15,side_z-2.15),(x,y+.15,side_z+2.15),(x,y-.15,side_z+2.15)])
        for j in range(80):
            i=j*4;fs.extend((i+a,i+(a+1)%4,i+4+(a+1)%4,i+4+a) for a in range(4))
        fs.extend([(3,2,1,0),(320,321,322,323)])
        ob=mesh('Folded aluminium fins',vs,fs,steel)
        import bmesh
        bm=bmesh.new();bm.from_mesh(ob.data);bmesh.ops.recalc_face_normals(bm,faces=bm.faces);bm.to_mesh(ob.data);bm.free()
px,py=80,-23
rounded('AM5 mounting frame',68,99,8,2.3,(px,py,5.5),steel,[rr(48,71,10)]+[rr(4.4,6.2,1.8,(x,y)) for x in (-27,27) for y in (-45,45)],b=.12)
disk('Machined copper thermal contact',27.5,3.5,(px,py,2.0),copper,48,b=.42)
disk('Attach ring',30.5,4.2,(px,py,5),coat,48,b=.45)
disk('Pump housing',30.0,22.8,(px,py,17.8),dark,56,b=1.45)
disk('Top bezel satin aluminium',28.6,1.9,(px,py,29.2),steel,48,b=.43)
disk('Status ring',25.8,1.0,(px,py,30.35),teal,48,b=.18)
disk('Pump cover',24.6,1.12,(px,py,30.98),coat,48,b=.32)
words('FLOW',(px,py-2.1,31.58),7.5,ivory,'CENTER')
for i in (-1,1):
    tx=rx+26*i;end=(px+14*i,py+23,19)
    curve('Braided EPDM | '+('return' if i<0 else 'feed'),[(tx,133,14),(tx,155,17),(tx+9,174+9*i,37),(rx+88+15*i,169+9*i,55+8*i),(px+28*i,83,64+9*i),(end[0],py+54,34),end],4.65,rubber)
    for base,labels in [((tx,136,14),'Tank'),(end,'Pump')]:
        for j,(radius,depth) in enumerate(((6.4,4.6),(5.6,3.2),(5.15,2.1))):
            disk(labels+' hose ferrule',radius,depth,(base[0],base[1]+j*3.2,base[2]),steel if j==0 else dark,20,(90,0,0),.20)
finish()

# The GLBs share one neutral local pivot convention. The .blend is an exploded library table.
layout=[(-.90,.48,0),(-.71,.48,0),(-.41,.46,0),(-.08,.47,0),(.20,.49,0),(.47,.49,0),(.77,.50,0),(.94,.50,0),(-.72,.03,0),(-.53,.03,0),(-.34,.03,0),(-.12,.03,0),(.09,.03,0),(.38,.03,0)]
for rec,offset in zip(assets,layout):roots[rec['id']].location=offset
assert len(assets)==len(layout)==14
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type=='VIEW_3D':
            view=area.spaces.active;view.region_3d.view_distance=2.38;view.region_3d.view_location=(0,.27,.15)
            view.region_3d.view_rotation=Vector((1.2,1.8,-1.12)).to_track_quat('-Z','Y');view.overlay.show_overlays=False
            view.shading.color_type='MATERIAL';view.shading.show_cavity=True;view.clip_start=.0005
bpy.ops.object.select_all(action='DESELECT')
S['library_units']='1 BU = 1 m. One collection per reusable part. GLBs +Y up.'
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'north-caseparts.blend'),compress=True)
(OUT/'manifest.json').write_text(json.dumps({'assets':assets},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
