"""Rebuild the PC bench cable library in Blender 4.5+. Run blender -b -P build_cables.py.
Set DSH_BLENDER_PLUGIN to the optional plugin installation to use its native sweep operator.
Positions and profile dimensions in this script are millimetres."""
from pathlib import Path
import os, sys, math, json
import bpy, bmesh
from mathutils import Vector, Quaternion
from math import sin, cos, pi

BASE = Path(__file__).resolve().parent
PARTS = BASE / 'parts'
PARTS.mkdir(parents=True, exist_ok=True)
PLUGIN = Path(os.environ.get('DSH_BLENDER_PLUGIN', Path.home() / '.dsh/profiles/desktop/node_modules/dsh-blender-plugin'))
if (PLUGIN / 'runtime/py/core/kit.py').is_file():
    sys.path.insert(0, str(PLUGIN))
    from runtime.py.core import kit, sweep
else:
    sweep = None
M = .001
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = 1.0
bpy.context.preferences.filepaths.save_version = 0
materials = []
def mat(name, rgb, metallic=0, rough=.42):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value = (*rgb, 1)
    bs.inputs['Metallic'].default_value = metallic
    bs.inputs['Roughness'].default_value = rough
    materials.append(m)
    return m
nylon=mat('PA66 · graphite',(.036,.045,.055),0,.32)
wall=mat('Key wells · charcoal',(.019,.024,.030),0,.44)
black=mat('Cable elastomer',(.023,.028,.034),0,.53)
slate=mat('Cable elastomer · slate',(.043,.052,.059),0,.48)
gold=mat('Plated contact · gold',(.72,.411,.112),.76,.28)
tin=mat('Tinned terminals',(.51,.57,.62),.82,.25)
chrome=mat('Shield · nickel',(.37,.42,.48),.8,.27)
blue=mat('SuperSpeed · blue',(.035,.19,.47),0,.35)
red=mat('SATA jacket · oxide',(.36,.038,.024),0,.46)
white=mat('Pad print · warm grey',(.64,.68,.69),0,.49)
pcb=mat('Solder mask · pine',(.022,.094,.073),0,.39)
lens=mat('Diffuser · cool white',(.68,.78,.81),0,.2)

def rect(w,h,cut=.16):
    x,z=w/2,h/2; c=min(w*.3,h*.3,cut)
    return [(-x+c,-z),(x-c,-z),(x,-z+c),(x,z-c),(x-c,z),(-x+c,z),(-x,z-c),(-x,-z+c)]
def keyrect(w,h,style=0):
    p=rect(w,h,.08)
    if style:
        x,z=w/2,h/2; c=min(w,h)*.27
        if style==1: p[0],p[1],p[2],p[7]=(-x+c,-z),(x-c,-z),(x,-z+c),(-x,-z+c)
        else: p[3],p[4],p[5],p[6]=(x,z-c),(x-c,z),(-x+c,z),(-x,z-c)
    return p
def shifted(poly,x,z): return [(a+x,b+z) for a,b in poly]
def circle(rx,rz,n=20): return [(rx*cos(i*2*pi/n),rz*sin(i*2*pi/n)) for i in range(n)]
def empty(name, col, parent=None):
    obj=bpy.data.objects.new(name,None); col.objects.link(obj); obj.parent=parent
    obj.empty_display_type='PLAIN_AXES'; obj.empty_display_size=.005
    return obj

class Shape:
    def __init__(self): self.v=[]; self.f=[]; self.mi=[]
    def face(self,idx,mt): self.f.append(tuple(idx)); self.mi.append(materials.index(mt))
    def loop(self,poly,y):
        off=len(self.v); self.v.extend([(x*M,y*M,z*M) for x,z in poly]); return list(range(off,len(self.v)))
    def skin(self,a,b,mt,inward=False):
        for i in range(len(a)):
            j=(i+1)%len(a); quad=[a[i],b[i],b[j],a[j]]
            self.face(quad[::-1] if inward else quad,mt)
    def solid(self,poly,y1,y2,mt):
        a,b=self.loop(poly,y1),self.loop(poly,y2); self.face(a,mt); self.skin(a,b,mt); self.face(b[::-1],mt)
    def ring(self,outer,inner,y1,y2,mt):
        assert len(outer)==len(inner)
        a,b=self.loop(outer,y1),self.loop(outer,y2); c,d=self.loop(inner,y1),self.loop(inner,y2)
        self.skin(a,b,mt); self.skin(c,d,mt,True)
        for i in range(len(a)):
            j=(i+1)%len(a); self.face((a[i],a[j],c[j],c[i]),mt); self.face((b[j],b[i],d[i],d[j]),mt)
    def box(self,x,y,z,w,d,h,mt=nylon,c=.22):
        shape=shifted(rect(w,h,c),x,z)
        if min(w,d,h)<2.8 or c<.12: return self.solid(shape,y,y+d,mt)
        bevel=min(.32,c,w*.05,d*.07,h*.07); cap=shifted(rect(w-bevel*2,h-bevel*2,max(.08,c-bevel*.45)),x,z)
        a=self.loop(cap,y); b=self.loop(shape,y+bevel); e=self.loop(shape,y+d-bevel); f=self.loop(cap,y+d)
        self.face(a,mt); self.skin(a,b,mt); self.skin(b,e,mt); self.skin(e,f,mt); self.face(f[::-1],mt)
    def rim(self,x,y,z,w,h,d,t,mt=nylon,c=.26):
        self.ring(shifted(rect(w,h,c),x,z),shifted(rect(w-2*t,h-2*t,c*.8),x,z),y,y+d,mt)
    def obj(self,name,col,parent):
        mesh=bpy.data.meshes.new(name); mesh.from_pydata(self.v,[],self.f); mesh.update()
        used=sorted(set(self.mi))
        for n in used: mesh.materials.append(materials[n])
        for face,idx in zip(mesh.polygons,self.mi): face.material_index=used.index(idx)
        ob=bpy.data.objects.new(name,mesh); col.objects.link(ob); ob.parent=parent
        return ob

