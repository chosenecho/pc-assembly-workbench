"""Rebuild with Blender 4.5+: blender -b -t 2 --python build_mounting.py.
All geometry parameters are in millimeters. Public output is in meters.
Optional DSH Blender sweep module is used when installed."""
import bpy, bmesh, json, math, os, sys
from pathlib import Path
from mathutils import Vector, Matrix
from mathutils.geometry import delaunay_2d_cdt
from math import sin, cos, pi, tau

OUT = Path(__file__).resolve().parent
PARTS = OUT / 'parts'
PARTS.mkdir(exist_ok=True)
SPEC = json.loads((OUT.parent / 'spec.json').read_text(encoding='utf-8-sig'))
assert '1 meter' in SPEC['units']
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.unit_settings.system = 'METRIC'
sc.unit_settings.scale_length = 1.0
sc.unit_settings.length_unit = 'MILLIMETERS'
bpy.context.preferences.filepaths.save_version = 0
plugin_dir = Path(os.environ.get('DSH_BLENDER_CORE', Path.home() / '.dsh/profiles/desktop/node_modules/dsh-blender-plugin/runtime/py/core'))
sweep = None
if (plugin_dir / 'offline_bootstrap.py').is_file():
    sys.path.insert(0, str(plugin_dir))
    from offline_bootstrap import boot
    runtime = boot(['sweep'])
    sweep = runtime['kapi']('sweep')

def mat(name, rgb, metal, rough):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF')
    for key, val in [('Base Color', (*rgb,1)), ('Metallic',metal), ('Roughness',rough)]:
        bs.inputs[key].default_value = val
    return m

iron = mat('Stamped zinc steel', (.53,.58,.61), .83,.33)
mach = mat('Turned nickel', (.64,.65,.64), .89,.25)
wire = mat('Polished spring wire', (.69,.74,.76), .93,.23)
gun = mat('Black phosphate steel', (.079,.088,.098), .77,.32)
poly = mat('Glass-filled black polymer', (.042,.046,.05), .035,.40)
dark = mat('Matte molded underside', (.023,.025,.028), .04,.57)
gray = mat('Grey NM-APS sleeve', (.34,.35,.35), .02,.47)
blackal = mat('Anodized graphite', (.09,.11,.13), .81,.33)
edge = mat('Machined edge', (.49,.54,.55), .81,.31)
padmat = mat('Soft thermal interface', (.46,.56,.64), .01,.72)
film = mat('Blue protective liner', (.043,.29,.47), .17,.26)
cyan = mat('Pull-tab print', (.53,.86,.89), .03,.43)
white = mat('Molded orientation mark', (.60,.61,.57), .12,.5)

assets = []
def begin(slug, label, use, basis, pivot='原点为安装面中心，沿 +Z 提起。'):
    global coll, root, origin
    coll = bpy.data.collections.new(slug)
    sc.collection.children.link(coll)
    root = bpy.data.objects.new(slug, None)
    root.empty_display_type = 'PLAIN_AXES'
    root.empty_display_size = .003
    root['pivot_blender'] = pivot
    coll.objects.link(root)
    origin = Vector((0,0,0))
    item = dict(id=slug, name=label, file='parts/'+slug+'.glb', use=use, basis=basis)
    assets.append((item, coll, root))

def geo(name, verts, faces, material, smooth=False):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple((Vector(v)-origin)*.001) for v in verts], [], faces)
    me.update()
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    ob.parent = root
    me.materials.append(material)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for p in me.polygons: p.use_smooth = len(p.vertices)==4
        me.set_sharp_from_angle(angle=math.radians(37))
    return ob

def circle(x,y,r,n=28):
    return [(x+r*cos(tau*i/n),y+r*sin(tau*i/n)) for i in range(n)]

def cham(x,y,w,h,c):
    a,b = w/2,h/2
    return [(x+u,y+v) for u,v in [(-a+c,-b),(a-c,-b),(a,-b+c),(a,b-c),(a-c,b),(-a+c,b),(-a,b-c),(-a,-b+c)]]

def inside(point, loop):
    x,y = point; yes=False
    for i,(ax,ay) in enumerate(loop):
        bx,by=loop[(i+1)%len(loop)]
        if (ay>y)!=(by>y) and x<(bx-ax)*(y-ay)/(by-ay)+ax: yes=not yes
    return yes

