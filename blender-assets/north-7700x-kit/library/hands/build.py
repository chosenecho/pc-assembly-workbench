"""Rebuild: python lettering.py, then blender -b --factory-startup --python build.py.
Set DSH_BLENDER_CORE to the plug-in runtime/py/core directory when installed outside the default profile.
Dimensions in helper functions are millimetres. Exported object transforms and meshes are in metres.
"""
from pathlib import Path
import sys, os, json, math, struct, hashlib
import bpy, bmesh
from mathutils import Vector, Matrix
from math import sin,cos,pi,radians
BASE = Path(__file__).resolve().parent
sys.dont_write_bytecode=True
sys.path.insert(0,str(BASE))
from lettering import ROWS
core = Path(os.environ.get('DSH_BLENDER_CORE',Path.home()/'.dsh/profiles/desktop/node_modules/dsh-blender-plugin/runtime/py/core'))
sys.path.insert(0,str(core))
try:
    import offline_bootstrap
except ImportError:
    offline_bootstrap=None
plug=offline_bootstrap.boot(['sweep']) if offline_bootstrap else None
bpy.ops.wm.read_factory_settings(use_empty=True)
sc=bpy.context.scene; sc.unit_settings.system='METRIC'; sc.unit_settings.scale_length=1.0
bpy.context.preferences.filepaths.save_version=0
sc.name='POST workbench and articulated service gloves'
rows=[]; assets=[]

def mat(name,color,metal=0,rough=.48):
    m=bpy.data.materials.new(name); m.use_nodes=True; m.diffuse_color=(*color,1)
    p=m.node_tree.nodes.get('Principled BSDF'); p.inputs['Base Color'].default_value=(*color,1); p.inputs['Metallic'].default_value=metal; p.inputs['Roughness'].default_value=rough
    return m
poly=mat('Carbon graphite | PC ABS',(.034,.046,.054),.1); edge=mat('Deep blue grey | shell',(.071,.108,.119),.28)
gum=mat('Soft black elastomer',(.019,.024,.028),0,.74); cuff=mat('Petrol knit',(.037,.16,.164),0,.78)
grip=mat('Nitrile grip | storm',(.049,.063,.069),.04,.61); seam=mat('Seawater | seam',(.081,.30,.28),0,.61)
amber=mat('Signal ochre',(.76,.335,.092),.07); pale=mat('Mineral marking',(.71,.80,.75),.05)
steel=mat('Nickel shell',(.47,.54,.56),.83,.25); alloy=mat('Satin aluminium',(.285,.345,.35),.75,.32)
gold=mat('Gold contact',(.77,.48,.13),.76,.25); blue=mat('USB insert blue',(.025,.21,.52),.06)
dark=mat('Socket interior',(.009,.015,.016),.0,.62); led=mat('Activity / jade',(.14,.82,.55),.1)
def image_mat(name,filename,emissive=False):
    m=mat(name,(.4,.5,.5),rough=.42); n=m.node_tree.nodes.new('ShaderNodeTexImage'); im=bpy.data.images.load(str(BASE/'textures'/filename)); im.pack(); n.image=im; p=m.node_tree.nodes.get('Principled BSDF'); m.node_tree.links.new(n.outputs['Color'],p.inputs['Base Color'])
    if emissive:
        m.node_tree.links.new(n.outputs['Color'],p.inputs['Emission Color']); p.inputs['Emission Strength'].default_value=.65
    return m
keymat=image_mat('Dye sub | ANSI legends','key-legends.png'); screenmat=image_mat('Display | POST (replaceable)','post-display.png',True)

def metres(v): return Vector(v)*.001
def asset(slug,name,use,basis,layout):
    global group,root,prefix
    group=bpy.data.collections.new(slug);sc.collection.children.link(group);prefix=slug.replace('-','_');root=node('ROOT',None);root['asset_id']=slug
    rows.append(dict(id=slug,name=name,file='parts/'+slug+'.glb',use=use,basis=basis));assets.append((group,root,layout));return root
