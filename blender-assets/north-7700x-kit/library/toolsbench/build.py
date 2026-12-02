# Blender 4.5+ | blender -b --factory-startup --python build.py
# All design dimensions below are in millimetres. Work from this file's directory.
from pathlib import Path
import bpy, bmesh, json, math, os, sys, struct, hashlib
import numpy as np
from math import sin, cos, pi, tau, sqrt
from mathutils import Vector, Quaternion
OUT = Path(__file__).resolve().parent
PARTS = OUT / 'parts'
PARTS.mkdir(parents=True, exist_ok=True)
spec = json.loads((OUT.parent / 'spec.json').read_text(encoding='utf8'))
assert '1 meter' in spec['units'] and 'toolsbench' in spec['groups']
core = Path(os.environ.get('DSH_BLENDER_CORE', Path.home() / '.dsh/profiles/desktop/node_modules/dsh-blender-plugin/runtime/py/core'))
runtime = None
if (core / 'offline_bootstrap.py').is_file():
    sys.path.insert(0, str(core))
    import offline_bootstrap
    runtime = offline_bootstrap.boot(['sweep', 'audit'])
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = 1
scene.unit_settings.length_unit = 'MILLIMETERS'
bpy.context.preferences.filepaths.save_version = 0
assets, roots, placements = [], [], []
def srgb(rgb):
    return tuple(c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4 for c in rgb)
def pigment(name, hexcode, metallic=0, rough=.48, alpha=1):
    rgb = srgb(tuple(int(hexcode[i:i+2],16)/255 for i in (0,2,4)))
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, alpha)
    m.use_nodes = True
    b = m.node_tree.nodes.get('Principled BSDF')
    for k, val in [('Base Color',(*rgb,1)),('Metallic',metallic),('Roughness',rough),('Alpha',alpha)]:
        b.inputs[k].default_value = val
    if alpha < 1: m.surface_render_method = 'BLENDED'
    return m
graphite = pigment('01 | carbon overmould','252C32',.04,.65)
nylon = pigment('02 | graphite nylon','3A454B',0,.42)
amber = pigment('03 | oxide orange','E86B38',.02,.38)
blue = pigment('04 | petrol blue','258B9C',.04,.42)
steel = pigment('05 | satin chromium','B9C6CC',.84,.26)
ground = pigment('06 | ground tool steel','697880',.9,.3)
chrome = pigment('07 | rolled polished steel','D8E3E6',.93,.17)
brass = pigment('08 | yellow zinc','C6A968',.75,.3)
cream = pigment('09 | ivory polymer','DCE5DC',.03,.38)
green = pigment('10 | dissipative teal','4A7873',.08,.77)
rubber = pigment('11 | conductive rubber','283735',0,.78)
stripe = pigment('12 | light teal weave','92AFA2',.02,.83)
glass = pigment('13 | translucent polypropylene','AFD7CE',.1,.25,.34)
paste = pigment('14 | zinc grey compound','ADB0B3',.2,.52)
foil = pigment('15 | vapor metallized PET','98A5AE',.72,.33)
darkfoil = pigment('16 | bonded silver seams','727F88',.71,.4)
cloth = pigment('17 | moss microfiber','A5AB83',0,.94)
thread = pigment('18 | overlock thread','69775D',0,.86)
safety = pigment('19 | ESD ochre','E1B45F',.06,.51)
def weave_material(m):
    # Tileable warp / weft height field, baked to a tangent normal map supported by glTF.
    n=128; yy,xx=np.mgrid[:n,:n]*8/n; parity=np.cos(pi*xx)*np.cos(pi*yy); wx=np.cos(2*pi*xx); wy=np.cos(2*pi*yy)
    field=(wx*(1+parity)+wy*(1-parity))*.23; dx=np.roll(field,-1,1)-np.roll(field,1,1); dy=np.roll(field,-1,0)-np.roll(field,1,0)
    normals=np.stack([-2*dx,-2*dy,np.ones_like(dx)],axis=2); normals/=np.linalg.norm(normals,axis=2)[:,:,None]
    pix=np.ones((n,n,4),np.float32); pix[:,:,:3]=normals*.5+.5; image=bpy.data.images.new('Woven filament normals',n,n,alpha=False); image.colorspace_settings.name='Non-Color'; image.pixels.foreach_set(pix.ravel()); image.pack()
    tex=m.node_tree.nodes.new('ShaderNodeTexImage'); tex.image=image; norm=m.node_tree.nodes.new('ShaderNodeNormalMap'); norm.inputs['Strength'].default_value=.48; m.node_tree.links.new(tex.outputs['Color'],norm.inputs['Color']); m.node_tree.links.new(norm.outputs['Normal'],m.node_tree.nodes['Principled BSDF'].inputs['Normal'])
weave_material(cloth)
def mm(p): return tuple(float(x)*.001 for x in p)
def empty(n, p=(0,0,0), owner=None):
    ob=bpy.data.objects.new(n,None); collection.objects.link(ob); ob.parent=owner; ob.location=mm(p)
    ob.empty_display_size=.002; ob.empty_display_type='PLAIN_AXES'; return ob
def asset(slug, display, use, basis, placement, origin='中心落地', grip=None):
    global root, collection, owner, short
    short=slug
    collection=bpy.data.collections.new(slug); scene.collection.children.link(collection)
    root=empty(slug); owner=root; roots.append(root); placements.append(placement)
    root['display_name']=display; root['pivot']=origin; root['units']='m'
    assets.append(dict(id=slug,name=display,file='parts/'+slug+'.glb',use=use,basis=basis,origin=origin))
    if grip is not None: marker('Grip',grip)