def prism(name, outline, z0, z1, material, holes=(), plane='xy', bevel=0):
    loops=[outline,*holes]; cut=[]; points=[]
    for loop in loops:
        k = len(points); points.extend(loop)
        cut.extend((k+i,k+(i+1)%len(loop)) for i in range(len(loop)))
    verts2, _, cap, mapping, _, _ = delaunay_2d_cdt([Vector(p) for p in points],cut,[],0,.00001)
    old_to_new = {j:i for i,group in enumerate(mapping) for j in group}
    n=len(verts2); faces=[]
    for ids in cap:
        mid=sum((verts2[i] for i in ids),Vector((0,0)))/len(ids)
        if inside(mid,outline) and not any(inside(mid,h) for h in holes):
            faces.extend((tuple(reversed(ids)),tuple(i+n for i in ids)))
    for a,b in cut:
        a,b = old_to_new[a],old_to_new[b]
        faces.append((a,b,b+n,a+n))
    def at(a,b,h):
        if plane=='yz': return (h,a,b)
        if plane=='xz': return (a,h,b)
        return (a,b,h)
    vs=[at(a,b,h) for h in (z0,z1) for a,b in verts2]
    o=geo(name,vs,faces,material)
    if bevel:
        mod=o.modifiers.new('Edge tool radius', 'BEVEL'); mod.width=bevel*.001; mod.segments=2; mod.limit_method='ANGLE'
        mod=o.modifiers.new('Stamped face normals','WEIGHTED_NORMAL'); mod.keep_sharp=True
    return o

def turned(name, levels, material, n=32, pos=(0,0,0), axis='z', closed=False):
    vs=[]; fs=[]; x,y,z=pos
    for r,h in levels:
        for i in range(n):
            t=tau*i/n; rad=r(t) if callable(r) else r; a,b=rad*cos(t),rad*sin(t)
            vs.append((x+a,y+b,z+h) if axis=='z' else (x+h,y+a,z+b) if axis=='x' else (x+a,y+h,z+b))
    ring_count=len(levels)
    for j in range(ring_count if closed else ring_count-1):
        k=(j+1)%ring_count
        fs.extend((j*n+i,j*n+(i+1)%n,k*n+(i+1)%n,k*n+i) for i in range(n))
    if not closed:
        fs.extend((tuple(reversed(range(n))),tuple((ring_count-1)*n+i for i in range(n))))
    return geo(name,vs,fs,material,True)

def sleeve(name, ri, ro, z0,z1, material, x=0, y=0, b=.18):
    return turned(name,[(ri,z0+b),(ri+b,z0),(ro-b,z0),(ro,z0+b),(ro,z1-b),(ro-b,z1),(ri+b,z1),(ri,z1-b)],material,pos=(x,y,0),closed=True)

def rounded_path(raw, rounding):
    pts=[Vector(p) for p in raw]; out=[pts[0]]
    for a,b,c in zip(pts,pts[1:],pts[2:]):
        v,w=a-b,c-b; d=min(rounding, v.length*.42,w.length*.42)
        start=b+v.normalized()*d; end=b+w.normalized()*d
        out.extend((1-t)**2*start+2*t*(1-t)*b+t*t*end for t in (0,.25,.5,.75,1))
    return out+[pts[-1]]

def tube(name, coords, radius, material, segments=10):
    path=[list((Vector(p)-origin)*.001) for p in coords]
    if sweep:
        result = sweep('build',dict(name=name,path=path,profile=dict(type='circle',radius=radius*.001,segments=segments),collection=coll.name))
        if isinstance(result,str): result=json.loads(result)
        if not result.get('ok'): raise ValueError(result)
        ob=bpy.data.objects[result['name']]; ob.parent=root; ob.data.materials.append(material)
    else:
        cu=bpy.data.curves.new(name,'CURVE'); cu.dimensions='3D'; cu.resolution_u=1; cu.bevel_depth=radius*.001; cu.bevel_resolution=2; cu.use_fill_caps=True
        spl=cu.splines.new('POLY'); spl.points.add(len(path)-1)
        for pt,co in zip(spl.points,path): pt.co=(*co,1)
        ob=bpy.data.objects.new(name,cu); coll.objects.link(ob); ob.parent=root; ob.data.materials.append(material)
    return ob

def screw(name, radius, length, thread_len, pitch, head, head_h, matl, captive=False):
    # Origin at the tip. Smooth shank above the helical portion passes through the mounting part.
    levels=[(radius*.68,0)]
    count=max(6,round(thread_len/pitch*5))
    for i in range(count+1):
        z=.22+(thread_len-.22)*i/count
        def thread(a,z=z):
            f=(z/pitch-a/tau)%1; return radius*(.81+.19*(1-abs(2*f-1)))
        levels.append((thread,z))
    levels.append((radius*.83,thread_len+.12))
    if captive:
        levels.extend([(radius*.76,thread_len+.30),(radius*.76,length-1.0),(radius*.95,length-.5)])
    levels.extend([(radius*.94,length-.12),(head*.89,length),(head,length+.21),(head,length+head_h*.52),(head*.88,length+head_h*.9),(head*.68,length+head_h)])
    def cross(a):
        ab=min(abs(sin(a)),abs(cos(a))); return min(head*.63,head*.17/max(ab,1e-6))
    levels.extend([(lambda a:cross(a)*1.055,length+head_h),(cross,length+head_h*.97),(lambda a:cross(a)*.69,length+head_h*.45)])
    return turned(name,levels,matl,n=32)