def node(name,parent,at=(0,0,0)):
    obj=bpy.data.objects.new(prefix+'__'+name,None);group.objects.link(obj);obj.parent=parent;obj.location=metres(at);obj.empty_display_type='PLAIN_AXES';obj.empty_display_size=.009;return obj
def mesh(name,verts,faces,material,parent,at=(0,0,0),recalc=True,smooth=False):
    me=bpy.data.meshes.new(prefix+'__'+name);me.from_pydata([metres(v) for v in verts],[],faces);me.update()
    if recalc:
        bm=bmesh.new();bm.from_mesh(me);bmesh.ops.recalc_face_normals(bm,faces=bm.faces);bm.to_mesh(me);bm.free()
    obj=bpy.data.objects.new(me.name,me);group.objects.link(obj);obj.parent=parent;obj.location=metres(at);me.materials.append(material)
    if smooth:
        for f in me.polygons:f.use_smooth=True
    return obj
def bevel(obj,width,segments=3):
    if width:
        b=obj.modifiers.new('Machined edge','BEVEL');b.width=width*.001;b.segments=segments;b.harden_normals=True
        m=obj.modifiers.new('Corner normals','WEIGHTED_NORMAL');m.keep_sharp=True
    return obj
def box(name,at,size,material,parent=None,r=0):
    a,b,c=[v/2 for v in size]; verts=[(i*a,j*b,k*c) for k in (-1,1) for j in (-1,1) for i in (-1,1)]
    fs=[(0,1,3,2),(4,5,7,6),(0,1,5,4),(2,3,7,6),(0,2,6,4),(1,3,7,5)]
    return bevel(mesh(name,verts,fs,material,parent or root,at),r)
def section_faces(n,count):
    return [tuple(reversed(range(n)))]+[(k*n+j,k*n+(j+1)%n,(k+1)*n+(j+1)%n,(k+1)*n+j) for k in range(count-1) for j in range(n)]+[tuple(range((count-1)*n,count*n))]
def signed(a,p):return math.copysign(abs(a)**p,a)
def organic(name,sections,material,parent=None,at=(0,0,0),n=20,exponent=.78):
    # Each transverse ring is (longitudinal y, center x, center z, half-width, half-height).
    verts=[(x+rx*signed(cos(2*pi*j/n),exponent),y,z+rz*signed(sin(2*pi*j/n),exponent)) for y,x,z,rx,rz in sections for j in range(n)]
    return mesh(name,verts,section_faces(n,len(sections)),material,parent or root,at,smooth=True)
def footprint(name,outline,z0,z1,material,r=0,parent=None):
    return bevel(mesh(name,[(x,y,z) for z in (z0,z1) for x,y in outline],section_faces(len(outline),2),material,parent or root),r)
def shell_socket(name,outer,inner,y0,y1,material,parent):
    # Open thin-wall metal shell in the connector's X/Z plane, closed at both lips.
    n=len(outer);verts=[(x,y,z) for polyline,y in [(outer,y0),(outer,y1),(inner,y1),(inner,y0)] for x,z in polyline];fs=[]
    for i in range(4):
        for j in range(n):fs.append((i*n+j,i*n+(j+1)%n,((i+1)%4)*n+(j+1)%n,((i+1)%4)*n+j))
    return mesh(name,verts,fs,material,parent)
def text(name,body,at,size,material,parent=None,plane='XY'):
    cu=bpy.data.curves.new(name,'FONT');cu.body=body;cu.size=size*.001;cu.align_x='CENTER';cu.align_y='CENTER';cu.resolution_u=3
    ob=bpy.data.objects.new(prefix+'__'+name,cu);group.objects.link(ob);ob.parent=parent or root;ob.location=metres(at);cu.materials.append(material)
    if plane=='XZ':ob.rotation_euler.x=pi/2
    return ob
def disk(name,at,radius,depth,material,parent=None,axis='Z',n=20):
    coords=[(radius*cos(2*pi*j/n),radius*sin(2*pi*j/n),h) for h in (-depth/2,depth/2) for j in range(n)]
    o=mesh(name,coords,section_faces(n,2),material,parent or root,at);o.rotation_euler.x=pi/2 if axis=='Y' else 0;o.rotation_euler.y=pi/2 if axis=='X' else 0;return o
