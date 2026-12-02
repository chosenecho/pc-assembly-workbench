import sys,tempfile,subprocess,shutil,os,json,struct
from pathlib import Path
base=Path(__file__).resolve().parent
exe=Path(sys.argv[1])
# The copy also tests rebuilding next to the two portable images without optional plug-ins.
with tempfile.TemporaryDirectory(prefix='portable-test-',dir=base) as folder:
    out=Path(folder);shutil.copyfile(base/'build.py',out/'build.py');shutil.copyfile(base/'service_glove.py',out/'service_glove.py');shutil.copyfile(base/'glove_textile.py',out/'glove_textile.py');shutil.copyfile(base/'lettering.py',out/'lettering.py');shutil.copytree(base/'textures',out/'textures')
    env=dict(os.environ,DSH_BLENDER_CORE=str(out/'no-plugin'));subprocess.run([str(exe),'-b','--factory-startup','--threads','2','--python-exit-code','1','--python',str(out/'build.py')],env=env,check=True,stdout=subprocess.DEVNULL)
    assets=json.loads((out/'manifest.json').read_text('utf-8'))['assets'];assert len(assets)==8;assert (out/'post-bench.blend').stat().st_size>10000
    for part in assets:
        raw=(out/part['file']).read_bytes();doc=json.loads(raw[20:20+struct.unpack_from('<I',raw,12)[0]]);assert len(doc['meshes'])>0;assert all('uri' not in item for item in doc.get('images',[]))
    print('PORTABLE_REBUILD_OK',len(assets),'assets including stock Blender cable fallback')