def tick(name,x,y,sz,z,material=white,flip=1):
    return prism(name,[(x-sz*.5,y-flip*sz*.3),(x+sz*.5,y-flip*sz*.3),(x,y+flip*sz*.48)],z,z+.065,material)

def ribs(name, x,y, widths, step, size, height, m):
    for i,w in enumerate(widths):
        prism(name+' %02d'%(i+1),cham(x,y+(i-(len(widths)-1)*.5)*step,w,size,min(.22,size/3)),height,height+.23,m)

# AM5 uses a 54 x 90 mm cooler pattern. The old board's decorative rails are at +/-37 mm.
stock='AM5 散热器四孔按 54 × 90 mm 布置；现有主板示意轨位于 ±37 mm，新轨定位为 ±45 mm。'
begin('am5-backplate','AM5 插槽背板','留在主板背面，四个螺套朝向主板；拆原厂塑料轨时保留背板。',stock+' 中央窗口、冲压筋与绝缘层为拆装示意。','原点为背面钢板基面中心，螺套朝 +Z 穿过主板。')
back=[(-30,-51),(30,-51),(34,-47),(34,-38),(29,-32),(29,32),(34,38),(34,47),(30,51),(-30,51),(-34,47),(-34,38),(-29,32),(-29,-32),(-34,-38),(-34,-47)]
hole_xy=[(x,y) for x in (-27,27) for y in (-45,45)]
center=cham(0,0,37.5,37.5,2)
holes=[center]+[circle(x,y,2.45) for x,y in hole_xy]+[circle(x,y,1.8) for x,y in [(-22,22),(22,22),(0,-24)]]
prism('Backplate steel stamping',back,0,1.7,gun,holes,bevel=.20)
skin=[(x*.975,y*.975) for x,y in back]
prism('Electrical insulation facing PCB',skin,1.7,1.94,dark,holes,bevel=.06)
for x,y in hole_xy:
    sleeve('Threaded backing boss',1.45,2.95,1.75,5.75,iron,x,y)
for x in (-24,24):
    prism('Pressed stiffening rib',cham(x,0,2.2,36,1),-.63,.15,gun,bevel=.2)
for y in (-35,35):
    prism('Transverse stiffening bead',cham(0,y,44,2.8,1),-.63,.15,gun,bevel=.23)

def flip_y(points,side): return [(x,y*side) for x,y in points]
for side,label in ((1,'upper'),(-1,'lower')):
    begin('am5-stock-rail-'+label,'AM5 原厂塑料轨 · '+('上' if side==1 else '下'),'原点置于两孔中点，突出挂耳朝插槽外侧。卸下本轨两颗螺丝后提起。', stock)
    contour=[(-32,-3.8),(-30,-5.6),(-21,-5.6),(-17,-3.3),(17,-3.3),(21,-5.6),(30,-5.6),(32,-3.8),(32,3.8),(30,5.6),(19,5.6),(15,4.6),(-15,4.6),(-19,5.6),(-30,5.6),(-32,3.8)]
    prism('Moulded retention bridge',flip_y(contour,side),0,4.4,poly,[circle(x,0,2.12) for x in (-27,27)],bevel=.35)
    for x in (-27,27):
        sleeve('Recessed bolt collar',3.9,5.0,4.4,6.7,poly,x)
    prism('Stiff upper beam',cham(0,side*.4,42,4.1,1.1),4.0,6.6,poly,bevel=.4)
    hook=[(-2.8,3.7),(3.1,3.7),(3.4,6.2),(7.3,6.2),(7.3,8.25),(4.5,9),(-2.5,8.5)]
    # The side outline is (Y,Z). Mirror only its lateral coordinate.
    hook_profile = [(side*y, z) for y,z in hook]
    prism('Claw with catch undercut',hook_profile,-5.3,5.3,poly,plane='yz',bevel=.33)
    for x in (-16,-10,10,16): prism('Injection gusset',cham(x,side*.3,1.2,6.1,.25),3.7,5.9,poly,bevel=.20)
begin('am5-stock-rail-screw','原厂轨固定螺丝','每轨两颗，共四颗。十字槽朝上，原点在螺纹尖端。',stock+' 螺纹与头型为视觉近似。','螺尖原点，旋转轴 Z。')
screw('Cross-recess stock bolt',1.75,9.4,6.2,.78,3.45,2.12,gun)

