from pathlib import Path
import bpy,sys,os,json,struct,hashlib,math
from mathutils import Vector
BASE=Path(__file__).resolve().parent;sys.dont_write_bytecode=True
sys.path.insert(0,str(Path(os.environ.get('DSH_BLENDER_CORE',Path.home()/'.dsh/profiles/desktop/node_modules/dsh-blender-plugin/runtime/py/core'))));import offline_bootstrap
plug=offline_bootstrap.boot(['audit']);bpy.ops.wm.open_mainfile(filepath=str(BASE/'post-bench.blend'))
report={'blender':bpy.app.version_string,'scene_unit_metres':bpy.context.scene.unit_settings.scale_length,'blend_md5':hashlib.md5((BASE/'post-bench.blend').read_bytes()).hexdigest(),'assets':[]}
parts=json.loads((BASE/'manifest.json').read_text('utf-8'))['assets'];assert len(parts)==len({p['id'] for p in parts})==8
for part in parts:
    slug=part['id']; source=BASE/('service-gloves.blend' if slug.startswith('service-glove-') else 'post-bench.blend')
    if Path(bpy.data.filepath)!=source:bpy.ops.wm.open_mainfile(filepath=str(source))
    coll=bpy.data.collections[slug];root=next(o for o in coll.objects if not o.parent);assert root['asset_id']==slug;rel=root.matrix_world.inverted();pts=[];dg=bpy.context.evaluated_depsgraph_get()
    for o in coll.objects:
        if o.type not in {'MESH','CURVE','FONT'}: continue
        ev=o.evaluated_get(dg);me=ev.to_mesh();pts.extend(rel @ ev.matrix_world @ v.co for v in me.vertices);ev.to_mesh_clear()
    axis_bounds=[[round(min(p[k] for p in pts)*1000,2),round(max(p[k] for p in pts)*1000,2)] for k in range(3)]
    raw=(BASE/part['file']).read_bytes();magic,version,length=struct.unpack_from('<4sII',raw);assert (magic,version,length)==(b'glTF',2,len(raw));n,chunk=struct.unpack_from('<I4s',raw,12);assert chunk==b'JSON';g=json.loads(raw[20:20+n]);assert not any('uri' in x for x in g.get('images',[])+g['buffers']);assert len(g['scenes'][0]['nodes'])==1
    tris=sum(g['accessors'][p['indices']]['count']//3 for m in g['meshes'] for p in m['primitives']);assert 10<tris<20000
    picks={'service-glove-l':['Tailored_shell'],'service-glove-r':['Tailored_shell'],'hdmi-a-bench-cable':['Cable_jacket','Source_keyed_shield','Display_keyed_shield'],'bench-keyboard-65':['Keycap_row_1','Keycap_row_3'],'bench-optical-mouse':['Ergonomic_upper','Lower_chassis'],'post-monitor-stand':['Tapered_pedestal','VESA_head'],'post-monitor-24':['Rear_shell','HDMI_bezel'],'usb-install-media':['Type_A_shield','Lanyard_eye']}[slug]
    names=[slug.replace('-','_')+'__'+s for s in picks];audit=json.loads(plug['audit_mesh'](objects=names,eps_area=1e-15,self_intersect=True));summary={'verdict':audit.get('state'),'checked':picks,'totals':audit.get('totals',{}),'reason':audit.get('reason')}
    if audit.get('state')!='pass':print('FAIL_DETAILS',slug,[(o.get('name'),o.get('state'),o.get('normals_state'),o.get('self_intersections'),o.get('reason')) for o in audit.get('objects',[])])
    assert sum(o.type=='EMPTY' and o.get('joint') is not None for o in coll.objects)==(15 if slug.startswith('service-glove-') else 0)
    row={'id':slug,'blender_xyz_bounds_mm':axis_bounds,'editable_objects':len(coll.objects),'glb_nodes':len(g['nodes']),'triangles':tris,'embedded_images':len(g.get('images',[])),'md5':hashlib.md5(raw).hexdigest(),'representative_mesh_audit':summary};report['assets'].append(row);print(slug,tris,summary)
assert all(img.packed_file for img in bpy.data.images if img.source=='FILE' and img.name not in ('Render Result','Viewer Node'))
# Independent round-trip. GLB uses Y up. Blender's reader maps it back to source XYZ for the comparison.
for row,part in zip(report['assets'],parts):
    assert row['representative_mesh_audit']['verdict']=='pass',part['id']
    bpy.ops.wm.read_factory_settings(use_empty=True);bpy.ops.import_scene.gltf(filepath=str(BASE/part['file']),merge_vertices=False,disable_bone_shape=True);bpy.context.view_layer.update();points=[]
    for obj in bpy.context.scene.objects:
        if obj.type=='MESH':points.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
    bounds=[[min(p[k] for p in points)*1000,max(p[k] for p in points)*1000] for k in range(3)]
    err=max(abs(a-b) for pair1,pair2 in zip(row['blender_xyz_bounds_mm'],bounds) for a,b in zip(pair1,pair2));row['roundtrip_bounds_max_error_mm']=round(err,4);assert err<.04,(part['id'],err)
print('GLB_ROUND_TRIP_OK',[(r['id'],r['roundtrip_bounds_max_error_mm']) for r in report['assets']])
(BASE/'quality.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