def curve(name,points,width,material,parent=None):
    cu=bpy.data.curves.new(name,'CURVE');cu.dimensions='3D';cu.resolution_u=7;cu.bevel_depth=width*.001;cu.bevel_resolution=2;cu.use_fill_caps=True;sp=cu.splines.new('BEZIER');sp.bezier_points.add(len(points)-1)
    for bp,pt in zip(sp.bezier_points,points):bp.co=metres(pt);bp.handle_left_type=bp.handle_right_type='AUTO'
    obj=bpy.data.objects.new(prefix+'__'+name,cu);group.objects.link(obj);obj.parent=parent or root;cu.materials.append(material);return obj
def face_image(name,verts,material,uv,parent=None):
    o=mesh(name,verts,[(0,1,2,3)],material,parent or root,recalc=False);lay=o.data.uv_layers.new(name='Map')
    for i,p in enumerate(uv):lay.data[i].uv=p
    return o

from service_glove import make_glove

def hand(side,mirror):
    label='左' if side=='L' else '右'
    asset('service-glove-'+side.lower(),label+'手（A 型精密工作手套）','砂色织物、石青掌垫与指套，贴腕袖口配橙色拉片，随五指屈伸。','腕心为原点，Blender +Y 指向中指，+Z 指向手背。',(mirror*103,-290,25))
    rows[-1]['blend']='service-gloves.blend'
    make_glove(side,group,root)

hand('R',1);hand('L',-1)

def monitor():
    asset('post-monitor-24','24 英寸 POST 显示器','查看 POST 自检示例，替换 Screen_surface 材质即可切换画面；背部可接 HDMI。','通用 23.8 英寸 16:9 显示器示意，活跃区 527 × 296.4 mm，功能原点为背部 100 × 100 mm 安装中心；朝 Blender −Y。',(0,65,294))
    box('Rear_shell',(0,-15,11),(541,24,322),poly,r=4.5)
    box('Edge_band',(0,-25,11),(540,7,320),edge,r=2.8)
    box('Front_bezel',(0,-28.2,11.5),(539,3.5,319),dark,r=1.6)
    face_image('Screen_surface',[(-263.5,-30.02,-133.2),(263.5,-30.02,-133.2),(263.5,-30.02,163.2),(-263.5,-30.02,163.2)],screenmat,[(0,0),(1,0),(1,1),(0,1)])
    box('Lower_chin',(0,-29.1,-141),(538.2,2.4,14.6),poly,r=1.0);text('Bezel_wordmark','N O R T H',(0,-30.45,-141),4.4,pale,plane='XZ')
    box('Power_LED',(251,-30.42,-141),(4.9,.65,1.15),led,r=.35)
    box('Rear_electronics',(0,-3.1,-2),(317,9.0,181),edge,r=4.1)
    box('Mount_recess',(0,.7,0),(114,2,111),poly,r=.9)
    for z in [-50,50]:
        for x in [-50,50]:
            disk('VESA_boss',(x,2.3,z),5,2.2,alloy,axis='Y');disk('VESA_thread',(x,3.55,z),2.15,.45,dark,axis='Y')
    for i in range(32):
        box('Top_cooling_slot_'+str(i),(-146+i*9.4,.9,76.7),(5.6,1.3,10.8),dark,r=.6)
    box('Rear_port_panel',(-95,2.1,-63),(98,2.4,27),gum,r=.9)
    port=node('HDMI_socket',root,(-110,3.15,-62));port.rotation_euler.z=pi
    contour=[(-7.2,2.3),(7.2,2.3),(7.2,-.7),(5.35,-2.5),(-5.35,-2.5),(-7.2,-.7)]
    shell_socket('HDMI_bezel',contour,[(x*.87,z*.74) for x,z in contour],-.8,.6,steel,port)
    box('Socket_tongue',(0,-.6,.16),(11.8,.4,.68),gum,port)
    for i in range(4):
        disk('OSD_control_'+str(i),(241-i*9,-2.55,-132),2.7,1.6,grip,axis='Y')
    node('VESA_100_reference',root,(0,3.7,0))