frame_basis='按现有 Ryzen 7 7700X 的 40 mm 封装和主板 51 × 49 mm 压框包络取形，活动面与轴位为项目示意。'
begin('am5-load-frame','AM5 金属压框','原点位于上边铰轴中点，可绕局部 X 轴翻起。压舌对着压杆凸轮。',frame_basis,'铰轴中点；绕局部 X 轴开合。')
origin=Vector((0,23,2.2))
frame=[(-21,-24.5),(21,-24.5),(25.5,-20.3),(25.5,17.5),(21.8,21.2),(17,21.2),(15,23),(-15,23),(-17,21.2),(-21.8,21.2),(-25.5,17.5),(-25.5,-20.4)]
window=[(-15.8,-18.9),(15.8,-18.9),(19.2,-15.6),(19.2,-9.5),(18,-8.4),(18,8.4),(19.2,9.5),(19.2,15.6),(15.8,18.5),(-15.8,18.5),(-19.2,15.6),(-19.2,9.5),(-18,8.4),(-18,-8.4),(-19.2,-9.5),(-19.2,-15.6)]
prism('Stamped aperture and side pressure lands',frame,.55,1.7,iron,[window],bevel=.23)
for x in (-21.4,21.4):
    prism('Embossed side cheek',cham(x,0,2.0,30,.72),1.56,2.48,iron,bevel=.26)
for x in (-12.8,12.8):
    turned('Rolled hinge eye',[(1.07,-2.8),(1.7,-2.8),(1.7,2.8),(1.07,2.8)],mach,24,(x,23,2.2),'x',True)
prism('Lower cam tongue',cham(0,-24.6,14,4.4,1.0),.44,1.67,iron,bevel=.28)
tick('Pin-one triangle',-20.9,-18.9,2.15,1.70,gun)
begin('am5-actuation-lever','AM5 压杆','短横杆与压框下边凸舌相接。相对压框铰轴，压杆枢轴取 X +11.3、Y −47.5 mm；长柄沿 +Y 贴右侧，绕 X 开合。',frame_basis,'凸轮轴中点；绕局部 X 轴开合。')
lever=[(-15,0,0),(-13.1,0,0),(-11.5,1.45,.62),(-5.1,1.45,.62),(-3.4,0,0),(12.8,0,0),(14.2,2.3,0),(14.2,39.3,-.15),(15.0,44.5,.8),(18.1,47,1.55),(20.1,45.7,1.9)]
tube('Bent lever and offset cam',rounded_path(lever,2.1),.98,wire,14)
begin('am5-socket-protector','AM5 插槽保护盖','有筋面向上，三角标记与插槽一角对齐；松脱时从边缘凸耳拿起。',frame_basis+' 保留与压框对应的定位卡脚。')
prism('Socket dust-cap face',cham(0,0,42.1,41.4,2.2),1.45,2.56,poly,bevel=.32)
prism('Recessed underside skirt',cham(0,0,37.8,37.2,1.8),.4,1.47,dark,[cham(0,0,35.2,34.8,1.1)],bevel=.17)
for x in (-12.7,12.7):
    for s in (-1,1): prism('Snap undercut',cham(x,s*19.7,4.9,2.1,.3),0,1.5,poly,bevel=.22)
for s in (-1,1):
    for j in range(5):
        y=3.2*j-6.4; x=s*11; outline=[(x-4.2,y-.6),(x+2.9,y-.6),(x+4.3,y+.6),(x-2.8,y+.6)]
        prism('Moulded anti-slip rib',outline,2.51,3.07,poly,bevel=.16)
tick('Pin-one corner',-16,-16,4.1,2.56,white)
prism('Lift tab',cham(0,-21.0,12.5,4.7,1.0),1.5,2.5,poly,bevel=.28)

bridge_basis='两端通孔中心相距 54 mm。成对桥安在主板纵向 ±45 mm，靠内的螺柱对齐旧 NH-D15S 资产 72 mm 弹簧螺丝中心距；板形为项目适配。'
for side,slug,title in [(1,'upper','上'),(-1,'lower','下')]:
    begin('secufirm2-bridge-'+slug,'SecuFirm2 安装桥 · '+title,'原点在两端通孔连线中心，凸起螺柱朝向 CPU 中心，隔柱托住两端。',bridge_basis)
    outline=[(-32,-3),(-29.5,-5.5),(-19,-5.5),(-9,-12.2),(-5,-14.1),(5,-14.1),(9,-12.2),(19,-5.5),(29.5,-5.5),(32,-3),(32,3),(29.5,5.5),(18.2,5.5),(12.7,3),(6.6,-.4),(-6.6,-.4),(-12.7,3),(-18.2,5.5),(-29.5,5.5),(-32,3)]
    cutouts=[circle(x,0,2.04) for x in (-27,27)]
    prism('Curved stamped mounting bridge',flip_y(outline,side),0,2.0,iron,cutouts,bevel=.23)
    y=-9*side
    boss=[(3.8,1.9),(3.8,2.25),(2.65,2.8),(1.85,3.05)]
    for k in range(26):
        z=3.15+k*.13
        boss.append((lambda a,z=z: 1.57+.26*(1-abs(2*((z/.65-a/tau)%1)-1)),z))
    boss.extend([(1.54,6.65),(1.38,6.88)])
    turned('Swaged threaded stud',boss,mach,28,(0,y,0))
    for x in (-17,17): prism('Raised press bead',cham(x,-side*1.4,7,1.35,.56),1.98,2.53,iron,bevel=.19)
    tick('CPU side witness',0,-side*4,2.8,2.0,gun,-side)
