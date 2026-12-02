# Blender 4.5: use --python preview.py to render individual plates for the catalogue.
# Compose the final plate with system Python and Pillow: python preview.py --compose
import sys
if '--compose' in sys.argv:
    from pathlib import Path
    from PIL import Image,ImageDraw,ImageFont
    import json,sys
    p=Path(__file__).resolve().parent; rows=json.loads((p/'manifest.json').read_text(encoding='utf8'))['assets']
    order=['ph2-long-driver','ph1-precision-driver','hex-standoff-socket','flush-side-cutters','magnetic-parts-tray','thermal-paste-syringe','thermal-paste-cap','thermal-paste-five-dots','cpu-protective-clamshell','microfiber-cleaning-cloth','esd-wrist-strap','esd-bench-mat','nylon-cable-tie','hook-loop-cable-strap','antistatic-shielding-bag']
    lookup={a['id']:a for a in rows}; W,H=2040,1115; im=Image.new('RGB',(W,H),'#F2F0E8'); d=ImageDraw.Draw(im)
    def font(size,bold=False):return ImageFont.truetype('C:/Windows/Fonts/'+('msyhbd.ttc' if bold else 'msyh.ttc'),size)
    d.text((52,30),'装机工作台',fill='#203633',font=font(47,True));d.text((348,51),'FRACTAL NORTH  /  7700X',font=font(22,True),fill='#376B64'); d.text((W-52,60),'工具与耗材  ·  独立取景，图中尺寸比例各异',anchor='rm',font=font(19),fill='#3D5450');d.line((52,108,W-52,108),fill='#576661',width=2)
    for i,s in enumerate(order):
        asset=lookup[s]; col=i%5; row=i//5; x=52+col*390; y=132+row*321; thumb=Image.open(p/'.preview-work'/(s+'.png')).convert('RGB').resize((375,234),Image.Resampling.LANCZOS); im.paste(thumb,(x,y)); d.text((x+1,y+248),asset['name'],font=font(23,True),fill='#172B29'); ext=[hi-lo for lo,hi in zip(*asset['bounds_blender_mm'])]; d.text((x+1,y+285),'长边 %s mm'%('{:.1f}'.format(max(ext)).rstrip('0').rstrip('.')),font=font(15),fill='#536560')
    im.save(p/'toolsbench-preview.jpg',quality=94,subsampling=0)
    print('SHEET',im.size)
    raise SystemExit(0)
from pathlib import Path
import bpy, math, json
from mathutils import Vector
P=Path(__file__).resolve().parent; tmp=P/'.preview-work'; tmp.mkdir(exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=str(P/'toolsbench.blend')); scene=bpy.context.scene
models=json.loads((P/'manifest.json').read_text(encoding='utf8'))['assets']
scene.render.engine='CYCLES'; scene.cycles.samples=12; scene.cycles.use_denoising=True; scene.cycles.max_bounces=6; scene.cycles.transparent_max_bounces=5
scene.render.resolution_x=480; scene.render.resolution_y=300; scene.render.resolution_percentage=100; scene.render.image_settings.file_format='PNG'; scene.render.film_transparent=False
scene.world=bpy.data.worlds.new('Studio'); scene.world.use_nodes=True; scene.world.node_tree.nodes.get('Background').inputs[0].default_value=(.69,.74,.75,1);scene.world.node_tree.nodes.get('Background').inputs[1].default_value=.42
scene.view_settings.view_transform='AgX'; scene.view_settings.look='AgX - Medium High Contrast'
camdata=bpy.data.cameras.new('Bench plate'); cam=bpy.data.objects.new('Bench camera',camdata);scene.collection.objects.link(cam);scene.camera=cam;camdata.type='ORTHO';camdata.clip_start=.00005;camdata.clip_end=20
bpy.ops.mesh.primitive_plane_add(size=12); floor=bpy.context.object; floor.name='Backdrop'; mat=bpy.data.materials.new('Matte neutral studio');mat.diffuse_color=(.20,.235,.25,1);mat.use_nodes=True;shader=mat.node_tree.nodes.get('Principled BSDF');shader.inputs['Base Color'].default_value=mat.diffuse_color;shader.inputs['Roughness'].default_value=.81;floor.data.materials.append(mat)
def lamp(name):
    data=bpy.data.lights.new(name,'AREA');data.shape='RECTANGLE';ob=bpy.data.objects.new(name,data);scene.collection.objects.link(ob);return ob
lights=[lamp('Left softbox'),lamp('Right strip'),lamp('Top bounce')]; poses=[((-1.0,-1.0,2.0),1.9,1.27,124,(1,.91,.80)),((1.1,.9,1.15),1.25,.38,95,(.76,.88,1)),((-.45,1.85,.85),1.12,.43,68,(1,.96,.84))]
directions={'ph2-long-driver':(1.3,.93,1.08),'ph1-precision-driver':(1.3,.93,1.08),'hex-standoff-socket':(.82,1.86,1.03),'thermal-paste-syringe':(1.16,.92,.90),'thermal-paste-cap':(1,-1.55,.88),'thermal-paste-five-dots':(.43,-1.1,1.45),'esd-wrist-strap':(.52,-1.15,1.33),'nylon-cable-tie':(1.3,.70,1.08),'hook-loop-cable-strap':(1.3,.70,1.08),'flush-side-cutters':(.65,-.35,1.5),'cpu-protective-clamshell':(.82,-1.55,.9),'esd-bench-mat':(.55,-1.17,1.91),'antistatic-shielding-bag':(.54,-1.24,1.92),'microfiber-cleaning-cloth':(.74,-1.26,.85),'magnetic-parts-tray':(.63,-1.24,.97)}
for col in scene.collection.children: col.hide_render=True
for model in models:
    if '--' in sys.argv and model['id'] not in sys.argv[sys.argv.index('--')+1:]: continue
    slug=model['id']; col=bpy.data.collections[slug]; col.hide_render=False; root=bpy.data.objects[slug]; root.location=(0,0,0); bpy.context.view_layer.update()
    dg=bpy.context.evaluated_depsgraph_get(); pts=[]
    for ob in root.children_recursive:
        if ob.type=='MESH':
            e=ob.evaluated_get(dg);pts.extend(e.matrix_world@v.co for v in e.data.vertices)
    view=Vector(directions[slug]).normalized(); rot=view.to_track_quat('Z','Y'); right=rot@Vector((1,0,0)); up=rot@Vector((0,1,0))
    def extents(axis):
        ls=[p.dot(axis) for p in pts];return min(ls),max(ls)
    l,r=extents(right); b,t=extents(up); n,f=extents(view); target=right*((l+r)/2)+up*((b+t)/2)+view*((n+f)/2)
    span=max(r-l,(t-b)*1.6); camdata.ortho_scale=span*1.20; cam.location=target+view*span*3.2; cam.rotation_euler=rot.to_euler(); floor.location.z=min(p.z for p in pts)-.000015
    for lampob,(direction,w,h,energy,color) in zip(lights,poses):
        lampob.location=target+Vector(direction)*span;lampob.rotation_euler=(target-lampob.location).to_track_quat('-Z','Y').to_euler(); lampob.data.size=w*span;lampob.data.size_y=h*span;lampob.data.energy=energy*span*span;lampob.data.color=color
    scene.render.filepath=str(tmp/(slug+'.png')); bpy.ops.render.render(write_still=True);col.hide_render=True
print('RENDERED',len(models),'independent product plates')
