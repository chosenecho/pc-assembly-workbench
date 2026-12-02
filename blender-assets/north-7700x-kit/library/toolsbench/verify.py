# Run with blender -b --factory-startup --python-exit-code 1 --python verify.py
from pathlib import Path
import os, sys, json, hashlib, struct, math
import bpy
from mathutils import Vector
OUT=Path(__file__).resolve().parent
a=json.loads((OUT/'manifest.json').read_text(encoding='utf8'))['assets']
filename=OUT/'toolsbench.blend'
bpy.ops.wm.open_mainfile(filepath=str(filename))
sc=bpy.context.scene; assert sc.unit_settings.scale_length==1 and sc['asset_count']==len(a)==15
def geom(obs):
    dg=bpy.context.evaluated_depsgraph_get(); out=[]
    for ob in obs:
        if ob.type=='MESH':
            e=ob.evaluated_get(dg); out += [e.matrix_world @ p.co for p in e.data.vertices]
    return out
def bb(pts,ofs=None):
    ofs=ofs or Vector((0,0,0)); return [[(fn(p[i] for p in pts)-ofs[i])*1000 for i in range(3)] for fn in (min,max)]
def difference(b,c): return max(abs(x-y) for u,v in zip(b,c) for x,y in zip(u,v))
source={}; worst=0
for row in a:
    sl=row['id']; root=bpy.data.objects[sl]; col=bpy.data.collections[sl]; assert root.parent is None and root in col.objects.values()
    objects=list(root.children_recursive); assert len(objects)==len(col.objects)-1
    source[sl]={'triangles':row['triangles'],'bounds':bb(geom(objects),root.location),'anchors':{o.name:(o.matrix_world.translation-root.location).copy() for o in objects if o.type=='EMPTY'}}
    assert difference(source[sl]['bounds'],row['bounds_blender_mm'])<.004
source_meshes=sum(o.type=='MESH' for o in sc.objects); images=[i for i in bpy.data.images if i.users and i.type=='IMAGE' and i.name!='Render Result']; assert all(im.packed_file for im in images)
core=Path(os.environ.get('DSH_BLENDER_CORE',Path.home()/'.dsh/profiles/desktop/node_modules/dsh-blender-plugin/runtime/py/core'))
native_audit=None
if (core/'offline_bootstrap.py').exists():
    sys.path.insert(0,str(core)); import offline_bootstrap; runtime=offline_bootstrap.boot(['audit'])
    audit=json.loads(runtime['audit_scene'](summary_only=True,top_k=0,self_intersect=True,eps_area=1e-15)); assert audit['verdict']=='pass',audit
    native_audit=dict(verdict=audit['verdict'],totals=audit['totals'])
rows=[]
for row in a:
    sl=row['id']; path=OUT/row['file']; data=path.read_bytes(); assert data[:4]==b'glTF' and hashlib.sha256(data).hexdigest()==row['sha256']
    js=json.loads(data[20:20+struct.unpack_from('<I',data,12)[0]]); assert js['asset']['version']=='2.0' and all('uri' not in d for d in js['buffers']+js.get('images',[]))
    if sl=='microfiber-cleaning-cloth':
        fields=[set(p['attributes']) for m in js['meshes'] for p in m['primitives'] if 'normalTexture' in js['materials'][p['material']]]
        assert len(fields)==3 and all({'TANGENT','TEXCOORD_0','NORMAL','POSITION'}<=f for f in fields)
    assert len(js['scenes'][js.get('scene',0)]['nodes'])==1
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=str(path),merge_vertices=True)
    root=bpy.data.objects[sl]; assert root.parent is None and root.matrix_world.translation.length<1e-7
    obs=list(root.children_recursive); tri=0
    for ob in obs:
        if ob.type=='MESH':
            ob.data.calc_loop_triangles(); tri+=len(ob.data.loop_triangles); assert all(m.material for m in ob.material_slots)
    assert tri==row['triangles'] and sum(o.type=='MESH' for o in obs)==row['mesh_nodes']
    deviation=difference(source[sl]['bounds'],bb(geom(obs))); assert deviation<.02,(sl,deviation); worst=max(worst,deviation)
    for nm,expect in source[sl]['anchors'].items():
        n=bpy.data.objects[nm]; err=(n.matrix_world.translation-expect).length*1000; assert err<.005,(nm,err)
    rows.append({'id':sl,'triangles':tri,'mesh_nodes':row['mesh_nodes'],'anchor_count':len(source[sl]['anchors']),'max_bbox_delta_mm':round(deviation,6)})
result={'source_blend_sha256':hashlib.sha256(filename.read_bytes()).hexdigest(),'source_meshes':source_meshes,'source_packed_images':len(images),'offline_blender_plugin_audit':native_audit,'roundtrip':'Blender 4.5 GLB import; measured local bounds, anchors, materials, embedded resources and triangulation','max_roundtrip_delta_mm':round(worst,6),'assets':rows}
(OUT/'verification.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
print('VERIFIED',len(rows),source_meshes,sum(r['triangles'] for r in rows),worst)