begin('secufirm2-spacer','SecuFirm2 灰色隔柱','四只同件分别套在背板四孔上，平面承托钢桥，长螺丝穿过中孔。','灰色 AMD 间隔套按装机模型近似，内孔 4.4 mm，高 11 mm。')
turned('Stepped polymer sleeve',[(2.2,.30),(2.50,0),(4.9,0),(5.2,.35),(5.2,1.15),(4.8,1.55),(4.8,9.15),(5.15,9.62),(5.15,10.68),(4.82,11),(2.55,11),(2.2,10.65)],gray,36,closed=True)
begin('secufirm2-long-screw','SecuFirm2 长固定螺丝','每桥两颗，穿过桥和灰色隔柱拧入原装背板。原点为螺尖。',bridge_basis+' 杆长 18 mm，螺纹为视觉近似。','螺尖原点，旋转轴 Z。')
screw('Long PH mounting screw',1.75,18,6.7,.80,3.6,2.0,mach)
begin('secufirm2-spring-seat','SecuFirm2 弹簧压紧螺丝座','冷头横梁两端各一套，螺套朝下与桥柱同轴，交替旋紧。',bridge_basis+' 弹簧、螺座和限位盘为同一可取用总成。','下端套口中心，旋转轴 Z。')
turned('Captured female screw and drive',[(1.92,0),(2.18,0),(2.34,.3),(2.34,8.8),(3.72,8.8),(3.9,9.05),(3.9,10.23),(3.45,10.72),(lambda a:min(2.33,.53/max(min(abs(sin(a)),abs(cos(a))),1e-6)),10.72),(lambda a:min(1.67,.38/max(min(abs(sin(a)),abs(cos(a))),1e-6)),9.68),(1.2,9.18),(1.92,5.3),(1.92,2.95)],mach,40,closed=True)
sleeve('Bottom spring perch',2.45,4.05,.35,1.05,gun,b=.12)
helix=[(3.04*cos(tau*4.5*i/132),3.04*sin(tau*4.5*i/132),1.31+7.12*i/132) for i in range(133)]
tube('Four and a half exposed spring coils',helix,.47,wire,9)

m2_basis='宽 23 mm；沿用现有 MSI B650 主板对应槽位散热盖包络，盖体细节、防脱结构与孔位为项目示意。'
for index,length in enumerate([116,108,96],1):
    begin('m2-shield-slot-'+str(index),'M.2 散热盖 · M2_'+str(index),'用于主板第 '+str(index)+' 槽；预松两端防脱钉，连盖一同向上取下，导热面在背面。',str(length)+' × 23 × 6.7 mm。'+m2_basis)
    l=length/2; yy=11.5; end=l-4.1; holes=[circle(x,0,1.48,24) for x in (-end,end)]
    outline=[(-l,-8.1),(-l+3.4,-yy),(l-7,-yy),(l,-4.5),(l,8.1),(l-3.4,yy),(-l+8,yy),(-l,3.5)]
    prism('Aluminium extrusion with through bores',outline,0,4.28,blackal,holes,bevel=.35)
    for x in (-end,end): sleeve('Captive fastener counterbore',2.68,3.6,4.25,5.1,blackal,x,b=.16)
    # Extruded angled cooling vanes and a bright witness face at their lead edge.
    for j in range(4):
        y=-7.95+j*4.4; offset=(j-1.5)*2.3
        rail=[(-l+9+offset,y),(l-13+offset,y),(l-10+offset,y+2.02),(-l+11.5+offset,y+2.02)]
        prism('Angled dissipating fin %02d'%(j+1),rail,4.22,6.7 if j in (0,3) else 6.25,blackal,bevel=.24)
    for j in range(3):
        x=-l+17.5+j*3.25
        prism('Diamond-cut corner detail',[(x,-6.9),(x+1.03,-6.9),(x+2.1,-6.14),(x+1.04,-6.14)],6.70,6.75,edge)
    # The thermal pad has its own file and can be removed from the cover.