def label(col, parent, text, x,y,z,size):
    f=bpy.data.curves.new('Mould mark '+text,'FONT'); f.body=text; f.align_x='CENTER'; f.align_y='CENTER'; f.size=size*M; f.resolution_u=2
    o=bpy.data.objects.new('Legend '+text,f); col.objects.link(o); o.parent=parent; o.location=Vector((x,y,z))*M; f.materials.append(white)
    bpy.context.view_layer.objects.active=o; o.select_set(True); bpy.ops.object.convert(target='MESH'); o.select_set(False)

class End:
    def __init__(self,group,name,x,y,z,yaw=0):
        self.col=group.col; self.b=Shape(); self.root=empty('MATE_'+name,self.col,group.root); self.root.location=Vector((x,y,z))*M; self.root.rotation_euler.z=yaw
        self.root['interface_normal_blender']='-Y local'; self.pos=Vector((x,y,z)); self.yaw=yaw; self.tags=[]
    def at(self,x,y,z):
        return self.pos+Vector((x*cos(self.yaw)-y*sin(self.yaw),x*sin(self.yaw)+y*cos(self.yaw),z))
    def text(self,s,x,y,z,size): self.tags.append((s,x,y,z,size))
    def finish(self):
        if self.b.v: self.b.obj('Housing '+self.root.name,self.col,self.root)
        for args in self.tags: label(self.col,self.root,*args)

def latch(b,x,y,z,w):
    b.box(x,y+3,z+.55,w,2,1.1); b.box(x,y+.1,z+1.25,w,8.5,1.0); b.box(x,y,z+.72,w,1.1,1.6)
    for k in range(3): b.box(x,y+5.4+k*.8,z+1.9,w-.35,.28,.35,slate)
def grips(b,x,y,z,w,h,n=3,corner=.26):
    for k in range(n): b.rim(x,y+k*1.25,z,w+.32,h+.32,.47,.46,nylon,corner)
def tipmarker(b,x,y,z):
    p=[(x-1,y+.9,z),(x+1,y+.9,z),(x,y-1,z)]; ids=[]
    for pt in p: ids.append(len(b.v)); b.v.append(tuple(i*M for i in pt))
    b.face(ids,white)

