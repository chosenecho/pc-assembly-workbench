"""Render posed triangles captured by godot-check/capture_poses.gd. Run in Blender background."""
from pathlib import Path
import base64, json, os, sys


def label_sheets():
    from PIL import Image, ImageDraw, ImageFont
    fonts=Path(os.environ.get('WINDIR','C:/Windows'))/'Fonts'
    font=ImageFont.truetype(str(fonts/'msyh.ttc'),21)
    subfont=ImageFont.truetype(str(fonts/'msyh.ttc'),18)
    heads=['开放','食指按压','捏合','捏合按压','抓握','工具握持','平贴扶持']
    for tag in ['before','after']:
        path=Path(__file__).resolve().parent/f'glove-poses-{tag}.png'
        im=Image.open(path).convert('RGB')
        if im.height!=900:continue
        n=im.width//300;dest=Image.new('RGB',(138+im.width,1026),'#e9edeb');dest.paste(im,(138,74))
        draw=ImageDraw.Draw(dest);draw.text((20,35),'手套近景',fill='#23343c',font=font,anchor='lm')
        for i,txt in enumerate(heads[:n]):draw.text((138+300*i+150,35),txt,fill='#23343c',anchor='mm',font=font)
        for i,txt in enumerate(['左手 · 手背','右手 · 手心','右手 · 侧面']):draw.text((69,74+300*i+150),txt,fill='#23343c',anchor='mm',font=subfont)
        draw.text((20,999),'Godot 运行时蒙皮姿势 · 同机位近景' if tag=='after' else 'Godot 运行时原模型 · 同机位近景',fill='#47575c',anchor='lm',font=subfont)
        dest.save(path,optimize=True)


if '--label' in sys.argv:
    label_sheets()
    sys.exit(0)

import bpy
import numpy as np
from mathutils import Vector

base = Path(__file__).resolve().parent
src = Path(os.environ.get('GLOVE_CAPTURE', Path(os.environ['APPDATA']) / 'Godot/app_userdata/装机工作台/glove-review'))
tag = os.environ.get('GLOVE_STAGE', 'after')
poses = ['open', 'press', 'pinch', 'pinch_press', 'grip', 'drive']
if (src / '1-brace.json').exists():
    poses.append('brace')
views = [(0,(-.27,-.31,1)), (1,(-.45,-.30,-1)), (1,(-.95,.61,.56))]
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = 'BLENDER_WORKBENCH'
sh = sc.display.shading
sh.light = 'STUDIO'; sh.studio_light = 'paint.sl'; sh.color_type = 'VERTEX'
sh.show_shadows = True; sh.show_cavity = True; sh.cavity_type = 'WORLD'
sh.cavity_ridge_factor = .65; sh.cavity_valley_factor = .6
sh.background_type = 'WORLD'; sc.world = bpy.data.worlds.new('Slate'); sc.world.color = (.135,.155,.17)
sc.view_settings.view_transform = 'Standard'
cell = .208
for row,(side, direction) in enumerate(views):
    view = Vector(direction).normalized().to_track_quat('Z','Y').inverted().to_matrix()
    # Finger axis points up the sheet in all three views.
    fwd = view @ Vector((0,1,0))
    if fwd.y < 0:
        from mathutils import Matrix
        import math
        view = Matrix.Rotation(math.pi,3,'Z') @ view
    for col, pose in enumerate(poses):
        vs=[]; fs=[]; cs=[]
        for s in json.loads((src / f'{side}-{pose}.json').read_text('utf8')):
            pts=np.frombuffer(base64.b64decode(s['p']),'<f4').reshape(-1,3)
            faces=np.frombuffer(base64.b64decode(s['i']),'<i4').reshape(-1,3)[:,::-1]
            colors=np.frombuffer(base64.b64decode(s['c']),'<f4').reshape(-1,4)
            fs.extend((faces+len(vs)).tolist());vs.extend(pts.tolist());cs.extend(colors.tolist())
        points=np.array(vs) @ np.array(view).T
        points[:,:2] -= (points[:,:2].min(axis=0) + points[:,:2].max(axis=0))*.5
        points[:,0] += cell*(col-(len(poses)-1)/2);points[:,1] += cell*(1-row)
        me=bpy.data.meshes.new(pose);me.from_pydata(points.tolist(),[],fs);me.update()
        ca=me.color_attributes.new(name='Fabric',type='FLOAT_COLOR',domain='POINT');ca.data.foreach_set('color',np.asarray(cs,dtype='f').ravel());me.color_attributes.active_color=ca
        if 'uv' in s:
            uv=np.frombuffer(base64.b64decode(s['uv']),'<f4').reshape(-1,2).copy();uv[:,1]=1-uv[:,1]
            layer=me.uv_layers.new(name='Sewn panels');idx=np.empty(len(me.loops),dtype='i');me.loops.foreach_get('vertex_index',idx);layer.data.foreach_set('uv',uv[idx].ravel())
            mat=bpy.data.materials.get(s['tex'])
            if not mat:
                mat=bpy.data.materials.new(s['tex']);mat.use_nodes=True;n=mat.node_tree.nodes.new('ShaderNodeTexImage');n.image=bpy.data.images.load(str(src/s['tex']));mat.node_tree.nodes.active=n;mat.node_tree.links.new(n.outputs['Color'],mat.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
            me.materials.append(mat);sh.color_type='TEXTURE'
        for poly in me.polygons: poly.use_smooth=True
        ob=bpy.data.objects.new(f'{row}-{pose}',me);sc.collection.objects.link(ob)
camera=bpy.data.cameras.new('Contact sheet');camera.type='ORTHO';camera.ortho_scale=cell*len(poses);camera.clip_start=.01
ob=bpy.data.objects.new('Camera',camera);sc.collection.objects.link(ob);sc.camera=ob;ob.location=(0,0,2)
sc.render.resolution_x=300*len(poses);sc.render.resolution_y=900;sc.render.resolution_percentage=100
sc.render.filepath=str(base/f'glove-poses-{tag}.png');bpy.ops.render.render(write_still=True)
print('Rendered pose sheet',sc.render.filepath)