begin('m2-shield-captive-screw','M.2 盖防脱螺钉','每盖两颗，松开后由细颈和挡圈留在盖上；原点在螺尖，局部 Z 为旋转轴。','依现有 23 mm 宽的 M.2 盖设置头部和防脱细颈，外观为示意。','螺尖原点，旋转轴 Z。')
screw('Undercut captive PH screw',1.03,7.65,2.73,.41,2.50,1.25,gun,True)
sleeve('Captive retaining washer',.80,1.78,3.0,3.37,mach,b=.065)
begin('m2-2280-thermal-pad','M.2 2280 导热垫','贴于散热盖底面，覆盖 SSD 发热件。离型膜是独立件。','现有 990 PRO 2280 的 80 × 22 mm 外廓；采用 72 × 18.8 × 1 mm 示意垫。')
prism('Compressible die-cut thermal pad',cham(0,0,72,18.8,1.1),0,1.0,padmat,bevel=.17)
begin('m2-thermal-pad-liner','M.2 导热垫离型膜','覆盖导热垫；蓝色拉耳位于 +X 端，沿长度揭起。原点为平直膜面的中心。','与本组 72 × 18.8 mm 导热垫匹配。膜厚与上翘拉耳为 VR 可见性近似。')
# A single continuous closed strip changes width and elevation at the peel tab.
stations=[(-36,8.45,0),(-35.15,9.3,0),(33.4,9.3,0),(35.1,8.5,.04),(36.1,5.0,.15),(38.1,4.55,.50),(40.2,4.55,1.50),(42.3,4.55,3.34),(43.3,3.68,4.43)]
vs=[]; fs=[]
for x,w,z in stations: vs.extend([(x,-w,z),(x,w,z),(x,w,z+.16),(x,-w,z+.16)])
for j in range(len(stations)-1):
    for k in range(4): fs.append((4*j+k,4*(j+1)+k,4*(j+1)+(k+1)%4,4*j+(k+1)%4))
fs.extend([(0,1,2,3),tuple(4*(len(stations)-1)+j for j in (3,2,1,0))]);geo('Continuous liner and curled pull tab',vs,fs,film)
prism('Peel direction arrow',[(25,-.51),(31,-.51),(31,-1.7),(34.5,0),(31,1.7),(31,.51),(25,.51)],.16,.198,cyan)
begin('m2-ez-rotary-latch','M.2 免工具旋扣','短舌转开后放低 SSD，绕局部 Z 轴转回，使舌尖压住半圆缺口。原点在旋轴底面。','参照 MSI EZ M.2 Clip 操作与 2280 尾部半圆缺口；高度与指拨造型为示意。','旋轴底面，转动轴 Z。')
turned('Slotted push rivet',[(1.05,0),(1.52,.25),(1.52,1.5),(2.16,1.68),(2.45,1.90),(2.45,2.53),(2.2,2.73)],dark)
pawl=[(-2.8,-1.6),(-1.4,-2.5),(1.1,-2.5),(4.85,-1.25),(5.65,-.5),(5.65,.55),(4.85,1.25),(1.1,2.5),(-1.4,2.5),(-2.8,1.6)]
prism('Turnable retaining tongue',pawl,2.62,3.78,poly,bevel=.16)
prism('Raised rotary thumb fin',cham(-.35,0,3.0,1.4,.42),3.65,5.62,poly,bevel=.22)

begin('ddr5-dimm-latch','DDR5 DIMM 弹出卡扣','插槽端部件。原点在横向转轴，绕局部 X 向外翻；底部顶脚抬起内存。对面实例绕 Z 转 180°。','参照原有 DIMM 槽宽 6.2 mm，卡扣转轴、下顶脚与上锁舌按近距操作示意。','枢轴中点，转动轴 X；−Y 指向插槽内部。')
sideprof=[(-4.2,-1.2),(-3.6,-1.7),(.65,-1.49),(2.25,.2),(3.3,4.0),(4.4,6.45),(3.7,7.28),(.1,7.0),(-2.25,5.49),(-3.1,4.25),(-2.05,3.70),(-.22,4.28),(0,2.0),(-.92,.38),(-4.05,-.20)]
prism('Eject foot and upper locking tooth',sideprof,-2.30,2.30,poly,plane='yz',bevel=.20)
turned('Dual moulded pivot bosses',[(.95,-2.91),(1.03,-2.72),(1.03,2.72),(.95,2.91)],dark,22,(0,0,0),'x')
for y,z in [(1.0,6.93),(1.9,7.0),(2.8,7.05)]: prism('Thumb ridging',cham(0,y,3.8,.47,.16),z,z+.26,poly,bevel=.07)
begin('pcie-x16-release-latch','PCIe x16 显卡释放卡扣','卡尾沿 −X 侧落入凹口。按下 +X 侧有纹拨片，卡扣绕局部 Y 轴打开。','参照主板 PCI_E1 槽宽 8 mm，鸭尾、枢轴和拇指接触面为操作示意。','枢轴中点，转动轴 Y；−X 朝插槽。')
latch=[(-6.5,1.8),(-6.0,.65),(-2.9,-.6),(-.6,-1.5),(2.1,-1.25),(3.2,.30),(8.9,2.4),(10.9,3.7),(10.5,5.0),(8.5,5.32),(2.6,3.15),(1.3,2.58),(-1.2,3.25),(-3.1,5.9),(-5.2,5.85),(-5.6,4.62),(-3.5,3.48),(-3.18,2.51)]
prism('Pivoted retaining tooth and paddle',latch,-2.95,2.95,poly,plane='xz',bevel=.25)
turned('Transverse pivot pins',[(1.03,-3.93),(1.15,-3.74),(1.15,3.74),(1.03,3.93)],dark,22,axis='y')
for j in range(3):
    x=6.05+j*1.08; z=4.26+j*.38
    prism('Press paddle grip',cham(x,0,.70,5.25,.21),z-.2,z+.28,poly,bevel=.12)