def stand():
    asset('post-monitor-stand','显示器桌面支架','底板着桌。显示器安装原点对齐 Stand_display_origin 后，四个安装孔与支架螺钉同轴。','通用桌面支架示意，100 mm VESA 孔距；根节点为底板中心，屏幕安装原点在 Blender (0,0,294 mm)。',(0,65,0))
    shape=[(-108,-82),(108,-82),(121,-70),(98,59),(87,73),(-87,73),(-98,59),(-121,-70)]
    footprint('Base_low_pad',[(x*.975,y*.975) for x,y in shape],0,3.4,gum,1.5);footprint('Base_satin',shape,2.2,8.2,edge,2.0)
    outline=[(-82,-61),(82,-61),(95,-52),(73,47),(55,55),(-55,55),(-73,47),(-95,-52)]
    footprint('Base_stepped_inlay',outline,8.1,9.4,poly,.8)
    # Bent trapezoidal stem and open cord keeper behind the column.
    profile=[(7,7),(49,7),(52,25),(42,256),(18,256),(11,53)]
    verts=[(x,y,z) for x in [-19,19] for y,z in profile];bevel(mesh('Tapered_pedestal',verts,section_faces(len(profile),2),alloy,root),3.1)
    box('Slide_rail',(0,23,245),(32,26,86),poly,r=3);box('Tilt_link',(0,12,289),(41,25,26),poly,r=5)
    disk('Hinge_through_axle',(0,18,292),13,51,edge,axis='X');disk('Pivot_endcap',(26.3,18,292),8,1.8,alloy,axis='X')
    box('VESA_head',(0,6.75,294),(110,6,110),poly,r=2.6)
    for x in [-50,50]:
        for z in [-50,50]:disk('VESA_screw_head',(x,10,294+z),3.8,2.2,steel,axis='Y')
    curve('Cable_keeper',[(-19,45,107),(-19,59,107),(-15,65,106),(15,65,106),(19,59,107),(19,45,107)],2.9,gum)
    node('Stand_display_origin',root,(0,0,294));return

def rounded_outline(w,d,rad):
    out=[]
    for cx,cy,a0 in [(w/2-rad,d/2-rad,0),(-w/2+rad,d/2-rad,90),(-w/2+rad,-d/2+rad,180),(w/2-rad,-d/2+rad,270)]:
        for k in range(3):
            theta=radians(a0+45*k);out.append((cx+rad*cos(theta),cy+rad*sin(theta)))
    return out