def grid(end,n,r,p=4.2,sections=None,missing=(),tag='',header=False,kind='mini',x0=0,z0=0,key_start=0):
    b=end.b; w=n*p; h=r*p; dep=14 if p>=3 else 8.4
    sections=sections or [n]; split=0
    for sec in sections:
        cx=x0+(split+sec/2-n/2)*p; sw=sec*p-.13
        b.box(cx,dep*.51,z0,sw,dep*.49,h+.18,nylon)
        b.rim(cx,.1,z0,sw+.32,h+.42,dep*.52,.39,nylon)
        if header: b.box(cx,dep-.8,z0,sw+1.45,1.55,h+1.4)
        if kind in ('mini','pcie','eps') and not header:
            if sec>=2: latch(b,cx,1.6,z0+h/2+.15,min(5,sw*.47))
            b.rim(cx,dep-3,z0,sw+.46,h+.6,1.0,.58,nylon)
        split+=sec
    for j in range(r):
        for i in range(n):
            x=x0+(i-(n-1)/2)*p; z=z0+(j-(r-1)/2)*p; mid=(i,j) in missing
            if mid:
                if not header: b.box(x,0,z,p-.20,dep*.54,p-.2,nylon)
                continue
            if kind=='eps': style=((0,1,1,0),(1,0,0,1))[j][i+key_start]
            elif kind=='pcie': style=((1,1,0,0),(0,0,1,1))[j][i+key_start]
            elif kind=='mini': style=(i+j+(i//3))%2
            elif kind=='micro': style=(i+j)%2
            else: style=0
            if header and kind=='pin':
                b.box(x,.18,z,p*.23,dep*.65,p*.23,tin,.05)
            else:
                outer=shifted(rect(p-.12,p-.12,.10),x,z); inn=shifted(keyrect(p*.745,p*.745,style),x,z)
                b.ring(outer,inn,0,dep*.53,wall)
                if header: b.box(x,1.4,z,p*.26,dep*.48,p*.26,tin,.07)
                else:
                    a=.48*p; well=.43*p; rim=.12*p; oy=1.0 if p<3 else 1.8
                    b.ring(shifted(rect(a,well,.12),x,z),shifted(rect(a-rim,well-rim,.09),x,z),oy,dep*.52,tin)
    if tag: end.text(tag,x0+(w*.25 if p>=3 else 0),dep*.72,z0+h/2+.105,min(1.8,dep*.17))
    return dep

def pinplug(end,n,r,miss,tag,header=False,p=2.54):
    d=grid(end,n,r,p,missing=miss,tag=tag,header=header,kind='pin')
    if tag == 'PWM' and not header:
        # The motherboard guide is 6.8 mm wide, offset toward pins 1–3.
        # Leave its insertion channel open up to the top of the guide wall.
        b = end.b
        # Narrow only the outer wall beyond the terminal wells. The rim and
        # bevels keep distinct vertices and the individual pin holes keep their width.
        well_edge = -.96 * M
        b.v = [(x, y, well_edge + (z - well_edge) * .30 if z < well_edge else z)
               for x, y, z in b.v]
        for x in (-4.80, 2.86):
            b.box(x, 0, -2.0, .50, 7.0, 2.10, nylon, .08)
        b.box(-.97, 0, -2.95, 8.16, 7.0, .58, nylon, .08)
    elif n==4 and r==1:
        b=end.b; b.box(-1.5,1,2.1,7.0,6,1.7); b.box(-4.1,1,3.1,1,5.5,1.8); b.box(1.05,1,3.1,1,5.5,1.8)
    return d

def sata(end,power=False,device=False,x0=0):
    b=end.b; n=15 if power else 7; span=(n-1)*1.27; w=span+5.0; h=5.4
    # Asymmetric stepped mouth: its short leg and long contact bank form the SATA L key.
    def lshape(wid,hh):
        l=-wid/2; rr=wid/2; low=-hh/2; high=hh/2
        return [(l,low),(rr,low),(rr,high),(rr-1.4,high),(rr-1.4,high-1.4),(l,high-1.4)]
    if device:
        b.solid(shifted(lshape(w-1.4,h-1.25),x0,0),0,6.3,nylon)
        for i in range(n): b.box(x0-span/2+i*1.27,.25,-(h-1.25)/2-.04,.67,4.9,.14,gold,.04)
        b.box(x0,6,0,w+1.2,2.4,h+1.0)
    else:
        inner=lshape(w-1.4,h-1.0); outer=[(-w/2,-h/2),(w/2,-h/2),(w/2,h/2),(w/2-1.7,h/2),(w/2-1.8,h/2-.08),(-w/2,h/2-.08)]
        b.ring(shifted(outer,x0,0),shifted(inner,x0,0),0,6.3,nylon)
        for i in range(n): b.box(x0-span/2+i*1.27,.8,-h/2+.63,.58,5.2,.27,gold,.06)
        b.box(x0,6.1,0,w+.8,8.2,h+1.2); grips(b,x0,10.7,0,w+1,h+1.5)
        if not power:
            # Side profile of the folded steel locking spring, extruded across the connector.
            yz=[(1.4,2.85),(3.2,2.85),(4.2,3.50),(8.5,4.05),(9.6,3.67),(10.0,3.40),(9.6,3.30),(8.4,3.73),(4.15,3.21),(3.1,2.59),(1.4,2.59)]
            section=[]
            for xx in (x0-2.9,x0+2.9):
                ids=[]
                for yy,zz in yz: ids.append(len(b.v)); b.v.append((xx*M,yy*M,zz*M))
                section.append(ids)
            aa,bb=section; b.face(aa,chrome); b.face(bb[::-1],chrome)
            for i in range(len(aa)):
                j=(i+1)%len(aa); b.face((aa[i],bb[i],bb[j],aa[j]),chrome)
        end.text('SATA',x0+(-4.1 if not power else 0),9,(h+1.2)/2+.02,1.15 if not power else 1.5)
    return 14

def port(end,typ,x=0):
    b=end.b
    if typ=='A': w,h=13.9,6.8; inner=rect(12.3,5.3,.28); outer=rect(w,h,.36); count=9; pitch=.98; tongue=blue
    elif typ=='C': w,h=9.4,3.45; inner=rect(8.5,2.65,1.30); outer=rect(w,h,1.55); count=12; pitch=.51; tongue=wall
    else: w,h=14,5.1; inner=rect(12.9,3.93,.6); outer=rect(w,h,.87); count=10; pitch=.85; tongue=wall
    b.ring(shifted(outer,x,0),shifted(inner,x,0),0,8,chrome); b.box(x,7.8,0,w,2.5,h,nylon)
    z=-.82 if typ=='A' else 0; thick=1.25 if typ=='A' else .63
    b.box(x,.78,z,w-2.7,7.1,thick,tongue)
    for i in range(count): b.box(x+(i-(count-1)/2)*pitch,1.45,z+thick/2,.30,4.75,.12,gold,.04)
    if typ!='A':
        for i in range(count): b.box(x+(i-(count-1)/2)*pitch,1.45,z-thick/2,.30,4.75,.12,gold,.04)
    b.box(x,10,0,w+1.1,3.2,h+1.0); return 13

def usb3(end):
    d=grid(end,10,2,2,missing={(9,1)},tag='',kind='pin'); b=end.b
    b.rim(0,-.10,0,20.7,4.9,1,.5,blue); b.box(0,6.5,0,21.5,10,7.1,nylon); b.box(-5.8,.8,2.6,3.3,5.7,.95,blue); grips(b,0,12.4,0,21.7,7.4)
    end.text('USB 3.0',0,9.7,3.56,2.4); return 16
def audiojack(end,x,color):
    b=end.b; b.ring(shifted(circle(4.5,4.5),x,0),shifted(circle(1.8,1.8),x,0),0,6,nylon)
    b.ring(shifted(circle(3.65,3.65),x,0),shifted(circle(2.08,2.08),x,0),-.22,.05,color)
    b.box(x,5.9,0,9.2,8.3,9.2); b.box(x+1.7,3,0,.23,3,.45,tin)

def typee(end):
    b=end.b; w,h=13.2,4.5; outer=rect(w,h,.72); inner=rect(w-1.05,h-1.1,.52)
    b.ring(outer,inner,0,6.8,chrome); b.box(0,.45,0,w-1.3,6.5,1.2,wall)
    for row in (-1,1):
        for i in range(10): b.box((i-4.5)*.91,.55,row*.64,.37,5.6,.14,gold,.04)
    b.box(0,6.5,0,15.4,11,7.4); grips(b,0,12.8,0,15.6,7.6); end.text('TYPE-E',0,9.9,3.72,1.85); return 17

def iec(end,src=False):
    b=end.b; outline=[(-12,-8),(12,-8),(12,3.4),(7.4,8.3),(-7.4,8.3),(-12,3.4)]
    if src:
        inner=[(x*.88,z*.85) for x,z in outline]; b.ring(outline,inner,0,15,nylon); b.box(0,14.9,0,29,3.2,20)
        for x,z in [(-6.6,-2.2),(6.6,-2.2),(0,4.2)]: b.box(x,2.5,z,2.1,12.5,3.9,tin)
        for x in (-13.2,13.2): b.box(x,12.4,0,2.1,3.1,17)
    else:
        # Distinct apertures are real through-wells in individual face sections.
        b.ring(outline,[(x*.94,z*.90) for x,z in outline],0,10.0,nylon)
        for x,z,dw,dh in [(-6,-2.3,11.95,10.5),(6,-2.3,11.95,10.5),(0,4.3,13.8,6.0)]:
            face=shifted(rect(dw,dh,.3),x,z); hole=shifted(rect(2.7,4.8,.16),x,z)
            b.ring(face,hole,.25,10.2,wall); b.box(x+1.15,2,z,.22,6.8,3.7,tin)
        b.box(0,9.5,0,25.2,22.3,17.2,nylon,2.0); grips(b,0,22.5,0,25.5,17.6,5,2.1)
        end.text('IEC C13',0,16,8.62,3.0)
    return 32
def mains(end):
    b=end.b; b.solid(shifted(rect(31,26,6),0,0),0,21,nylon); b.box(0,19,0,27,9,22,nylon,4)
    for x,z,ang,l in [(-7,-3,-30,16),(7,-3,30,16),(0,6.5,0,19)]:
        a=math.radians(ang); poly=[(x+u*cos(a)-v*sin(a),z+u*sin(a)+v*cos(a)) for u,v in rect(1.6,6.3,.19)]
        b.solid(poly,-l,0.45,tin)
    grips(b,0,13.8,0,31.2,26.2,3,6.15); end.text('10 A',0,8,13.02,3); return 28

records=[]; assets=[]
class Group:
    def __init__(self,slug,name,use,basis):
        self.id=slug; self.col=bpy.data.collections.new(slug); scene.collection.children.link(self.col)
        self.root=empty(slug,self.col); self.root['title']=name; self.root['basis']=basis
        self.wires=[]; self.ends=[]; self.lengths=[]; self.radii=[]
        records.append(dict(id=slug,name=name,file='parts/'+slug+'.glb',use=use,basis=basis)); assets.append(self)
    def end(self,name,x,y=0,z=0,yaw=0):
        e=End(self,name,x,y,z,yaw); self.ends.append(e); return e
    def wire(self,pts,rad,mt=black,flat=None):
        # Native DSH parallel-transport sweep, with a Blender curve fallback for portable rebuilding.
        name='Cable '+self.id+' '+str(len(self.wires)+1).zfill(2); path=[list(p*M) for p in pts]
        profile={'type':'circle','radius':rad*M,'segments':8}
        if flat:
            w,h=flat; profile={'type':'points','points':[(u*M,v*M) for u,v in rect(w,h,.5)]}
        if sweep:
            answer=json.loads(sweep.sweep_build(path=path,profile=profile,name=name,collection=self.col.name,up=[1,0,0] if flat else [0,0,1],smooth=not flat))
            if not answer['ok']: raise ValueError((name,answer))
            ob=bpy.data.objects[answer['name']]; self.lengths.append(answer['length']); self.radii.append(answer['analysis']['min_radius'])
        else:
            profile2=profile.get('points') or [(rad*M*cos(k*pi/4),rad*M*sin(k*pi/4)) for k in range(8)]
            coords=[Vector(v) for v in path]; normals=[]; tangent=[]; vertices=[]; faces=[]
            for i,q in enumerate(coords):
                t=coords[min(i+1,len(coords)-1)]-coords[max(i-1,0)]; t.normalize()
                direction=(tangent[-1].rotation_difference(t)@normals[-1]) if i else (Vector((1,0,0)) if flat else Vector((0,0,1)))
                normal=(direction-t*t.dot(direction)).normalized(); lateral=t.cross(normal).normalized()
                tangent.append(t); normals.append(normal)
                vertices.extend(tuple(q+normal*u+lateral*v) for u,v in profile2)
            size=len(profile2); last=(len(coords)-1)*size
            for i in range(len(coords)-1):
                for k in range(size):
                    j=(k+1)%size; start=i*size; faces.append((start+k,start+j,start+size+j,start+size+k))
            first_cap=len(vertices); vertices.extend((coords[0],coords[-1]))
            for k in range(size):
                j=(k+1)%size; faces.extend(((first_cap,j,k),(first_cap+1,last+k,last+j)))
            mesh=bpy.data.meshes.new(name); mesh.from_pydata(vertices,[],faces); mesh.update()
            for face in mesh.polygons: face.use_smooth=not flat
            ob=bpy.data.objects.new(name,mesh); self.col.objects.link(ob); self.lengths.append(sum((pts[i]-pts[i-1]).length*M for i in range(1,len(pts))))
        ob.parent=self.root; ob.data.materials.append(mt); self.wires.append(ob)
    def route(self,a,b,depth,rad,mt=black,lane=0,flat=None):
        # Straight strain-relief exits flow through two cubic arcs with a common horizontal apex tangent.
        first,last=a.copy(),b.copy(); straight=16.0 if rad>.85 and not flat else 3.5
        a=a+Vector((0,straight,0)); b=b+Vector((0,straight,0))
        crown=Vector(((a.x+b.x)/2,max(a.y,b.y)+depth+lane,(a.z+b.z)*.5+3.3))
        side=1 if b.x>a.x else -1; span=abs(b.x-a.x); dx=max(6,span*.28)
        def bez(p,u,v,q,t): return (1-t)**3*p+3*(1-t)**2*t*u+3*(1-t)*t*t*v+t**3*q
        left=[a,a+Vector((0,depth*.55,0)),crown-Vector((side*dx,0,0)),crown]
        right=[crown,crown+Vector((side*dx,0,0)),b+Vector((0,depth*.55,0)),b]
        pts=[bez(*left,i/16) for i in range(17)]+[bez(*right,i/16) for i in range(1,17)]
        self.wire([first]+pts+[last],rad,mt,flat)
    def finish(self):
        for e in self.ends: e.finish()
        # Parent the two mating frames and the cable to a single centered, grounded pickup root.
        bpy.context.view_layer.update(); pts=[]
        for ob in self.col.objects:
            if ob.type in {'MESH','CURVE'}: pts.extend(ob.matrix_world@Vector(v) for v in ob.bound_box)
        low=[min(p[k] for p in pts) for k in range(3)]; high=[max(p[k] for p in pts) for k in range(3)]
        shift=Vector((-(low[0]+high[0])/2,-(low[1]+high[1])/2,-low[2]))
        for child in self.root.children: child.location+=shift
        self.root['asset_origin']='grounded, centered in XY; MATE_* local -Y points out of interface'
        if self.lengths: self.root['routed_length_m']=[round(min(self.lengths),4),round(max(self.lengths),4)]
        for o in bpy.context.selected_objects: o.select_set(False)
        for o in self.col.objects: o.select_set(True)
        bpy.context.view_layer.objects.active=self.root; bpy.context.view_layer.update()
        merged=None
        if self.wires and all(ob.type=='MESH' for ob in self.wires):
            mesh=bpy.data.meshes.new('Routed wires '+self.id); bm=bmesh.new(); slots=[]
            for wire in self.wires:
                wire.select_set(False); mt=wire.data.materials[0]
                if mt not in slots: slots.append(mt); mesh.materials.append(mt)
                offset=len(bm.faces); bm.from_mesh(wire.data); bm.faces.ensure_lookup_table()
                for i in range(offset,len(bm.faces)): bm.faces[i].material_index=slots.index(mt)
            bm.to_mesh(mesh); bm.free(); merged=bpy.data.objects.new('Routed wires '+self.id,mesh)
            self.col.objects.link(merged); merged.parent=self.root; merged.location=self.wires[0].location.copy(); merged.select_set(True)
            bpy.context.view_layer.update()
        bpy.ops.export_scene.gltf(filepath=str(PARTS/(self.id+'.glb')),export_format='GLB',use_selection=True,export_yup=True,export_extras=True,export_cameras=False,export_lights=False)
        for o in self.col.objects: o.select_set(False)
        if merged:
            mesh=merged.data; bpy.data.objects.remove(merged,do_unlink=True); bpy.data.meshes.remove(mesh)
        print('CABLE_ASSET',self.id,len(self.col.objects),'wires',len(self.wires),flush=True)

def pins(end,n,rows,p,d,missing=(),x0=0,z0=0):
    return [end.at(x0+(i-(n-1)/2)*p,d-.3,z0+(j-(rows-1)/2)*p) for j in range(rows) for i in range(n) if (i,j) not in missing]
def grouped(g,a,b,depth,rad=1.12):
    # Reverse left/right lane order at the return leg of the U. Offset each lane at the crown.
    for i,(left,right) in enumerate(zip(a,b)):
        s=i%(len(a)//2 or 1); g.route(left,right,depth,rad,slate if i%5==0 else black,lane=(s-(len(a)//2-1)/2)*2.25)
def grid_reverse(end,n,r,p,d):
    return [end.at(((n-1)/2-i)*p,d-.3,(j-(r-1)/2)*p) for j in range(r) for i in range(n)]
def boot(end,y,w,h,length):
    b=end.b; b.box(0,y,0,w,length,h,black,min(1.7,h*.24))
    for i in range(4):
        k=i/4; b.rim(0,y+length*(.12+k*.74),0,w+.55-i*.13,h+.48-i*.1,.7,.55,slate,min(1.8,h*.22))
    return y+length-.4
power_basis='按常见 Mini-Fit Jr. 双排 4.2 mm 节距和 ATX 接头布局建模。线长、键位与电源模组端为装机示意。'
small_basis='按 PC 常见 2.54 mm 排针节距绘制。外壳、机箱端和布线姿态为示意尺寸。'
usb_basis='按内部 USB 插头及前置端口的通用外形和触点数量绘制。包胶、布线及固定结构为示意。'
sata_basis='按 SATA 的 L 形键、1.27 mm 节距及标准触点数绘制。线长和锁扣为通用示意。'
micro_basis='按 12 个 3.0 mm 节距主触点及 4 个侧带触点建模。端壳、锁臂和布线尺寸为示意。'
def atx():
    g=Group('cable-atx-24-modular','ATX 24 针主板电源线','主板 24 针接头连接电源侧 18+10 模组接口，两个模组壳分别留有插合原点。',power_basis)
    a=g.end('ATX24',-51); b=g.end('PSU18',43,6); c=g.end('PSU10',80,-9)
    da=grid(a,12,2,tag='ATX 24'); db=grid(b,9,2,tag='MB 18'); dc=grid(c,5,2,tag='MB 10')
    aa=pins(a,12,2,4.2,da); bb=grid_reverse(b,9,2,4.2,db); cc=grid_reverse(c,5,2,4.2,dc)
    targets=bb[:8]+cc[:4]+bb[9:17]+cc[5:9]
    comb(a,12,4.2,da); grouped(g,aa,targets,220,1.09); g.finish()
def split_power(slug,title,sections,tag):
    g=Group(slug,title,'电源侧八针接至设备侧分体端子，两半外壳分别成形，可辨识分割线与定位导轨。',power_basis)
    a=g.end(tag.replace(' ','_'),-39); b=g.end('PSU8',44,6); grid(b,4,2,tag='PSU')
    groups=[]; offset=0; kind='eps' if sections==[2,2] else 'pcie'
    for idx,n in enumerate(sections):
        x=(offset+n/2-2)*4.2+(-.25 if idx==0 else .25); y=0 if idx==0 else (1.1 if kind=='eps' else 2.25)
        seg=g.end('Split',a.pos.x+x,y); seg.root.name='SEGMENT_'+kind.upper()+'_'+str(n*2)+'P_'+str(idx+1)
        seg.root.parent=a.root; seg.root.location=Vector((x,y,0))*M; seg.root['detachable_half']=True
        grid(seg,n,2,kind=kind,key_start=offset); seg.text(tag if idx==0 else '+'+str(n*2),0,10.4,4.31,1.16 if n==1 else 1.45)
        if idx==1: seg.b.box(-n*2.1-.22,6.2,.65,1.05,5.8,1.25,slate)
        groups.append(pins(seg,n,2,4.2,14)); offset+=n
    left,right=groups; first,second=sections
    wires=left[:first]+right[:second]+left[first:]+right[second:]
    comb(a,4,4.2,14); grouped(g,wires,grid_reverse(b,4,2,4.2,14),250 if kind=='eps' else 212); g.finish()
def micro(end,header=False):
    grid(end,6,2,3,header=header,kind='micro'); d=grid(end,4,1,1.45,header=header,kind='pin',z0=4.12)
    if not header:
        end.b.box(0,7.2,0,19.3,9.2,7.5); latch(end.b,0,2.0,4.95,4.6); end.text('12V',5.6,12.8,3.765,1.9)
    return 16.3
def gpu():
    g=Group('cable-gpu-12-plus-4','显卡 12+4 针原生电源线','两个 16 针接头均有 12 个大电流触点与独立的 4 位小信号排。',micro_basis)
    a=g.end('GPU16',-39); b=g.end('PSU16',44,5); da=micro(a); db=micro(b)
    grouped(g,pins(a,6,2,3,da),grid_reverse(b,6,2,3,db),239,.94)
    for i in range(4): g.route(a.at((i-1.5)*1.45,8.1,4.1),b.at((1.5-i)*1.45,8.1,4.1),239,.43,slate,lane=8+i*1.03)
    g.finish()
def sata_power():
    g=Group('cable-sata-power-dual','一拖二 SATA 电源线','六针电源侧模组接头分至两只 15 触点 SATA 电源接头。',sata_basis+' 电源侧模组端为示意。')
    a=g.end('PSU_PERIPHERAL6',-54); b=g.end('SATA_POWER_A',35,7); c=g.end('SATA_POWER_B',69,-17)
    grid(a,3,2,tag='PERIF'); sata(b,True); sata(c,True)
    for i in range(5):
        q=pins(a,3,2,4.2,14)[i]; q2=b.at((2-i)*3.75,13.5,0); q3=c.at((2-i)*3.75,13.5,0)
        g.route(q,q2,180,1.0,slate if i==0 else black,lane=i*2.1); g.route(q2,q3,41,1.0,slate if i==0 else black,lane=i*1.7)
    g.finish()
def sata_data():
    g=Group('cable-sata-data-latched','SATA 7 针锁扣数据线','主板和硬盘侧各有七条触片、单侧 L 形键和金属弹片。',sata_basis)
    a=g.end('SATA_HOST',-38); b=g.end('SATA_DRIVE',44,5); sata(a); sata(b)
    g.route(a.at(0,13.8,0),b.at(0,13.8,0),162,1,red,flat=(7.4,2.1)); g.finish()
def pwm(split):
    g=Group('cable-pwm-y-splitter' if split else 'cable-pwm-extension','PWM 一分二风扇线' if split else 'PWM 四针风扇延长线','四针母头接主板。风扇侧第一路保留测速回传，分接版第二路留空测速针。',small_basis)
    a=g.end('PWM_BOARD',-34); b=g.end('PWM_FAN_PRIMARY',32,4)
    pinplug(a,4,1,(),'PWM'); pinplug(b,4,1,(),'FAN',True)
    aa=pins(a,4,1,2.54,8.4); bb=grid_reverse(b,4,1,2.54,8.4)
    if not split:
        for i,(q,r) in enumerate(zip(aa,bb)): g.route(q,r,117,.56,lane=i*1.3)
    else:
        c=g.end('PWM_FAN_SECONDARY',55,-12); pinplug(c,4,1,{(2,0)},'FAN',True)
        junction=g.end('PWM_JUNCTION',-4,83); junction.root.name='SPLICE_PWM_Y'
        junction.b.box(0,-4.4,0,15.3,8.8,4.9,black,1.4)
        for x in (-4.8,4.8): junction.b.box(x,-4.5,0,1.1,9.0,5.15,slate)
        def lead(start,stop,xcontrol):
            p=start+Vector((0,36,0)); q=stop+Vector((xcontrol,0,0)); result=[]
            for t in [i/20 for i in range(21)]: result.append((1-t)**3*start+3*(1-t)**2*t*p+3*(1-t)*t*t*q+t**3*stop)
            return result
        for i,(q,r) in enumerate(zip(aa,bb)):
            k=(i-1.5)*1.3; g.wire(lead(q,junction.at(-7.4,k,0),-22),.57,black)
            g.wire(lead(r,junction.at(7.4,k,-.73),19),.57,black)
            if i!=2: g.wire(lead(c.at((i-1.5)*2.54,8.1,0),junction.at(7.4,k,.73),33),.57,slate)
    g.finish()
def frontusb(typ):
    big=typ=='3'; g=Group('cable-front-usb3-dual-a' if big else 'cable-front-type-e-usbc','前置 USB 3.0 双 A 口线束' if big else '前置 Type-E 至 USB-C 线束','机箱前置 USB 端口带封装、触片和独立对接节点，另一端接主板内部插座。',usb_basis)
    a=g.end('USB3_19' if big else 'USB_TYPE_E',-37); d=usb3(a) if big else typee(a)
    if big:
        for i,x in enumerate((32,53)):
            e=g.end('FRONT_A'+str(i+1),x,(i-.5)*11); port(e,'A'); ed=boot(e,12.8,9.2,5.6,7)
            g.route(a.at((i-.5)*8.6,d-.5,0),e.at(0,ed,0),163+i*6,2.15,black if i==0 else slate)
    else:
        e=g.end('FRONT_TYPE_C',38,4); port(e,'C'); ed=boot(e,12.7,7.2,5.4,7); ad=boot(a,d-.25,8.0,5.8,7)
        g.route(a.at(0,ad,0),e.at(0,ed,0),169,2.18)
    g.finish()
def audio():
    g=Group('cable-front-hd-audio','前置 HD AUDIO 双插孔线束','主板侧 10-1 位音频母头，机箱侧分别提供耳机和麦克风 3.5 mm 插孔。',small_basis)
    a=g.end('HD_AUDIO',-37); pinplug(a,5,2,{(3,1)},'AUDIO'); e=g.end('AUDIO_JACKS',38,2)
    audiojack(e,-6.5,chrome); audiojack(e,6.5,red); e.b.box(0,8.8,-4.53,25.7,10.2,1.35,pcb)
    d=boot(e,12.8,6,4.8,7); ad=boot(a,8.2,8.3,4.3,8); g.route(a.at(0,ad,0),e.at(0,d,0),146,1.68); g.finish()
def panel():
    g=Group('cable-front-power-led','开机按钮与电源灯分线','分开的 POWER SW、PLED+、PLED− 接头通往机箱按钮与 LED 小板。',small_basis)
    e=g.end('FRONT_SWITCH_LED',38,2); b=e.b; b.box(0,4.8,0,20,1.7,10,pcb); b.box(-3.5,1.5,0,7,3.6,7,wall)
    b.solid(shifted(circle(2.0,2.0),-3.5,0),-1.1,2.0,nylon); b.solid(shifted(circle(1.4,1.4),5,0),-.5,4.95,lens)
    for i in range(4): b.box((i-1.5)*2.54,6.3,0,1.8,2.3,1.8,tin)
    for idx,(x,y,n,tag) in enumerate([(-54,-9,2,'PWR SW'),(-42,0,1,'LED+'),(-35,3,1,'LED-')]):
        a=g.end(tag.replace(' ','_'),x,y); pinplug(a,n,1,(),'',p=2.54); a.b.box(0,4.4,0,n*2.54+.2,6,3.2)
        a.text(tag,0,7.4,1.61,.83 if n==1 else 1.03)
        for i in range(n):
            t=idx+i if idx==0 else idx+1; q=e.at((t-1.5)*2.54,8.1,0)
            g.route(a.at((i-(n-1)/2)*2.54,10.2,0),q,143+idx*3,.61,black if t%2==0 else slate,lane=t*1.25)
    g.finish()
def argb():
    g=Group('cable-argb-5v-keyed','5 V ARGB 三针延长线','四位间距中的第三位封堵，公头对应位置缺针，外壳带 5 V 方向标。',small_basis)
    a=g.end('ARGB_FEMALE',-29); b=g.end('ARGB_MALE',34,6)
    for end,male in [(a,False),(b,True)]:
        grid(end,4,1,2.54,missing={(2,0)},tag='5V',header=male,kind='pin'); tipmarker(end.b,-3.8,5,1.49)
    for i in (0,1,3): g.route(a.at((i-1.5)*2.54,8.1,0),b.at((i-1.5)*2.54,8.1,0),103,.61,slate if i==0 else black,lane=i*1.4)
    g.finish()
def comb(end,n,p,depth):
    b=Shape(); outer_w=n*p+.65; h=p+3.75; y=depth+8.3; d=3.15
    b.rim(0,y,0,outer_w,h,d,.85,slate,.8)
    for i in range(n-1): b.box((i-(n-2)/2)*p,y+.05,0,.84,d-.1,h-.8,slate,.18)
    ob=b.obj('Wire comb '+end.root.name,end.col,end.root.parent); ob.location=end.root.location.copy(); ob.rotation_euler=end.root.rotation_euler.copy()
def powercord():
    g=Group('cable-iec-c13-cn-type-i','IEC C13 国标三脚电源线','IEC C13 母端接电源 C14 入口，另一端为中式三扁脚接地插头，带分段尾套。','按 IEC 60320 C13 和国标三扁脚外观示意。插脚、线长、尾套尺寸为视觉近似。')
    a=g.end('IEC_C13',-61); b=g.end('TYPE_I_CN',68,10); ia=iec(a); ib=mains(b)
    da=boot(a,ia-.6,13.8,11.1,18); db=boot(b,ib-.5,13.5,11,18); g.route(a.at(0,da,0),b.at(0,db,0),378,3.4); g.finish()

def bare_header(end,n,rows,missing,tag,p=2.54,pwm=False):
    b=end.b; w=n*p; h=rows*p; b.box(0,4.4,0,w+.7,2.8,h+.6,nylon)
    for j in range(rows):
        for i in range(n):
            if (i,j) in missing: continue
            x=(i-(n-1)/2)*p; z=(j-(rows-1)/2)*p; b.box(x,0,z,.65,9.3,.65,tin,.08)
    if pwm:
        b.box(-1.2,1.0,2.05,7.75,6,1.0); b.box(-4.8,1.4,1.6,.65,5.6,1.4)
    b.box(0,6.9,0,w+2.9,1.05,h+2.7,pcb); return 8
def headers():
    defs=[('atx-24','主板 ATX 24 针插座','ATX24'),('eps-8','CPU EPS 八针插座','EPS8'),('pcie-8','显卡 PCIe 八针插座','PCIE8'),('gpu-12-plus-4','显卡 12+4 针插座','GPU16'),('sata-combo-22','硬盘 SATA 7+15 针接口','SATA22'),('pwm-4','主板 PWM 四针插座','PWM4'),('argb-5v','主板 5 V ARGB 三针插座','ARGB'),('usb3-19','主板 USB 3.0 19 针插座','USB19'),('type-e','主板前置 USB Type-E 插座','TYPE_E'),('hd-audio','主板 HD AUDIO 排针','AUDIO'),('front-panel','主板前面板开关灯排针','FPANEL'),('iec-c14','电源 IEC C14 器具输入座','IEC_C14')]
    for slug,title,key in defs:
        basis=(power_basis if key in ('ATX24','EPS8','PCIE8') else micro_basis if key=='GPU16' else sata_basis if key=='SATA22' else usb_basis if key in ('USB19','TYPE_E') else '按 IEC 60320 C14 倒角和三枚金属触片近似建模。' if key=='IEC_C14' else small_basis)
        g=Group('socket-'+slug,title,'供近距离观察防呆位和触点。MATE 节点位于配合端面中点，可用于模拟器对接。',basis)
        e=g.end(key,0); b=e.b
        if key in ('ATX24','EPS8','PCIE8'):
            grid(e,12 if key=='ATX24' else 4,2,header=True,kind='pcie' if key=='PCIE8' else 'eps' if key=='EPS8' else 'mini')
            w=50.4 if key=='ATX24' else 16.8; b.box(0,6.5,4.78,7.0,2.7,1.15)
            for x in (-w*.34,w*.34): b.box(x,14.3,-4.4,2.2,2.2,1.5,tin)
        elif key=='GPU16': micro(e,True)
        elif key=='SATA22': sata(e,True,True,-6.5); sata(e,False,True,13.9); b.box(1.0,7,0,41.8,2.3,6.1)
        elif key=='PWM4': bare_header(e,4,1,(),'',pwm=True)
        elif key=='ARGB': bare_header(e,4,1,{(2,0)},'5 V')
        elif key=='USB19':
            bare_header(e,10,2,{(9,1)},'USB',p=2.0); b.rim(0,-.3,0,22.4,6.8,6.6,.85,blue); b.box(-5.9,0,3.05,3.6,5,.45,nylon)
        elif key=='TYPE_E': port(e,'E')
        elif key=='AUDIO': bare_header(e,5,2,{(3,1)},'HD')
        elif key=='FPANEL': bare_header(e,5,2,{(4,1)},'FP')
        elif key=='IEC_C14': iec(e,True)
        g.finish()

def assemble():
    atx(); split_power('cable-eps-4-plus-4','EPS 4+4 针 CPU 电源线',[2,2],'CPU'); split_power('cable-pcie-6-plus-2','PCIe 6+2 针显卡电源线',[3,1],'PCI-E')
    gpu(); sata_power(); sata_data(); pwm(False); pwm(True); frontusb('3'); frontusb('E'); audio(); panel(); argb(); powercord(); headers()
    # Organize loose parts in the master scene only after local-origin export.
    for i,g in enumerate(assets):
        if i<14: g.root.location=((i%5)*.19,(i//5)*.48,0)
        else: g.root.location=(((i-14)%6)*.095,1.34+((i-14)//6)*.075,0)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type=='VIEW_3D':
                sp=area.spaces.active; sp.region_3d.view_distance=1.5; sp.region_3d.view_location=(.35,.63,0); sp.clip_start=.0003
                sp.shading.color_type='MATERIAL'; sp.shading.light='STUDIO'
    bpy.context.view_layer.update()
    scene['collection_titles']='14 complete cable harnesses + 12 socket or header assets'
    bpy.ops.wm.save_as_mainfile(filepath=str(BASE/'north-cables.blend'),compress=True)
    (BASE/'manifest.json').write_text(json.dumps({'assets':records},ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print('COMPLETED cable catalogue',len(records),'native sweep',bool(sweep),flush=True)
if __name__=='__main__': assemble()
