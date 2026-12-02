"""Render eight isolated views of the editable collection into a contact sheet. Run inside Blender."""
from pathlib import Path
import os,sys,tempfile,subprocess,json,bpy
from mathutils import Vector
base=Path(__file__).resolve().parent
bpy.ops.wm.open_mainfile(filepath=str(base/'post-bench.blend'))
sc=bpy.context.scene;sc.render.engine='CYCLES';sc.cycles.samples=10;sc.cycles.use_denoising=True;sc.render.threads_mode='FIXED';sc.render.threads=4;sc.render.film_transparent=True;sc.render.resolution_x=548;sc.render.resolution_y=380;sc.render.resolution_percentage=100;sc.render.image_settings.file_format='PNG';sc.render.image_settings.color_mode='RGBA';sc.view_settings.view_transform='AgX'
sc.world.use_nodes=True;sc.world.node_tree.nodes['Background'].inputs[0].default_value=(.6,.68,.73,1);sc.world.node_tree.nodes['Background'].inputs[1].default_value=.46
def obj(name,data):
    x=bpy.data.objects.new(name,data);sc.collection.objects.link(x);return x
cam=obj('Preview_camera',bpy.data.cameras.new('Camera'));cam.data.type='ORTHO';cam.data.clip_start=.00005;cam.data.clip_end=20;sc.camera=cam
lamps=[]
for name,col,power,pos in [('Key',(1,.89,.75),47,(-1.0,-1.3,2)),('Fill',(.72,.86,1),32,(1.3,-.8,1.2)),('Rim',(.72,1,.94),63,(.6,1.2,1.2))]:
    la=bpy.data.lights.new(name,'AREA');la.color=col;ob=obj(name,la);lamps.append((ob,power,Vector(pos)))
dirs={'service-glove-r':(.28,-.54,1.45),'service-glove-l':(-.28,-.54,1.45),'post-monitor-24':(.38,-1.6,.46),'post-monitor-stand':(.72,-1.05,.57),'bench-keyboard-65':(.06,-.60,1.35),'bench-optical-mouse':(-.8,.70,.88),'hdmi-a-bench-cable':(.09,-.68,1.3),'usb-install-media':(.78,.92,.91)}
with tempfile.TemporaryDirectory(prefix='preview-',dir=base) as tmp:
    for slug,direction in dirs.items():
        c=bpy.data.collections[slug]
        for other in sc.collection.children:other.hide_render=(other!=c)
        bpy.context.view_layer.update();dg=bpy.context.evaluated_depsgraph_get();points=[]
        for o in c.objects:
            if o.type in {'MESH','CURVE','FONT'}:
                ev=o.evaluated_get(dg);me=ev.to_mesh();points.extend(ev.matrix_world @ v.co for v in me.vertices);ev.to_mesh_clear()
        d=Vector(direction).normalized();q=(-d).to_track_quat('-Z','Y');rx=q@Vector((1,0,0));ry=q@Vector((0,1,0));coords=[[p.dot(a) for p in points] for a in [rx,ry,d]];limits=[(min(vals),max(vals)) for vals in coords];cent=sum((a*((b+t)/2) for a,(b,t) in zip([rx,ry,d],limits)),Vector());width=max(limits[0][1]-limits[0][0],(limits[1][1]-limits[1][0])*548/380);cam.data.ortho_scale=width*1.13;cam.location=cent+d*width*2.6;cam.rotation_euler=q.to_euler()
        for lamp,power,offset in lamps:
            lamp.location=cent+offset*width;lamp.rotation_euler=(cent-lamp.location).to_track_quat('-Z','Y').to_euler();lamp.data.size=width*1.05;lamp.data.energy=power*width**2
        sc.render.filepath=str(Path(tmp)/(slug+'.png'));bpy.ops.render.render(write_still=True)
    py=os.environ.get('BENCH_IMAGE_PYTHON') or 'python';subprocess.run([py,str(base/'sheet.py'),tmp],check=True)