fan_basis='以旧 NH-D15S 中央风扇两端挂耳相距 92 mm、现有钢丝扣深约 31 mm 为参照。按安装姿态建模，钢丝走向和线径为项目近似。'
for side,slug,label in [(-1,'left','左'),(1,'right','右')]:
    begin('tower-fan-wire-'+slug,'塔扇钢丝扣 · '+label,'上、下端脚分别挂入同一侧风扇耳孔，中部拉环向散热鳍片侧扣合。原点在上下端脚中点。',fan_basis,'原点为两端脚中心的中点；北塔纵向沿 Blender Z。')
    path=[(-3.5,0,-46),(2.0,0,-46),(2.9,-2,-46),(2.9,-8.5,-45.5),(2.4,-12.0,-41),(1,-17,-39),(1,-22,-24),(1.6,-26,-15),(4,-29,-11),(5.1,-30.6,-6.4),(5.1,-30.6,6.4),(4,-29,11),(1.6,-26,15),(1,-22,24),(1,-17,39),(2.4,-12,41),(2.9,-8.5,45.5),(2.9,-2,46),(2,0,46),(-3.5,0,46)]
    tube('Single continuous bent spring wire',rounded_path([((x+3.5)*side,y,z) for x,y,z in path],2.5),.72,wire,12)

def bake(root, collection):
    # Export a single mesh per interactive asset, leaving named source features editable.
    graph=bpy.context.evaluated_depsgraph_get(); verts=[]; polygons=[]; normal=[]; slots=[]; ids=[]
    bpy.context.view_layer.update()
    for ob in collection.objects:
        if ob.type not in {'MESH','CURVE'}: continue
        ev=ob.evaluated_get(graph); mesh=ev.to_mesh(preserve_all_data_layers=True,depsgraph=graph)
        start=len(verts); mx=root.matrix_world.inverted() @ ob.matrix_world; nmx=mx.to_3x3().inverted().transposed()
        verts.extend(tuple(mx @ v.co) for v in mesh.vertices)
        for face in mesh.polygons:
            m=mesh.materials[face.material_index].original
            if m not in slots: slots.append(m)
            ids.append(slots.index(m)); polygons.append(tuple(start+i for i in face.vertices))
            normal.extend(tuple((nmx@mesh.corner_normals[k].vector).normalized()) for k in face.loop_indices)
        ev.to_mesh_clear()
    joined=bpy.data.meshes.new(root.name+' export mesh'); joined.from_pydata(verts,[],polygons); joined.update()
    for m in slots: joined.materials.append(m)
    for f,i in zip(joined.polygons,ids): f.material_index=i; f.use_smooth=True
    joined.normals_split_custom_set(normal)
    return joined

layout={
    'am5-backplate':(-130,90), 'am5-stock-rail-upper':(-49,115), 'am5-stock-rail-lower':(-49,86), 'am5-stock-rail-screw':(-40,62),
    'am5-load-frame':(42,124), 'am5-actuation-lever':(89,124),'am5-socket-protector':(143,103),
    'secufirm2-bridge-upper':(-126,19),'secufirm2-bridge-lower':(-126,-14),'secufirm2-spacer':(-73,4),'secufirm2-long-screw':(-52,4),'secufirm2-spring-seat':(-32,4),
    'm2-shield-slot-1':(69,23),'m2-shield-slot-2':(69,-11),'m2-shield-slot-3':(69,-44),'m2-shield-captive-screw':(145,12),
    'm2-2280-thermal-pad':(43,-78),'m2-thermal-pad-liner':(43,-107),'m2-ez-rotary-latch':(139,-65),
    'ddr5-dimm-latch':(-140,-66),'pcie-x16-release-latch':(-108,-66),'tower-fan-wire-left':(-79,-108),'tower-fan-wire-right':(-42,-108)
}
manifest=[]; baked=[]; triangle_counts=[]
for item, coll, r in assets:
    mesh=bake(r,coll); g=bpy.data.objects.new(item['id']+'_part',mesh); sc.collection.objects.link(g)
    g['part_id']=item['id']; g['pivot_blender']=r['pivot_blender']
    bpy.ops.object.select_all(action='DESELECT'); g.select_set(True); bpy.context.view_layer.objects.active=g
    bpy.ops.export_scene.gltf(filepath=str(OUT/item['file']),export_format='GLB',use_selection=True,export_yup=True,export_extras=True,export_texcoords=False,export_animations=False,export_cameras=False,export_lights=False)
    mesh.calc_loop_triangles(); triangle_counts.append(len(mesh.loop_triangles)); baked.append(mesh)
    bpy.data.objects.remove(g,do_unlink=True); manifest.append(item)
    x,y=layout[item['id']]; r.location=(x*.001,y*.001,0)