def marker(n,p): return empty(short+'__'+n,p,owner)
def mesh(n,v,f,m,smooth=False):
    me=bpy.data.meshes.new(n); me.from_pydata([mm(p) for p in v],[],f); me.update()
    bm=bmesh.new(); bm.from_mesh(me); bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces)); bm.to_mesh(me); bm.free()
    ob=bpy.data.objects.new(short+'__'+n,me); collection.objects.link(ob); ob.parent=owner; me.materials.append(m)
    if smooth:
        for face in me.polygons: face.use_smooth=len(face.vertices)<=4
    return ob
def rings(n,rows,m,closed=False,smooth=False):
    k=len(rows[0]); v=[p for row in rows for p in row]; f=[]
    for i in range(len(rows) if closed else len(rows)-1):
        j=(i+1)%len(rows)
        f.extend((i*k+a,i*k+(a+1)%k,j*k+(a+1)%k,j*k+a) for a in range(k))
    if not closed: f += [tuple(reversed(range(k))),tuple(range(len(v)-k,len(v)))]
    return mesh(n,v,f,m,smooth)
def axis(n, profile,m,axis='z',at=(0,0,0),segments=40,lobes=0,depth=0,closed=False,smooth=True):
    rows=[]
    for station,rad in profile:
        row=[]
        for i in range(segments):
            a=tau*i/segments; r=rad*(1-depth*(.5+.5*cos(lobes*a))**2) if lobes else rad
            u,v=r*cos(a),r*sin(a)
            xyz=(u,v,station) if axis=='z' else ((u,station,v) if axis=='y' else (station,u,v))
            row.append(tuple(p+q for p,q in zip(xyz,at)))
        rows.append(row)
    return rings(n,rows,m,closed,smooth)
def rect(w,h,r=1,k=4):
    r=min(w*.49,h*.49,r); out=[]
    for cx,cy,a in [(w/2-r,h/2-r,0),(-w/2+r,h/2-r,pi/2),(-w/2+r,-h/2+r,pi),(w/2-r,-h/2+r,3*pi/2)]:
        out += [(cx+r*cos(a+pi/2*j/k),cy+r*sin(a+pi/2*j/k)) for j in range(k+1)]
    return out
def plate(n,shape,z0,z1,m,xy=(0,0),bevel=0):
    ob=rings(n,[[(x+xy[0],y+xy[1],z) for x,y in shape] for z in (z0,z1)],m)
    if bevel:
        b=ob.modifiers.new('Edge break','BEVEL'); b.width=bevel*.001; b.segments=2
        norm=ob.modifiers.new('Moulded normals','WEIGHTED_NORMAL'); norm.keep_sharp=True
    return ob
def frame(n,outer,inner,z0,z1,m):
    def row(r,z): return [(x,y,z) for x,y in r]
    return rings(n,[row(outer,z0),row(outer,z1),row(inner,z1),row(inner,z0)],m,True)
def offset(shape,x=0,y=0): return [(a+x,b+y) for a,b in shape]
def scaled(shape,sx,sy): return [(x*sx,y*sy) for x,y in shape]
def wire(n,pts,r,m,sides=8):
    if runtime:
        rec=json.loads(runtime['sweep_build'](path=[mm(p) for p in pts],profile=dict(type='circle',radius=r*.001,segments=sides),name=short+'__'+n,collection=collection.name))
        if not rec['ok']: raise ValueError((n,rec))
        ob=bpy.data.objects[rec['name']]; ob.parent=owner; ob.data.materials.append(m); return ob
    rows=[]; last=None
    for i,p in enumerate(pts):
        tangent=(Vector(pts[min(i+1,len(pts)-1)])-Vector(pts[max(0,i-1)])).normalized()
        norm=(tangent.cross(Vector((0,0,1))) if last is None else last-tangent*tangent.dot(last)).normalized()
        side=tangent.cross(norm); last=norm
        rows.append([tuple(Vector(p)+r*(norm*cos(tau*j/sides)+side*sin(tau*j/sides))) for j in range(sides)])
    return rings(n,rows,m,smooth=True)
def group_meshes(objs,name):
    if not objs: return
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objs: ob.select_set(True)
    bpy.context.view_layer.objects.active=objs[0]; bpy.ops.object.join(); objs[0].name=short+'__'+name
    return objs[0]
