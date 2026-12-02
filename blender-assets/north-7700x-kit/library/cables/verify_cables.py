"""Validate scene groups and round-trip all GLBs. Pass -- preview to render six macro/route panels."""
from pathlib import Path
import sys,json,hashlib,struct,math,os,tempfile
import bpy
from mathutils import Vector
BASE=Path(__file__).resolve().parent
manifest=json.loads((BASE/'manifest.json').read_text(encoding='utf8'))['assets']
def bounds(objects):
    bpy.context.view_layer.update(); dep=bpy.context.evaluated_depsgraph_get(); pts=[]
    for ob in objects:
        if ob.type!='MESH': continue
        ev=ob.evaluated_get(dep); pts.extend([ob.matrix_world@v.co for v in ev.data.vertices])
    assert pts; return pts
def extrema(pts): return [(min(p[i] for p in pts),max(p[i] for p in pts)) for i in range(3)]
def reopen(): bpy.ops.wm.open_mainfile(filepath=str(BASE/'north-cables.blend'))
def check():
    reopen(); sc=bpy.context.scene; assert sc.unit_settings.scale_length==1 and len(sc.collection.children)==len(manifest)
    scene_data={}
    for row in manifest:
        k=row['id']; col=bpy.data.collections[k]; root=bpy.data.objects[k]; assert root in list(col.objects) and root.type=='EMPTY'
        mm=extrema([p-root.location for p in bounds(col.objects)]); ends=[o.name for o in col.objects if o.name.startswith('MATE_')]
        assert len(ends)>=(2 if k.startswith('cable') else 1) and all(ob.parent for ob in col.objects if ob!=root)
        scene_data[k]=(mm,ends)
    result=[]
    for row in manifest:
        path=BASE/row['file']; k=row['id']; data=path.read_bytes(); magic,version,length,jlen,jtag=struct.unpack_from('<4s4I',data)
        assert magic==b'glTF' and version==2 and length==len(data) and jtag==0x4e4f534a
        doc=json.loads(data[20:20+jlen]); root_indices=doc['scenes'][doc.get('scene',0)]['nodes']; assert len(root_indices)==1 and doc['nodes'][root_indices[0]]['name']==k
        tris=sum(doc['accessors'][p['indices']]['count']//3 for m in doc['meshes'] for p in m['primitives']); assert 10<tris<55000
        assert all('uri' not in b for b in doc['buffers']) and all('uri' not in i for i in doc.get('images',[]))
        bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=str(path)); objs=list(bpy.context.scene.objects)
        shape=extrema(bounds(objs)); expected,ends=scene_data[k]
        assert all(abs(shape[i][j]-expected[i][j])<.000004 for i in range(3) for j in range(2)),(k,shape,expected)
        assert abs(shape[2][0])<.000005 and all(abs(sum(shape[i]))<.000008 for i in (0,1)),(k,shape)
        assert all(bpy.data.objects.get(n) for n in ends) and doc['materials']
        names=[node.get('name','') for node in doc['nodes']]
        if k in ('cable-eps-4-plus-4','cable-pcie-6-plus-2'): assert len([n for n in names if n.startswith('SEGMENT_')])==2
        if k=='cable-pwm-y-splitter': assert 'SPLICE_PWM_Y' in names
        result.append(dict(id=k,triangles=tris,mating_frames=len(ends),mesh_nodes=sum('mesh' in n for n in doc['nodes']),bounds_mm=[round((r-l)*1000,2) for l,r in shape],bytes=len(data),md5=hashlib.md5(data).hexdigest()))
    source=BASE/'north-cables.blend'; receipt={'scene':source.name,'scene_md5':hashlib.md5(source.read_bytes()).hexdigest(),'meters_per_BU':1,'glTF_up':'Y','round_trip':'Reopened master and imported each GLB in a fresh Blender scene. Grounding, center, bounds, mating nodes, embedded buffers, indexed triangles checked.','assets':result}
    external=BASE/'.validator-stage/report.json'
    if external.is_file():
        rows=json.loads(external.read_text()); keyed={r['id']:r for r in rows}
        for asset in result:
            r=keyed[asset['id']]; assert r['md5']==asset['md5'] and r['errors']==r['warnings']==0
        receipt['khronos_validator']={'version':'2.0.0-dev.3.10','assets':len(rows),'errors':sum(r['errors'] for r in rows),'warnings':sum(r['warnings'] for r in rows)}
    (BASE/'verification.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n',encoding='utf8')
    print('VERIFIED',len(result),'triangles',sum(r['triangles'] for r in result),'max',max(r['triangles'] for r in result),'MB',sum(r['bytes'] for r in result)/1000000,'frames',sum(r['mating_frames'] for r in result))
def preview():
    reopen(); sc=bpy.context.scene; sc.render.engine='BLENDER_WORKBENCH'; sc.render.film_transparent=True
    sc.display.shading.light='STUDIO'; sc.display.shading.color_type='MATERIAL'; sc.display.shading.show_shadows=True; sc.display.shading.show_cavity=True; sc.display.shading.cavity_type='WORLD'; sc.display.shading.cavity_ridge_factor=1.15; sc.display.shading.cavity_valley_factor=1.0; sc.display.shading.show_specular_highlight=True
    sc.view_settings.view_transform='Standard'; sc.display.render_aa='16'; sc.render.resolution_percentage=100; sc.render.resolution_x=600; sc.render.resolution_y=400
    camd=bpy.data.cameras.new('Check camera'); cam=bpy.data.objects.new('Check camera',camd); sc.collection.objects.link(cam); sc.camera=cam; camd.type='ORTHO'; camd.clip_start=.0001; camd.clip_end=10
    sets=[('cable-atx-24-modular',None,(.63,-.67,1.13)),('cable-atx-24-modular','MATE_ATX24',(.44,-1,.50)),('cable-gpu-12-plus-4','MATE_GPU16',(.5,-1,.47)),('cable-sata-data-latched','MATE_SATA_HOST',(.45,-1,.49)),('cable-front-usb3-dual-a','MATE_USB3_19',(.43,-1,.50)),('cable-iec-c13-cn-type-i','MATE_TYPE_I_CN',(.62,-1,.51))]
    render_dir=Path(os.environ.get('CABLE_PREVIEW_DIR',str(BASE)))
    for idx,(slug,frame,angle) in enumerate(sets):
        col=bpy.data.collections[slug]; objects=list(col.objects) if frame is None else list(bpy.data.objects[frame].children_recursive); keep=set(objects)
        for ob in sc.objects:
            if ob.type=='MESH': ob.hide_render=ob not in keep
        pts=bounds(objects); d=Vector(angle).normalized(); rot=(-d).to_track_quat('-Z','Y'); xx=rot@Vector((1,0,0)); yy=rot@Vector((0,1,0)); zz=d
        axes=[xx,yy,zz]; limits=[(min(p.dot(ax) for p in pts),max(p.dot(ax) for p in pts)) for ax in axes]
        target=sum((ax*((lo+hi)/2) for ax,(lo,hi) in zip(axes,limits)),Vector((0,0,0))); cam.rotation_euler=rot.to_euler(); cam.location=target+d*.85
        camd.ortho_scale=max(limits[0][1]-limits[0][0],(limits[1][1]-limits[1][0])*1.5)*1.13; sc.render.filepath=str(render_dir/('panel-%d.png'%idx)); bpy.ops.render.render(write_still=True)
if __name__=='__main__':
    if 'preview' in sys.argv: preview()
    else: check()