def keyboard():
    asset('bench-keyboard-65','65% ANSI 检查键盘','可辨认的键位、方向簇和双色修饰键用于固件设置与启动菜单操作。','桌面紧凑布局示意，19.05 mm 键距，底壳约 316 × 107 mm。',(-56,-85,0))
    outline=rounded_outline(316,107,6);footprint('Floating_chassis',outline,.95,11.8,edge,1.1);footprint('Switch_plate',rounded_outline(311,102,4),10.5,13.1,poly,.7)
    for xx in (-116,116):
        for yy in (-38,38):box('Non_slip_foot',(xx,yy,.8),(25,10,1.6),gum,r=.7)
    idx=0;pitch=19.05
    for row,keys in enumerate(ROWS):
        verts=[];faces=[];mat_ids=[];uvs={};cursor=-8*pitch; cy=(2-row)*pitch;z=11.5+(4-row)*.52
        for label,units in keys:
            width=pitch*units-1.55; cx=cursor+units*pitch/2;cursor+=units*pitch;depth=17.55;hot=label in ['ENTER','ESC']
            outlines=[(width-1.2,depth-.8,1.5,z),(width,depth,1.55,z+1.3),(width-2.7,depth-3.0,1.6,z+6.7),(width-3.8,depth-4.0,1.7,z+7.25)]
            off=len(verts); n=12
            for w,d,r,h in outlines:
                for x,y in rounded_outline(w,d,r):verts.append((cx+x,cy+y,h))
            for face in section_faces(n,4):
                faces.append(tuple(off+v for v in face));mat_ids.append(1 if hot else 0)
            fi=len(faces)-1;mat_ids[fi]=2;w,d,r,h=outlines[-1];uv=[]
            for vid in faces[fi]:
                x,y,_=verts[vid];u=(x-cx)/w+.5;v=(y-cy)/d+.5;uv.append((((idx%12)*84+2+80*u)/1024,1-((idx//12)*84+2+80*(1-v))/512))
            uvs[fi]=uv;idx+=1
        o=mesh('Keycap_row_'+str(row+1),verts,faces,grip,root,recalc=False);o.data.materials.append(amber);o.data.materials.append(keymat);uv_layer=o.data.uv_layers.new(name='Legends')
        for polyface in o.data.polygons:
            polyface.material_index=mat_ids[polyface.index]
            for li,uv in zip(polyface.loop_indices,uvs.get(polyface.index,[])):uv_layer.data[li].uv=uv
    root['key_count']=idx
    box('Status_light',(147,50.6,13.2),(9,1.1,.55),led,r=.22)
    box('Rear_USB_C_rim',(-117,53.4,6.7),(10.4,1.1,3.8),alloy,r=.5);box('Rear_USB_C_socket',(-117,54.04,6.7),(8.1,.4,2.2),gum,r=.18)

def mouse():
    asset('bench-optical-mouse','光学鼠标','滚轮、左右主键和侧面拇指键用于桌面与安装界面的指针操作。','通用右手无线鼠标示意，约 66 × 116 × 39 mm。',(183,-74,0))
    ring=[(-57,0,8,12,4),(-53,0,11,21,8),(-41,-.6,14.2,28.6,12.2),(-23,-.8,17.1,32,15),(0,-.7,20,32.2,18),(20,-.7,18.7,31,16.6),(42,0,14,29.6,12),(54,0,10.5,25.8,8),(58,0,9,16,4.5)]
    organic('Ergonomic_upper',ring,edge,n=32,exponent=.82)
    organic('Lower_chassis',[(y,x,4.4,w*.981,3.7) for y,x,z,w,h in ring],gum,n=32,exponent=.85)
    for sign in [-1,1]:
        verts=[];span=11;st=ring[4:]
        for y,xc,zc,w,h in st:
            for j in range(span):
                t=j/(span-1);theta=1.554-(1.554-.46)*t;x=w*cos(theta)**.82;z=zc+h*sin(theta)**.82+.83;verts.append((xc+sign*x,y,z))
        fs=[(i*span+j,i*span+j+1,(i+1)*span+j+1,(i+1)*span+j) for i in range(len(st)-1) for j in range(span-1)]
        if sign<0:fs=[tuple(reversed(f)) for f in fs]
        o=mesh('Primary_paddle_'+str(sign),verts,fs,poly,root,recalc=False,smooth=True);mod=o.modifiers.new('Paddle wall','SOLIDIFY');mod.thickness=.0013;mod.offset=-1;bevel(o,.30,2)
    wheel=node('Wheel_axle',root,(0,29,29));disk('Scroll_wheel',(0,0,0),9.1,7.9,gum,wheel,axis='X',n=32)
    for n in range(20):
        ang=n*2*pi/20;o=box('Wheel_rib_'+str(n),(0,8.85*cos(ang),8.85*sin(ang)),(7.4,.9,1.45),grip,wheel,r=.3);o.rotation_euler.x=ang
    box('Side_back',(-31.4,-1,19),(2,12,4),poly,r=1);box('Side_forward',(-31.2,13,18.5),(2,11,4),poly,r=1)
    for y in (-34,35):box('Glide_pad',(0,y,.66),(29,8,1.32),poly,r=.6)
    text('Palm_mark','N',(-1,-30,30.1),8,amber)

monitor();stand();keyboard();mouse()

def cable():
    asset('hdmi-a-bench-cable','HDMI Type-A 显示线','连接显卡与 POST 屏幕。两端独立标记插入面，弯线以桌面摆放姿势保存。','HDMI Type-A 公头外廓约 13.9 × 4.45 mm；线身直径 5.4 mm，桌面弯曲为固定示意。',(0,355,0))
    knots=[[[-198,-50,5.1],[-152,-50,4],[-105,-49,2.7],[-56,-30,2.7]],[[-56,-30,2.7],[30,3,2.7],[165,122,2.7],[190,37,2.7]],[[190,37,2.7],[215,-47,2.7],[85,-74,2.7],[-28,-44,2.7]],[[-28,-44,2.7],[-151,-9,2.7],[-146,81,2.7],[-47,80,2.7]],[[-47,80,2.7],[59,79,2.7],[83,-86,2.7],[161,-86,5.1]],[[161,-86,5.1],[173,-86,5.1],[189,-86,5.1],[200,-86,5.1]]]
    path=[]
    for i,seg in enumerate(knots):
        a,b,c,d=map(Vector,seg)
        for k in range(0 if i==0 else 1,25):
            t=k/24;v=(1-t)**3*a+3*(1-t)**2*t*b+3*(1-t)*t*t*c+t**3*d
            # The later run lifts clear of the earlier run at each of three planar crossings.
            v.z+=sum(7.45*math.exp(-((i+t-center)/.145)**2) for center in (3.1004,4.3855,4.7117));path.append(list(metres(v)))
    if plug:
        res=json.loads(plug['sweep_build'](path=path,profile={'type':'circle','radius':.0027,'segments':12},name=prefix+'__Cable_jacket',collection=group.name))
        assert res['ok'],res; wire=bpy.data.objects[res['name']];wire.parent=root;wire.data.materials.append(gum);root['jacket_length_m']=res['length'];root['min_bend_radius_m']=res['analysis']['min_radius']
    else:
        data=bpy.data.curves.new('Desktop HDMI jacket','CURVE');data.dimensions='3D';data.bevel_depth=.0027;data.bevel_resolution=3;data.use_fill_caps=True;spline=data.splines.new('POLY');spline.points.add(len(path)-1)
        for point,position in zip(spline.points,path):point.co=(*position,1)
        wire=bpy.data.objects.new(prefix+'__Cable_jacket',data);group.objects.link(wire);wire.parent=root;data.materials.append(gum);root['jacket_length_m']=sum((Vector(b)-Vector(a)).length for a,b in zip(path,path[1:]))
    for end,at,yaw in [('Source',knots[0][0],90),('Display',knots[-1][-1],-90)]:
        conn=node(end+'_connector',root,at);conn.rotation_euler.z=radians(yaw)
        organic(end+'_strain_relief',[(-1,0,0,3,2.85),(2,0,0,3.6,3.1),(13,0,0,5.1,3.7),(15,0,0,5.2,3.8)],gum,conn,n=16)
        for n in range(4):
            y=3+n*2.6;w=3.65+n*.39;organic(end+'_flex_rib_'+str(n),[(y,0,0,w,3.12+n*.1),(y+.35,0,0,w+.23,3.4+n*.1),(y+1,0,0,w+.23,3.4+n*.1)],poly,conn,n=16)
        organic(end+'_molded_grip',[(12.8,0,0,5.0,3.6),(15,0,0,8.1,4.4),(19,0,0,9.5,4.8),(38,0,0,9.4,4.8),(40,0,0,8.9,4.55)],edge,conn,n=20,exponent=.38)
        box(end+'_inlay',(0,28,4.71),(13,14,.65),poly,conn,r=.3);text(end+'_label','HDMI',(0,28,5.07),3.7,pale,conn)
        for yy in (17.8,19.4,20.9):box(end+'_grip_flute',(0,yy,4.65),(13,0.65,.42),grip,conn,r=.16)
        outer=[(-6.95,2.22),(6.95,2.22),(6.95,-.6),(5.26,-2.23),(-5.26,-2.23),(-6.95,-.6)]
        shell_socket(end+'_keyed_shield',outer,[(x*.938,z*.83) for x,z in outer],39.6,49.1,steel,conn)
        box(end+'_contact_wafer',(0,44.0,.05),(11.5,8.1,.81),dark,conn,r=.13)
        for k in range(19):
            upper=k<10;i=k if upper else k-10;nx=10 if upper else 9
            box(end+'_pin_'+str(k+1),((i-(nx-1)/2)*1.04,45.5,.51 if upper else -.41),(.42,4.5,.14),gold,conn)
        node(end+'_mating_face',conn,(0,49.1,0))

def thumbdrive():
    asset('usb-install-media','USB-A 系统安装盘','插入主板或机箱 USB-A 接口，金属端部和独立舌片区分插入方向。','通用 USB-A 伸出式启动盘示意；金属插头外廓 12 × 4.5 mm，尾端设挂绳孔。',(211,-192,0))
    anchor=node('Connector_frame',root,(0,0,4.9));out=[(-6,-2.25),(6,-2.25),(6,2.25),(-6,2.25)];inn=[(-5.69,-1.94),(5.69,-1.94),(5.69,1.94),(-5.69,1.94)]
    sh=shell_socket('Type_A_shield',out,inn,13.3,26.0,steel,anchor)
    # Retention windows through the exposed top wall are built into its boolean modifier stack.
    for s in (-1,1):
        cutter=box('Retention_tool_'+str(s),(3.02*s,21.6,2.25),(2.25,2.65,1.0),steel,anchor)
        mod=sh.modifiers.new('Stamped retention opening','BOOLEAN');mod.operation='DIFFERENCE';mod.object=cutter;mod.solver='EXACT';bpy.context.view_layer.objects.active=sh;bpy.ops.object.modifier_apply(modifier=mod.name);bpy.data.objects.remove(cutter,do_unlink=True)
    bevel(sh,.10,2);box('USB_blue_carrier',(0,20.0,-.94),(11.3,11.6,1.56),blue,anchor,r=.16)
    for i in range(4):box('USB2_contact_'+str(i+1),((i-1.5)*2.23,22.9,-.12),(1.04,4.8,.14),gold,anchor)
    for i in range(5):box('Superspeed_contact_'+str(i+1),((i-2)*1.86,18.6,-.10),(.69,1.9,.14),gold,anchor)
    outer=[(-7.9,-13.8),(-7.9,11.7),(-7.0,13.9),(7,13.9),(7.9,11.7),(7.9,-13.8),(6.4,-17.4),(-6.4,-17.4)]
    footprint('Drive_carrier',outer,.62,8.9,alloy,.75);footprint('Grip_jacket',[(x*.985,y*.975) for x,y in outer],1.25,9.1,edge,.7)
    # This separate flared heel ring has a genuine through-hole.
    n=32;verts=[];fs=[]
    for z,rx,ry in [(1.3,7,8.1),(8,7,8.1),(8,3.15,3.65),(1.3,3.15,3.65)]:
        for i in range(n):a=2*pi*i/n;verts.append((rx*cos(a),-18.7+ry*sin(a),z))
    for layer in range(4):
        fs.extend((layer*n+j,layer*n+(j+1)%n,((layer+1)%4)*n+(j+1)%n,((layer+1)%4)*n+j) for j in range(n))
    bevel(mesh('Lanyard_eye',verts,fs,amber,root),.45);box('Slider_recess',(0,-6.5,9.08),(8.7,12.5,.55),gum,r=.25);box('Travel_slider',(0,-7.2,9.65),(7.8,8.7,1.3),amber,r=.55)
    for y in [-9.9,-8.4,-6.9,-5.4]:box('Slider_ridge',(0,y,10.31),(5.9,.56,.36),poly,r=.16)
    text('Media_label','INSTALL',(0,5,9.16),3.6,pale);box('Access_LED',(0,9.1,9.22),(3.4,1,.38),led,r=.17)
    for y in (-12,10):box('Feet',(0,y,.5),(11,3.6,1),gum,r=.3)
    node('USB_A_mating_face',anchor,(0,26,0))

cable();thumbdrive()

def export_repeats(coll,origin):
    # Keep the source pieces editable. Batch static pieces that share a pivot only in GLB.
    from collections import defaultdict
    baskets=defaultdict(list);tags=('Top_cooling_slot_','Wheel_rib_','Source_pin_','Display_pin_','USB2_contact_','Superspeed_contact_','OSD_control_','Slider_ridge','VESA_screw_head','VESA_boss','VESA_thread','Non_slip_foot')
    originals=list(coll.objects);dg=bpy.context.evaluated_depsgraph_get()
    for o in originals:
        if not o.parent or o.type not in {'MESH','FONT','CURVE'}: continue
        suffix=o.name.split('__')[-1]
        if o.parent.get('joint') or ('__Knuckle_' in o.parent.name):tag='surface'
        else:tag=next((t for t in tags if suffix.startswith(t)),None)
        if tag:baskets[(o.parent,tag)].append(o)
    omit=set();merged=[]
    for (parent,tag),objects in baskets.items():
        if len(objects)<2:continue
        for selected in bpy.context.selected_objects:selected.select_set(False)
        copies=[]
        for o in objects:
            ev=o.evaluated_get(dg);data=bpy.data.meshes.new_from_object(ev,preserve_all_data_layers=True,depsgraph=dg);copy=bpy.data.objects.new('Batch fragment',data);coll.objects.link(copy);copy.parent=parent;copy.matrix_parent_inverse=o.matrix_parent_inverse.copy();copy.matrix_basis=o.matrix_basis.copy();copy.select_set(True);copies.append(copy)
        bpy.context.view_layer.objects.active=copies[0];bpy.ops.object.join();final=copies[0];final.name=parent.name+'_'+tag.strip('_');merged.append(final);omit.update(objects)
    return omit,merged

def center_free_parts():
    # These loose pieces have no assembly datum. Centre their contact envelope in the pickup plane.
    for coll,origin,_ in assets:
        if origin['asset_id'] not in {'bench-keyboard-65','bench-optical-mouse','hdmi-a-bench-cable','usb-install-media'}:continue
        bpy.context.view_layer.update();dg=bpy.context.evaluated_depsgraph_get();pts=[]
        for ob in coll.objects:
            if ob.type not in {'MESH','FONT','CURVE'}:continue
            ev=ob.evaluated_get(dg);me=ev.to_mesh();pts.extend(ev.matrix_world@v.co for v in me.vertices);ev.to_mesh_clear()
        correction=Vector([(min(p[k] for p in pts)+max(p[k] for p in pts))/2 for k in (0,1)]+[min(p.z for p in pts)])
        for child in origin.children:child.location-=correction
        origin['basis']='Centre of grounded part footprint; +Y up in glTF.'
    bpy.context.view_layer.update()

def export_assets():
    center_free_parts();(BASE/'parts').mkdir(exist_ok=True)
    for data,(coll,origin,layout) in zip(rows,assets):
        omit,merged=export_repeats(coll,origin)
        for ob in bpy.context.selected_objects:ob.select_set(False)
        for ob in coll.objects:ob.select_set(ob not in omit)
        bpy.context.view_layer.objects.active=origin; bpy.context.view_layer.update()
        glove = data['id'].startswith('service-glove-')
        result=bpy.ops.export_scene.gltf(filepath=str(BASE/data['file']),export_format='GLB',use_selection=True,export_yup=True,export_apply=not glove,export_extras=True,export_animations=False,export_cameras=False,export_lights=False)
        assert result=={'FINISHED'},(data['id'],result)
        for ob in merged:bpy.data.objects.remove(ob,do_unlink=True)
    for coll,origin,layout in assets:origin.location=metres(layout)
    for ob in bpy.context.selected_objects:ob.select_set(False)
    sc.world=bpy.data.worlds.new('Neutral studio');sc.world.color=(.28,.28,.28)
    for area in bpy.context.screen.areas:
        if area.type=='VIEW_3D':
            area.spaces.active.region_3d.view_distance=1.29;area.spaces.active.region_3d.view_location=(0,.02,.135);area.spaces.active.region_3d.view_rotation=Vector((-.50,1,-.72)).to_track_quat('-Z','Y');area.spaces.active.shading.color_type='MATERIAL';area.spaces.active.overlay.show_overlays=False;area.spaces.active.clip_start=.0004
    bpy.context.view_layer.update();bpy.ops.wm.save_as_mainfile(filepath=str(BASE/'post-bench.blend'),compress=True)
    (BASE/'manifest.json').write_text(json.dumps({'assets':rows},indent=2,ensure_ascii=False)+'\n',encoding='utf-8')
export_assets()