# Stroke engravings, packed as a small PBR label. Character grid is 3 by 5.
letters={'A':'c609e,68','B':'c016873dc','C':'20ac e','D':'c015bdc','E':'20ce,67','F':'c02,67','G':'20aceb8','H':'0c,2e,68','I':'02,1d,ce','J':'2bc9','K':'0c,26e','L':'0ce','M':'c072e','N':'c0e2','O':'02ec0','P':'c0286','R':'c0286,7e','S':'2068ec','T':'02,1d','U':'0ce2','V':'0d2','W':'0c7e2','X':'0e,2c','Y':'072,7d','Z':'02ce','0':'02ec0','1':'31d,ce','2':'0286ce','3':'02ec,68','4':'068,2e','5':'2068ec','6':'206ce86','7':'02d','8':'02ec0,68','9':'e2068','-':'68','/':'c2','+':'1d,68','.':'dd'}
def printed(n,txt,w,h,xyz,orientation='z',bg='#243233',fg='#E7E8D8'):
    # Text runs left-to-right in the chosen surface plane.
    W,H=256,80; yy,xx=np.mgrid[0:H,0:W]; xx=xx+.5; yy=yy+.5
    charlen=len(txt)*3.9-1.9; scale=min((W-15)/charlen,(H-14)/4); X=(W-scale*charlen)/2; Y=(H-scale*4)/2; mask=np.zeros((H,W))
    for i,ch in enumerate(txt):
        for path in letters.get(ch,'').replace(' ','').split(','):
            for a,b in zip(path,path[1:]):
                ka,kb=int(a,16),int(b,16); x0=X+scale*(3.9*i+ka%3); y0=H-(Y+scale*(ka//3)); x1=X+scale*(3.9*i+kb%3); y1=H-(Y+scale*(kb//3))
                dx,dy=x1-x0,y1-y0; t=np.clip(((xx-x0)*dx+(yy-y0)*dy)/max(.001,dx*dx+dy*dy),0,1)
                ink=np.clip(scale*.103+.5-np.sqrt((xx-x0-t*dx)**2+(yy-y0-t*dy)**2),0,1); mask=np.maximum(mask,ink)
    def rgb(s): return np.array([int(s[k:k+2],16)/255 for k in (1,3,5)])
    pix=np.ones((H,W,4),dtype=np.float32); pix[:,:,:3]=rgb(bg)*(1-mask[:,:,None])+rgb(fg)*mask[:,:,None]
    img=bpy.data.images.new(short+' '+txt,W,H,alpha=False); img.colorspace_settings.name='sRGB'; img.pixels.foreach_set(pix.ravel()); img.pack()
    m=pigment(n+' | '+txt,bg[1:]); tex=m.node_tree.nodes.new('ShaderNodeTexImage'); tex.image=img; m.node_tree.links.new(tex.outputs['Color'],m.node_tree.nodes['Principled BSDF'].inputs['Base Color'])
    coordinates=[(-w/2,-h/2),(w/2,-h/2),(w/2,h/2),(-w/2,h/2)]
    ob=plate(n,coordinates,-.12,0,m); ob.location=mm(xyz)
    if orientation=='-y': ob.rotation_euler.x=pi/2
    uv=ob.data.uv_layers.new()
    for poly in ob.data.polygons:
        for idx in poly.loop_indices:
            co=ob.data.vertices[ob.data.loops[idx].vertex_index].co; uv.data[idx].uv=(co.x*1000/w+.5,co.y*1000/h+.5)
    return ob

def cross_tip(name, y0, y1, rail, shaft):
    # The four ground wings narrow into a small blunt cruciform at the working end.
    rows=[]
    for t,reach,web in [(0,shaft,shaft*.7),(.28,rail*.93,rail*.39),(.74,rail*.72,rail*.22),(1,rail*.25,rail*.115)]:
        contour=[]
        for k in range(4):
            a=k*pi/2; co,si=cos(a),sin(a)
            for x,z in [(web,web),(reach,web*.72),(reach,-web*.72)]:
                contour.append((co*x-si*z,y0+(y1-y0)*t,si*x+co*z))
        # Angular order around center keeps all four flutes simple.
        contour.sort(key=lambda p:math.atan2(p[2],p[0])); rows.append(contour)
    return rings(name,rows,ground)
def screwdriver(large):
    if large:
        asset('ph2-long-driver','PH2 长柄十字螺丝刀','使用长杆触及机箱深处、风扇及主板固定螺丝。','通用 150 mm 长杆与约 98 mm 双料握柄示意，批尖为四翼轮廓。',(-165,14,17),'握柄中央，工具指向 Blender +Y（GLB −Z）',(0,0,0))
        lo,hi,shaft,reach,rad=-50,48,3,198,16; color=amber; label='PH2'
    else:
        asset('ph1-precision-driver','PH1 精密十字螺丝刀','握住窄柄并抵住旋转尾帽，拆装适配的十字螺钉。','通用 60 mm 杆长及 80 mm 精密握柄的示意比例，批尖为四翼轮廓。',(-124,40,9),'握柄中央，工具指向 Blender +Y（GLB −Z）',(0,0,0))
        lo,hi,shaft,reach,rad=-41,39,1.85,99,8; color=blue; label='PH1'
    span=hi-lo
    p=[(lo,rad*.68),(lo+2,rad*.79),(lo+8,rad*.91),(lo+.24*span,rad*.99),(lo+.52*span,rad),(lo+.73*span,rad*.81),(hi-9,rad*.66),(hi-5,rad*.73),(hi-2,rad*.72),(hi,rad*.53)]
    axis('Lobed grip',p,graphite,'y',segments=48,lobes=6,depth=.115)
    panels=[]
    for k in range(6):
        a=(k+.5)*tau/6; rows=[]
        for y,r,width in [(p[2][0],p[2][1],.05),(p[3][0],p[3][1],.15),(p[4][0],p[4][1],.15),(p[5][0],p[5][1],.12),(p[6][0]-2,p[6][1]*1.025,.035)]:
            row=[]
            for d,dx in [(-width,-.2),(-width,.12),(0,.41),(width,.12),(width,-.2),(0,-.5)]:
                target=r*(1-.115*(.5+.5*cos(6*(a+d)))**2)+dx; row.append((target*cos(a+d),y,target*sin(a+d)))
            rows.append(row)
        panels.append(rings('Overmould rail',rows,color,smooth=True))
    group_meshes(panels,'Six tactile grip rails')
    axis('Finger stop',[(hi-6,rad*.71),(hi-5,rad*.75),(hi-2.3,rad*.74),(hi-1.4,rad*.68)],color,'y')
    if not large:
        axis('Knurled precision ferrule',[(18.0,6.73),(19,7.22),(21.4,7.18),(26.7,6.35),(29,6.15),(30.5,5.63)],steel,'y',segments=64,lobes=16,depth=.055)
        for y,r in [(20.4,7.13),(27.4,6.33)]: axis('Ferrule witness groove',[(y,r),(y+.45,r-.05)],ground,'y')
    axis('Crimp ferrule',[(hi-.8,shaft*1.9),(hi+.4,shaft*1.85),(hi+2.3,shaft*1.5)],ground,'y')
    axis('Chromium shank',[(hi+1.5,shaft*.98),(hi+3,shaft),(reach-9,shaft),(reach-5,shaft*.89)],steel,'y')
    cross_tip('Forged Phillips point',reach-6,reach,shaft,shaft*.92)
    axis('End bearing ring',[(lo-1,rad*.75),(lo,rad*.77),(lo+.9,rad*.78)],steel if not large else nylon,'y')
    axis('Palm cap',[(lo-(4 if large else 5),rad*.67),(lo-3.3,rad*.78),(lo-2,rad*.83),(lo-.7,rad*.76)],color,'y')
    printed('Tail engraving',label,rad*.99,rad*.41,(0,lo-(4.02 if large else 5.02),0),'-y',bg='#383E3E')
    marker('WorkingTip',(0,reach,0))
screwdriver(True)
screwdriver(False)
asset('hex-standoff-socket','5 mm 铜柱套筒批头','前部六角盲孔套在铜柱上，尾部 1/4 英寸六角轴可装入通用批头座。','现有 M3 和 #6-32 铜柱对边均为 5 mm；示意内孔对边 5.2 mm、深 7.6 mm。',(-79,34,6),'套筒口中心；铜柱从 Blender +Y 插入。',(0,-13,0))
def hex_ring(af,y):
    r=af/sqrt(3); return [(r*cos(i*tau/6),y,r*sin(i*tau/6)) for i in range(6)]
rings('Hex bore wall and socket lip',[hex_ring(5.2,-7.6),hex_ring(5.2,-.45),hex_ring(5.65,0),hex_ring(8.15,0),hex_ring(8.75,-.75),hex_ring(8.75,-8.6),hex_ring(7.7,-9.4)],steel)
axis('Spin grip sleeve',[(-18,4.25),(-17.1,5.0),(-10,5.0),(-9.0,4.4)],ground,'y',segments=36,lobes=12,depth=.08)
axis('Size band',[(-14.5,5.04),(-12.8,5.04)],safety,'y')
rings('Quarter-inch bit drive',[hex_ring(5.6,-38),hex_ring(6.35,-37.3),hex_ring(6.35,-29),hex_ring(5.3,-27.8),hex_ring(5.3,-26),hex_ring(6.35,-24.9),hex_ring(6.35,-17)],ground)
marker('SocketMouth',(0,0,0)); marker('BoreFloor',(0,-7.6,0))
asset('thermal-paste-syringe','导热膏针筒','握住筒身、推动柱塞，从钝头针嘴向顶盖点涂导热膏。','通用 3 g 装塑料注射器示意，钝嘴内径 1.15 mm，配独立针帽。',(-52,35,8),'针嘴出口中心，针嘴指向 Blender +Y。',(0,-36,0))
axis('Tapered open nozzle',[(-15,4.5),(-13,4.9),(-10,3.7),(-2,1.66),(0,1.28),(0,.575),(-2,.575),(-9,1.7)],cream,'y')
axis('Barrel moulding',[(-56,6.15),(-55,6.5),(-19,6.5),(-16,6.1),(-14,4.4)],cream,'y')
axis('Identification wrap',[(-48,6.52),(-27,6.52)],blue,'y')
# Pad print wraps to the cyan sleeve. Keep the text's local texture axes readable from the thumb side.
label=printed('Barrel weight','3 G',14.2,4.4,(0,0,0),bg='#257F90')
uvmat=label.data.materials[0]; tagged=label.data; bpy.data.objects.remove(label,do_unlink=True); bpy.data.meshes.remove(tagged)
arc=[-.37+i*.74/12 for i in range(13)]; wrapped=[]
for r in (6.50,6.55):
    for y in (-44.4,-30.2): wrapped.extend([(r*cos(t),y,r*sin(t)) for t in arc])
k=len(arc); fn=[]
for i in range(k-1):
    fn.extend([(i,i+1,k+i+1,k+i),(2*k+i,3*k+i,3*k+i+1,2*k+i+1),(i,2*k+i,2*k+i+1,i+1),(k+i,k+i+1,3*k+i+1,3*k+i)])
for i in (0,k-1): fn.append((i,k+i,3*k+i,2*k+i))
badge=mesh('Curved barrel print',wrapped,fn,uvmat,True); uv=badge.data.uv_layers.new()
for p in badge.data.polygons:
    for idx in p.loop_indices:
        co=badge.data.vertices[badge.data.loops[idx].vertex_index].co; uv.data[idx].uv=((co.y*1000+44.4)/14.2,(math.atan2(co.z,co.x)+.37)/.74)
axis('Nose collar',[(-16.8,5.83),(-15.2,5.45)],blue,'y')
bands=[]
for i in range(16):
    y=-52+i*2.03; a=.58 if i%5==0 else .34 if i%2==0 else .22
    angles=[pi/2-a+2*a*j/10 for j in range(11)]; band=[(t,6.58) for t in angles]+[(t,6.48) for t in reversed(angles)]; rows=[[(r*cos(t),station,r*sin(t)) for t,r in band] for station in (y,y+.35)]
    bands.append(rings('Graduation',rows,graphite))
group_meshes(bands,'Printed metering scale')
flange=plate('Finger wings',rect(24,11,4),-1.0,1.0,cream,bevel=.35); flange.rotation_euler.x=pi/2; flange.location.y=-.055
plunger=marker('Plunger',(0,0,0)); owner=plunger
for a in [0,pi/2]:
    ob=plate('Plunger rib',rect(6.8,23,.7),-.55,.55,nylon); ob.rotation_euler.y=a; ob.location.y=-.066
axis('Thumb rest',[(-80,7.45),(-79.4,8),(-77.4,8),(-76.9,7.45)],nylon,'y')
owner=root; marker('NozzleOutlet',(0,0,0))
asset('thermal-paste-cap','导热膏针嘴帽','取下针帽露出针嘴；装回时将开口沿针嘴轴线推入。','与本组针嘴配对；开口内径 7.7 mm，内部逐渐收窄。',(-35,-43,5),'帽的开口中心，开口朝 Blender −Y。',(0,5,0))
axis('Ribbed cap and female pocket',[(9.7,1.55),(8.7,1.62),(1,3.48),(0,3.85),(0,4.65),(.8,5),(2.2,5),(3.1,4.35),(9.7,3.85),(11.4,3.17),(11.9,2.6)],blue,'y',segments=48,lobes=12,depth=.05)
marker('CapMouth',(0,0,0))
asset('thermal-paste-five-dots','五点导热膏','将整组点膏放在 CPU 顶盖中央，显示压合散热器前的状态。','示意布局；四角膏点距中心各 10 mm，中心略大，适配约 40 mm 的 AM5 封装。',(-13,-30,0),'中心膏点底面，Blender +Z 为顶盖法线。')
for j,(x,y,r) in enumerate([(0,0,2.35),(-10,-10,1.55),(10,10,1.53),(10,-10,1.6),(-10,10,1.56)]):
    rows=[]
    for i,(z,rs) in enumerate([(0,.83),(.12,1),(.38,.96),(.57,.76),(.82,.34),(.97,.075)]):
        rows.append([(x+.39*z+r*rs*(1+.045*cos(3*a+.7*j))*cos(a),y+.21*z+r*rs*(1+.06*sin(2*a+j))*sin(a),z*r*.67) for a in [k*tau/20 for k in range(20)]])
    rings('Deposit %d'%(j+1),rows,paste,smooth=True)
asset('magnetic-parts-tray','磁吸零件盘','把机箱螺丝放进浅盘，底部磁体和橡胶脚支撑盘体。','通用直径约 108 mm 的圆形磁吸螺丝盘示意。',(65,18,0),grip=(0,0,4))
axis('Rubber magnet boot',[(0,29),(.7,30.7),(3,31),(4.2,30.1)],graphite,segments=72)
axis('Deep drawn pan',[(3.2,26),(3.8,33),(4.8,38),(6.1,40),(7.9,41.3),(13.7,48.9),(15.2,51.7),(15.4,53.1),(14.9,53.8),(15.7,54.1),(16.6,53.8),(17,52.9),(16.8,51.6),(15.6,49.7),(8.8,41.0),(7.1,39.6),(5.4,36.7),(5.0,32.2)],chrome,segments=80)
axis('Embossed floor ring',[(4.95,23.6),(5.35,24.1),(5.42,24.65),(5.02,25.2)],steel,segments=64,closed=True)
marker('TrayFloor',(0,0,5))

def oval(rx,ry,z,n=72): return [(rx*cos(tau*i/n),ry*sin(tau*i/n),z) for i in range(n)]
asset('esd-wrist-strap','防静电腕带与接地夹','戴上弹性腕带，用螺旋引线末端的夹子连接指定接地点。','通用弹性腕带的穿戴状态示意，内孔 58 × 44 mm，引线采用缩短的收纳卷形。',(-125,-108,0),grip=(0,22,8))
rings('Elastic cuff',[oval(30.8,23.6,0),oval(31.3,24.1,.8),oval(31.3,24.1,15.5),oval(30.8,23.6,16.2),oval(29.0,22,16.2),oval(29.0,22,.1)],blue,True,True)
for z in [2.5,12.9]:
    rings('Woven tracer',[oval(31.24,24.04,z),oval(31.45,24.25,z+.24),oval(31.45,24.25,z+.92),oval(31.24,24.04,z+1.1)],stripe,True,True)
ob=plate('Conductive clasp',rect(23.5,8.8,3),0,16.7,graphite,xy=(0,22.7),bevel=.65)
axis('Snap socket',[(0,5.1),(.6,5.8),(1.4,5.7),(2.1,4.4)],steel,'y',at=(0,26.2,8.6))
axis('Lead plug',[ (0,4.6),(.5,5.2),(4,5),(5.8,3.0),(8,2.1)],nylon,'y',at=(0,27.6,8.6))
path=[(0,35.3,8.6),(.4,39,8.4),(2,42,8.1),(5,44.4,7.7),(9,46.1,7.25),(13,46.9,7.0)]
for i in range(14*13+1):
    t=i/13; ramp=min(t,1,14-t); amp=3.60*max(ramp,0); run=2.85*t+3*(1-math.exp(-t))+3*math.exp(t-14); path.append((15+run,47+amp*sin(tau*t),7+amp*cos(tau*t)))
path += [(64.4,46.7,7.1),(67,45.8,7.2),(70,44,7.4),(75,41.5,7.4),(79,39.6,7.4)]
wire('Coiled earth lead',path,.78,graphite,8)
clip=marker('GroundClip',(80,39.5,7.4)); owner=clip
axis('Clip strain relief',[(-2,2.25),(0,2.6),(3,3.5),(9.5,3.3),(11,2.65)],blue,'x')
profile=[(8,-2.7),(12,-3.3),(18,-2.8),(30,-.7),(31,-.05),(29,.4),(21,.2),(16,.8),(10,2.4)]
for sign in [-1,1]:
    plate('Serrated clip jaw',[(x,y*sign) for x,y in profile],-.86 if sign<0 else -.25,.35 if sign<0 else .85,steel,bevel=.17)
axis('Clip pivot',[(-1.1,1.45),(1.12,1.45)],brass,at=(15,0,0),segments=16); owner=root; marker('ClampContact',(109,39.5,7.5))
asset('esd-bench-mat','防静电工作垫','将主板置于耗散层作业，角落按扣作为接地接口。','常见桌面小垫示意，450 × 300 × 2.4 mm，双层橡胶结构。',(0,355,0),grip=(0,0,1.2))
plate('Conductive backing',rect(450,300,7,6),0,1.3,rubber,bevel=.3)
plate('Dissipative working face',rect(449.8,299.8,7,6),1.18,2.4,green,bevel=.31)
axis('Snap eyelet',[(2.35,6.3),(2.7,6.4),(3.2,5.6),(3.25,3.55),(5.1,3.4),(5.6,4.0),(6.5,3.92),(6.8,3.22),(6.8,2.5),(5.8,2.5)],steel,at=(-203,128,0),segments=32)
printed('Surface identification','ESD MAT',45,12,(-166,127,2.43),bg='#416961',fg='#DEE8D8')
def esd_icon(x,y,z,s,m):
    tri=[(-.5,-.34),(.5,-.34),(0,.5)]; outer=offset(scaled(tri,s,s),x,y); inner=offset(scaled(tri,s*.79,s*.79),x,y)
    frame('ESD warning outline',outer,inner,z,z+.095,m)
    bolt=[(.045,.28),(-.12,.003),(-.02,.006),(-.09,-.18),(.15,.09),(.032,.078)]
    plate('Electrostatic discharge flash',offset(scaled(bolt,s,s),x,y),z,z+.098,m)
esd_icon(201,126,2.39,23,stripe); marker('GroundSnap',(-203,128,6.8))
asset('nylon-cable-tie','单向尼龙扎带','将锥形尾端穿过锁头，用于束紧电源线。','通用 150 × 3.6 mm 扎带示意，锁头保留贯通孔及棘爪。',(133,-9,0),grip=(0,0,1))
def strap_strip(n,stations,material):
    rows=[]
    for y,cx,w,z,thick in stations:
        rows.append([(cx-w/2,y,z),(cx+w/2,y,z),(cx+w/2,y,z+thick),(cx-w/2,y,z+thick)])
    return rings(n,rows,material)
strap_strip('Tapered nylon strap',[(-72,0,3.6,0,.95),(-55,0,3.6,.08,.95),(35,1,3.6,.24,.95),(61,2,3.58,1.0,.94),(70,2.6,2.8,2.5,.77),(74.5,2.8,.65,3.8,.58)],nylon)
outer=offset(rect(6.5,6.0,1),0,-74.3); inner=offset(rect(4.0,1.95,.42),0,-74.3)
frame('Ratchet head through slot',outer,inner,.02,4.75,graphite)
plate('Flexible locking pawl',[(-1.8,-75.23),(1.8,-75.23),(1.5,-74.32),(-1.5,-74.32)],1.65,2.42,nylon)
teeth=[]
for i in range(53):
    y=-54+i*1.85; cx=min(1.3,max(0,(y+55)/90)); z=.08+max(0,min(1,(y+55)/90))*.16+.94
    teeth.append(rings('Rack tooth',[[(cx-w,y+t,z+h) for t,h in [(0,0),(.15,.19),(.57,0)]] for w in [-1.28,1.28]],graphite))
group_meshes(teeth,'Embossed ratchet rack'); marker('FeedSlot',(0,-74.3,3.1))
asset('hook-loop-cable-strap','可复用魔术贴理线带','尾端穿过椭圆扣眼，回折贴合以整理线束。','通用短款 155 × 12 mm 魔术贴，端部扣眼和钩毛接触区可辨。',(157,-10,0),grip=(0,0,1))
strap_strip('Soft loop strap',[(-58,0,11,0,1.2),(-49,0,12,0,1.2),(42,.6,12,0,1.2),(63,1.15,11.8,.6,1.2),(72,1.3,10.5,2.1,1.1),(75,1.3,6.5,2.8,1.0)],rubber)
outer=offset(rect(20,25,7),0,-66.4); inner=offset(rect(12.7,4.4,2),0,-70.6)
frame('Stitched return eye',outer,inner,0,1.52,green)
plate('Hook contact field',rect(10.4,47,2),1.13,1.57,graphite,xy=(.2,16))
ribs=[]
for i in range(29):
    y=-4+i*1.47; ribs.append(plate('Cross pile',[(x,y+t) for x,t in [(-4.7,0),(4.8,.51),(4.8,.78),(-4.7,.28)]],1.52,1.70,nylon))
group_meshes(ribs,'Woven hook field'); printed('Size marking','REUSE',9,3.2,(0,-52,1.24),bg='#324943'); marker('ReturnEye',(0,-70.6,.75))

asset('flush-side-cutters','精密斜口钳','握住双色钳柄，使用斜口刃修剪扎带尾端。','常见 125 mm 电子斜口钳示意；保留双臂、刃口和铰接轴。',(20,-110,5),'枢轴中心，钳口指向 Blender +Y。',(0,-62,0))
for sgn in [-1,1]:
    arm=marker('ArmL' if sgn<0 else 'ArmR',(0,0,0)); owner=arm
    # Each forged arm crosses the pivot to the opposite handle.
    side=[(-1.4,25.5),(-6.9,18.8),(-9.2,11.5),(-8.4,4),(-6.6,-4),(-1.1,-11),(6.4,-19),(16.1,-42),(22.7,-85),(27.8,-86),(21.9,-37),(12.0,-15),(6.7,-5),(7.0,2.9),(4.6,7.2),(-1.2,13.8)]
    bs=-3.3 if sgn<0 else -.4; bt=.4 if sgn<0 else 3.3
    plate('Forged arm',[(x*sgn,y) for x,y in side],bs,bt,ground,bevel=.55)
    cutter=[(-1.4,25.35),(-5.55,19.1),(-4.3,12.8),(-1.27,13.92)]
    plate('Polished diagonal cutting bevel',[(x*sgn,y) for x,y in cutter],bt-.12,bt+.12,chrome,bevel=.08)
    stations=[(-17,9,4.6,3.3),(-20,12.1,7.5,5.6),(-24,13.3,8.6,6.4),(-30,14.2,6.6,5.6),(-42,18.3,6.7,5.8),(-65,22.7,6.8,6.3),(-86,25,6.7,6.2),(-94,25.8,5.9,5.6),(-98,25.8,3.8,3.4)]
    rows=[]
    for y,cx,rx,rz in stations:
        rows.append([(sgn*(cx+rx*cos(tau*i/24)),y,rz*sin(tau*i/24)) for i in range(24)])
    rings('Dipped grip',rows,amber,smooth=True)
    rows=[]
    for y,cx,rx,rz in stations[3:]:
        row=[]
        for a in [-1.19,-.72,0,.72,1.19]: row.append((sgn*(cx+(rx+.22)*cos(a)),y,(rz+.15)*sin(a)))
        for a in [1.19,.72,0,-.72,-1.19]: row.append((sgn*(cx+(rx-.24)*cos(a)),y,(rz-.16)*sin(a)))
        rows.append(row)
    rings('Palm-side friction pad',rows,graphite,smooth=True)
    owner=root
axis('Pivot rivet',[(-3.78,4.1),(-3.5,5.15),(-3.13,5.18),(3.25,4.8),(3.58,5.20),(4.02,4.6)],steel,segments=36)
axis('Rivet witness',[(4,2.35),(4.08,2.2)],ground,segments=32)
wire('Return spring',[(8,-26,0),(5,-25,0),(2,-22.6,0),(0,-21.5,0),(-2,-22.6,0),(-5,-25,0),(-8,-26,0)],.65,steel,8)
marker('CuttingEdge',(0,21,0))
asset('microfiber-cleaning-cloth','超细纤维清洁布','以折叠的布边擦拭顶盖上的残留导热膏。','示意折叠清洁布，铺开约 200 mm 见方，当前以三层折叠姿态交付。',(-91,-234,0),grip=(25,-22,2))
def fabric_sheet(n,w,h,N,M,fn,material):
    v=[]; faces=[]; span=(N+1)*(M+1)
    for level in (0,1):
        for j in range(M+1):
            for i in range(N+1): v.append(fn(i/N,j/M,level))
    for j in range(M):
        for i in range(N):
            a=j*(N+1)+i; faces.extend([(a,a+1,a+N+2,a+N+1),(a+span,a+N+1+span,a+N+2+span,a+1+span)])
    perimeter=list(range(N+1))+[j*(N+1)+N for j in range(1,M+1)]+[M*(N+1)+i for i in range(N-1,-1,-1)]+[j*(N+1) for j in range(M-1,0,-1)]
    for a,b in zip(perimeter,perimeter[1:]+perimeter[:1]): faces.append((a,b,b+span,a+span))
    return mesh(n,v,faces,material,True)
def cloth_layer(u,v,l,lay):
    x=(u-.5)*(97-2.1*lay)+.9*lay+1.65*sin(pi*v+lay*.45)+.75*sin(v*9+lay)*u
    y=(v-.5)*(86-1.25*lay)+2.4*lay+1.35*sin(7*u+lay*.5)+sin(13*u+2*v)*.6
    warp=1.07+.65*sin(2*pi*u+.6)*cos(4*v)+.34*cos(9*v-5*u)+2.5*u**3*v**4+1.36*math.exp(-((v-.22-.14*u)/.102)**2)*(1-u)*(.85+.15*lay)
    if lay==2: warp+=3.7*max(0,1-5*u)*max(0,1-3*v)
    return (x,y,max(.04,warp)+lay*1.05+l*.8)
for lay in range(3):
    piece=fabric_sheet('Cloth fold '+str(lay+1),97,86,27,18,lambda u,v,l,k=lay:cloth_layer(u,v,l,k),cloth); uv=piece.data.uv_layers.new()
    for poly in piece.data.polygons:
        for idx in poly.loop_indices:
            co=piece.data.vertices[piece.data.loops[idx].vertex_index].co; uv.data[idx].uv=(co.x/.0041,co.y/.0041)
seams=[]
for side in range(4):
    for i in range(24):
        t1=(1+i)/26; t2=t1+.020; f=(lambda t:(t,.025)) if side==0 else (lambda t:(t,.975)) if side==1 else (lambda t:(.025,t)) if side==2 else (lambda t:(.975,t))
        a=Vector(cloth_layer(*f(t1),1,2)); b=Vector(cloth_layer(*f(t2),1,2)); transverse=(b-a).cross(Vector((0,0,1))).normalized()*.18
        q=[a-transverse,a+transverse,b+transverse,b-transverse]; seams.append(rings('Hem stitch',[[tuple(p+Vector((0,0,h))) for p in q] for h in (-.055,.09)],thread))
group_meshes(seams,'Perimeter hem stitches')
asset('cpu-protective-clamshell','AM5 CPU 保护盒','将处理器放入防触底的中间托槽，再绕铰链合上透明盖。','托槽针对现有约 40 mm 方形 CPU；防静电硬塑收纳盒示意，外壳约 61 × 62 mm。',(10,-229,0),grip=(0,0,2))
plate('Rigid bottom shell',rect(61,62,4),0,1.6,nylon,bevel=.35)
frame('Enclosure rim',rect(61,62,4),rect(57.6,58.6,3.4),1.4,6.2,nylon)
frame('Device pocket ledge',rect(50,49,5),rect(38.5,38.5,3),1.4,3.1,graphite)
for ix in [-1,1]:
    for iy in [-1,1]:
        points=[(15,20.4),(20.4,20.4),(20.4,14),(24.3,14),(24.3,23.8),(15,23.8)]
        plate('Corner guide',[(x*ix,y*iy) for x,y in points],2,5.4,nylon,bevel=.45)
plate('Index corner',[(20,-24.6),(24.6,-24.6),(24.6,-20)],5.4,5.54,safety)
for x in [-22,22]: axis('Base hinge knuckle',[(-5.2,2.15),(5.2,2.15)],nylon,'x',at=(x,30.5,5.45),segments=24)
axis('Hinge pin',[(-27.5,1.03),(27.5,1.03)],steel,'x',at=(0,30.5,5.45),segments=16)
lid=marker('LidHinge',(0,30.5,5.45)); owner=lid; lid.rotation_euler.x=-math.radians(111)
smoke=pigment('20 | tinted PET edge','718C8B',.04,.31,.69)
frame('Clear formed lid lip',offset(rect(60,61,4),0,-30),offset(rect(56.5,57.6,3),0,-30),0,2.0,smoke)
plate('Lid window',rect(57.2,58.3,3.6),1.65,2.7,glass,xy=(0,-30),bevel=.32)
frame('Stacking rib',offset(rect(51.9,52.9,3.2),0,-30),offset(rect(50.2,51.2,2.6),0,-30),2.53,3.25,smoke)
for x in [-11,11]: axis('Lid hinge knuckle',[(-5,2.1),(5,2.1)],glass,'x',at=(x,0,0),segments=24)
plate('Latch tongue',rect(14,4,1),-.4,2.6,nylon,xy=(0,-60),bevel=.35)
printed('Processor lid marking','AM5',13,4.2,(0,-49,2.71),bg='#50615C'); owner=root; marker('CPUSeat',(0,0,3.1))
asset('antistatic-shielding-bag','静电屏蔽袋','将卸下的电路部件放入金属化屏蔽袋，从袋口压合封条。','可复用屏蔽袋示意，约 160 × 125 mm；袋面褶皱、压合封条及热封侧边分别建模。',(132,-211,0),grip=(0,49,2))
def bag_z(u,v):
    edge=max(0,sin(pi*u)*sin(pi*v)); fold=.52*sin(14*u+8*v)+.48*sin(10*u-17*v)+.26*cos(31*u+19*v)
    crease=1.2*math.exp(-((u-(.22+.40*v))/.033)**2)+.8*math.exp(-((u-(.93-.23*v))/.039)**2)
    uneven=.83+edge*(1.6+fold+crease); x=(u-.5)*158; y=(v-.5)*124; ramp=max(0,min(1,(31-abs(x-4))/6.5,(19-abs(y-3))/7)); return uneven+(3.17-uneven)*ramp
def bag_side(u,v,l,top):
    x=(u-.5)*158+1.0*sin(pi*v)*sin(4*v); y=(v-.5)*124+.65*sin(pi*u)*cos(7*u)
    z=bag_z(u,v) if top else .03+.19*sin(pi*u)*sin(pi*v)
    return x,y,z+l*.34
for top in (0,1): fabric_sheet('Foil face' if top else 'Foil reverse',158,124,25,20,lambda u,v,l,k=top:bag_side(u,v,l,k),foil)
for s in [-1,1]:
    plate('Side heat seal',rect(3.9,124,.65),.04,1.10,darkfoil,xy=(s*77.2,0),bevel=.13)
plate('Bottom heat seal',rect(157,3.8,.7),.04,1.06,darkfoil,xy=(0,-60.6),bevel=.13)
for y in [50,52.7]:
    wire('Interlocking pressure seal',[(x,y,bag_z(x/158+.5,y/124+.5)+.52) for x in range(-77,78,7)],.67,darkfoil,8)
# Adhesive tag follows the central swell; its back is seated in the foil.
label=plate('ESD caution label',rect(46,20,1.5),3.44,3.74,safety,xy=(4,3),bevel=.08)
esd_icon(-9,3,3.74,13,graphite); printed('Shield identification','ESD',18,7,(11,3,3.76),bg='#E1B45F',fg='#242A29')
marker('BagMouth',(0,61,1))

# Publish each independent local hierarchy at unit scale, before arranging the master file.
def bounds(objs):
    deps=bpy.context.evaluated_depsgraph_get(); points=[]
    for o in objs:
        if o.type!='MESH': continue
        e=o.evaluated_get(deps); points.extend(e.matrix_world @ v.co for v in e.data.vertices)
    return [[round(fn(p[i] for p in points)*1000,5) for i in range(3)] for fn in (min,max)]
def descendants(root): return [root]+list(root.children_recursive)
bpy.context.view_layer.update()
for item,r in zip(assets,roots):
    obs=descendants(r); bpy.ops.object.select_all(action='DESELECT')
    for ob in obs: ob.select_set(True)
    bpy.context.view_layer.objects.active=r; dst=OUT/item['file']
    bpy.ops.export_scene.gltf(filepath=str(dst),export_format='GLB',use_selection=True,export_yup=True,export_apply=True,export_tangents=(item['id']=='microfiber-cleaning-cloth'),export_extras=True,export_animations=False,export_lights=False,export_cameras=False)
    dat=dst.read_bytes(); size,kind=struct.unpack_from('<II',dat,12); gltf=json.loads(dat[20:20+size]); assert kind==0x4E4F534A
    item['triangles']=sum(gltf['accessors'][p['indices']]['count']//3 for m in gltf['meshes'] for p in m['primitives'])
    item['mesh_nodes']=sum('mesh' in n for n in gltf['nodes']); item['bounds_blender_mm']=bounds(obs)
    item['anchors']=[o.name.split('__',1)[-1] for o in obs if o!=r and o.type=='EMPTY']
    item['sha256']=hashlib.sha256(dat).hexdigest()
for r,p in zip(roots,placements): r.location=mm(p)
bpy.context.view_layer.update(); bpy.ops.object.select_all(action='DESELECT')
for area in bpy.context.screen.areas:
    if area.type=='VIEW_3D':
        view=area.spaces.active; view.region_3d.view_distance=1.18; view.region_3d.view_location=(0,.06,0); view.clip_start=.0001; view.clip_end=12
        view.region_3d.view_rotation=Vector((0,-.44,1)).to_track_quat('Z','Y'); view.region_3d.view_perspective='ORTHO'; view.shading.color_type='MATERIAL'; view.shading.light='STUDIO'; view.overlay.show_extras=False; view.overlay.show_floor=False
scene['asset_count']=len(assets); scene['group']='toolsbench'; scene['units']='1 BU = 1 m; GLB Y up'
scene['description']='独立工具以集合分组。工作端、抓握与可动件以子节点命名。'
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'toolsbench.blend'),compress=True)
manifest={'assets':assets}
(OUT/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
print('TOOLSBENCH',len(assets),'assets',sum(i['triangles'] for i in assets),'triangles')