for a in bpy.context.screen.areas:
    if a.type=='VIEW_3D':
        a.spaces.active.clip_start=.0001; a.spaces.active.clip_end=10
        rv=a.spaces.active.region_3d; rv.view_rotation=Vector((-.25,.50,-1)).to_track_quat('-Z','Y'); rv.view_distance=.40; rv.view_location=(0,0,.005); rv.view_perspective='ORTHO'
        a.spaces.active.shading.color_type='MATERIAL'; a.spaces.active.overlay.show_extras=False; a.spaces.active.overlay.show_floor=False
bpy.ops.object.select_all(action='DESELECT')
sc['units']='1 BU = 1 m; source Z up; glTF Y up'
sc['layout']='Exploded parts tray. Each collection has one placement root. Its children retain local feature coordinates.'
for mesh in baked: mesh.use_fake_user=False
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'mounting.blend'),compress=True)
(OUT/'manifest.json').write_text(json.dumps({'assets':manifest},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
print('BUILT',len(assets),'GLB',sum(triangle_counts),'triangles; peak',max(triangle_counts))

def preview():
    # Fit individual meshes in projected camera coordinates to keep even tiny bolt heads legible.
    from mathutils import Euler
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc=bpy.context.scene
    caption_mat=mat('Caption ivory',(.91,.91,.88),0,.58)
    names=['Backplate','Stock rail / upper','Stock rail / lower','Stock bolt','Load frame','Cam lever','Socket cover','Bridge / upper','Bridge / lower','Spacer','Long screw','Spring fastener','M.2 shield / 1','M.2 shield / 2','M.2 shield / 3','Captive screw','Thermal pad','Peel liner','Rotating clip','DIMM ejector','PCIe release','Fan clip / left','Fan clip / right']
    for index,(item,label) in enumerate(zip(manifest,names)):
        bpy.ops.import_scene.gltf(filepath=str(OUT/item['file']))
        ob=next(o for o in bpy.context.selected_objects if o.type=='MESH'); mesh=ob.data
        a=math.radians(-39); b=math.radians(-23)
        if item['id'].startswith('tower-fan'): a=math.radians(-64); b=math.radians(-52)
        if 'screw' in item['id'] or 'spring-seat' in item['id']: a=math.radians(-53); b=math.radians(-30)
        rot=Matrix.Rotation(a,4,'X') @ Matrix.Rotation(b,4,'Z')
        pts=[rot @ v.co for v in mesh.vertices]
        xmin,xmax=min(v.x for v in pts),max(v.x for v in pts); ymin,ymax=min(v.y for v in pts),max(v.y for v in pts)
        scale=min(1.52/(xmax-xmin),.98/(ymax-ymin)); x=(index%6-2.5)*1.89; y=(1.5-index//6)*1.50
        ob.matrix_world=Matrix.Translation((x-scale*(xmin+xmax)/2,y+.12-scale*(ymin+ymax)/2,0)) @ Matrix.Diagonal((scale,scale,scale,1)) @ rot
        font=bpy.data.curves.new(label,'FONT'); font.body=label; font.align_x='CENTER'; font.size=.139; font.extrude=.0005
        lab=bpy.data.objects.new('Caption '+label,font); sc.collection.objects.link(lab); lab.location=(x,y-.61,0); font.materials.append(caption_mat)
    cam=bpy.data.cameras.new('Orthographic inspection camera'); camera=bpy.data.objects.new('Camera',cam); sc.collection.objects.link(camera); camera.location=(0,0,12); cam.type='ORTHO'; cam.ortho_scale=11.72; sc.camera=camera
    sc.render.engine='BLENDER_WORKBENCH'; s=sc.display.shading; s.light='STUDIO'; s.color_type='MATERIAL'; s.show_cavity=True; s.cavity_type='WORLD'; s.cavity_ridge_factor=1.25; s.cavity_valley_factor=1.25; s.show_specular_highlight=True; s.background_type='WORLD'
    if not sc.world: sc.world=bpy.data.worlds.new('World')
    sc.world.color=(.082,.10,.122); sc.view_settings.view_transform='Standard'; sc.render.film_transparent=False
    sc.render.resolution_x=1752; sc.render.resolution_y=930; sc.render.resolution_percentage=100; sc.render.image_settings.file_format='PNG'; sc.render.filepath=str(OUT/'mounting-preview.png'); bpy.ops.render.render(write_still=True)

if '--preview' in sys.argv: preview()
