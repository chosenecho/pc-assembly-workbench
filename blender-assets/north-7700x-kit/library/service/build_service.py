"""Generate the optional North bench service assets. Run with Blender 4.5 --background --python."""
from pathlib import Path
import json
import math
import bpy
from mathutils import Vector

OUT = Path(__file__).resolve().parent
MM = 0.001
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = "METRIC"
scene.unit_settings.scale_length = 1.0
bpy.context.preferences.filepaths.save_version = 0
(OUT / "parts").mkdir(exist_ok=True)
rows = []
roots = []
group = None
root = None


def material(name, rgb, metal=0.0, rough=0.4):
    mat = bpy.data.materials.new(name)
    color = tuple(((int(rgb[i:i+2], 16)/255 + 0.055)/1.055)**2.4 for i in (0, 2, 4)) + (1,)
    mat.diffuse_color = color
    mat.use_nodes = True
    bsdf = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    return mat


nickel = material("Brushed nickel", "c5cbd0", 0.78, 0.28)
contact = material("Contact brass", "d1a455", 0.7, 0.32)
polym = material("Graphite polymer", "30353a", 0.03, 0.48)
dark = material("Socket recess", "14181b", 0, 0.56)
rubber = material("Charcoal elastomer", "46494a", 0, 0.68)
red = material("Positive lead", "ac3a36", 0, 0.46)
white = material("Pad and silkscreen", "d9dbcb", 0, 0.54)
board = material("Solder mask", "31564a", 0.13, 0.4)


def place(obj, name, loc, mat=None):
    for collection in list(obj.users_collection):
        collection.objects.unlink(obj)
    group.objects.link(obj)
    obj.parent = root
    obj.name = name
    obj.location = Vector(loc) * MM
    if mat is not None:
        obj.data.materials.append(mat)
    return obj


def start(slug, name, use, basis):
    global root, group
    group = bpy.data.collections.new(slug)
    scene.collection.children.link(group)
    group.asset_mark()
    group.asset_data.description = name + " · " + use
    root = bpy.data.objects.new(slug, None)
    group.objects.link(root)
    root.empty_display_size = 0.004
    roots.append(root)
    rows.append(dict(id=slug, name=name, use=use, basis=basis, file="parts/" + slug + ".glb"))


def block(name, pos, size, mat, bevel=0):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = place(bpy.context.object, name, pos, mat)
    for vert in obj.data.vertices:
        vert.co.x *= size[0] * MM
        vert.co.y *= size[1] * MM
        vert.co.z *= size[2] * MM
    if bevel:
        mod = obj.modifiers.new("Moulded edges", "BEVEL")
        mod.width = bevel * MM
        mod.segments = 3
        mod = obj.modifiers.new("Planar normals", "WEIGHTED_NORMAL")
    return obj


def disc(name, pos, radius, height, mat, n=48, axis=(0,0,1), top=None):
    bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=radius*MM, radius2=(radius if top is None else top)*MM, depth=height*MM)
    obj = place(bpy.context.object, name, pos, mat)
    obj.rotation_euler = Vector(axis).to_track_quat("Z", "Y").to_euler()
    for poly in obj.data.polygons:
        poly.use_smooth = len(poly.vertices) == 4 and n >= 16
    return obj


def rail(name, a, b, radius, mat, n=16):
    a, b = Vector(a), Vector(b)
    return disc(name, (a+b)*0.5, radius, (b-a).length, mat, n, b-a)


def wire(name, points, r, mat):
    data = bpy.data.curves.new(name, "CURVE")
    data.dimensions = "3D"
    data.resolution_u = 8
    data.bevel_depth = r*MM
    data.bevel_resolution = 2
    data.use_fill_caps = True
    spline = data.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for point, xyz in zip(spline.bezier_points, points):
        point.co = Vector(xyz) * MM
        point.handle_left_type = point.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, data)
    return place(obj, name, (0,0,0), mat)


def datum(name, pos):
    obj = place(bpy.data.objects.new(name, None), name, pos)
    obj.empty_display_type = "ARROWS"
    obj.empty_display_size = .002
    return obj


def mark(text, loc, size, mat):
    data = bpy.data.curves.new(text, "FONT")
    data.body = text
    data.align_x = "CENTER"
    data.align_y = "CENTER"
    data.size = size*MM
    obj = place(bpy.data.objects.new(text, data), text, loc, mat)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.object.convert(target="MESH")


def finish():
    bpy.ops.object.select_all(action="DESELECT")
    for obj in group.objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = root
    bpy.ops.export_scene.gltf(filepath=str(OUT / rows[-1]["file"]), use_selection=True, export_format="GLB", export_apply=True, export_extras=True)
    root.location = Vector((((len(roots)-1) % 3)*0.15, ((len(roots)-1)//3)*0.13, 0))


start("cr2032_cell", "CR2032 纽扣电池", "辨认正面与电池座压片，作为 CMOS 维护件。", "CR2032 标称直径 20 mm、厚度 3.2 mm。封边与标记按示意制作。")
disc("Crimped positive can", (0,0,1.75), 10, 2.9, nickel, 80)
disc("Insulating gasket", (0,0,.35), 9.35, .4, dark, 80)
disc("Negative cap", (0,0,.20), 8.78, .4, nickel, 80)
mark("+", (0,2.2,3.207), 3.6, rubber)
mark("CR2032", (0,-1.7,3.207), 2.7, rubber)
mark("3V", (0,-4.5,3.207), 1.55, rubber)
datum("ContactNegative", (0,0,0))
finish()


start("cr2032_holder", "CR2032 卧式电池座", "展示卡入电池的一侧与弹片释放位置。", "内腔对应 20 mm 电池，外廓和卡舌是通用训练尺寸。")
disc("Socket floor", (0,0,.7), 11.6, 1.4, polym, 64)
for lo,hi in [(12,155),(195,280),(295,345)]:
    steps = int((hi-lo)/6)+1
    verts = []
    faces = []
    for j in range(steps+1):
        t=math.radians(lo+(hi-lo)*j/steps)
        for r,z in [(10.13,1.1),(11.55,1.1),(11.55,4.25),(10.13,4.25)]:
            verts.append((r*math.cos(t)*MM,r*math.sin(t)*MM,z*MM))
    for j in range(steps):
        for k in range(4):
            q=(k+1)%4
            faces.append((4*j+k,4*(j+1)+k,4*(j+1)+q,4*j+q))
    faces += [(0,1,2,3),tuple(4*steps+k for k in (3,2,1,0))]
    mesh=bpy.data.meshes.new("Retaining rim")
    mesh.from_pydata(verts,[],faces)
    mesh.update()
    place(bpy.data.objects.new("Retaining rim",mesh),"Retaining rim",(0,0,0),polym)
for x in [-2.6,2.6]:
    leaf=block("Negative spring leaf",(x,-.6,1.62),(1.35,10,.28),nickel,.1)
    leaf.rotation_euler.x=math.radians(4)
for y in [-2,2]:
    wire("Positive clasp",[(11.5,y,1),(10.6,y,3.5),(9.0,y,4.4),(8.5,y,4.2)],.34,nickel)
for x in [-12,12]: block("Solder tab",(x,0,.2),(3.5,4,.4),nickel,.12)
datum("CellSeat",(0,0,1.5))
finish()


start("wifi_rp_sma_whip", "Wi-Fi 双频折叠天线", "手拧接头固定在主板后面板，再调节铰链方向。", "通用 RP-SMA 外形与可折叠天线，长度和内部接口按示意制作。")
disc("Swivel nut",(0,0,4.5),4.7,9,polym,12)
disc("Socket",(0,0,.35),3.65,.6,contact)
disc("Connector recess",(0,0,.24),2.7,.10,dark)
disc("Center contact",(0,0,.18),.42,.22,contact)
for i in range(3): disc("Grip band",(0,0,2.0+i*2.2),4.88,.55,rubber,32)
block("Hinge fork",(0,0,11),(6.6,6.4,7),polym,.9)
rail("Swivel pin",(-3.4,0,13),(3.4,0,13),1.75,nickel,24)
rail("Hinge arm",(0,0,13),(0,3.8,21),2.65,rubber)
axis=Vector((0,.16,.987)).normalized()
origin=Vector((0,3.8,21))
disc("Tapered antenna radome",origin+axis*39,4.1,78,polym,36,axis,2.85)
disc("End seal",origin+axis*78.2,2.83,.6,rubber,36,axis)
datum("ThreadAxis",(0,0,0))
finish()


start("post_piezo_speaker", "主板 POST 蜂鸣器", "接到前面板蜂鸣器针脚，用于开机自检提示。", "通用四位 2.54 mm 外壳与两线蜂鸣器，线长为自然弯曲的展示姿态。")
block("Four-position plug",(-22,0,4),(10.3,3.1,8),polym,.35)
for i in range(4):
    block("Header aperture",(-22+(i-1.5)*2.54,0,.12),(1.35,1.35,.24),dark,.1)
for j,col in enumerate((red,dark)):
    wire("Speaker lead",[(-22+(j-.5)*7.62,0,7.8),(-16+j*3,0,11),(-5,j*2,5),(8,-2+j*2,2),(15,-2+j*4,3.8)],.62,col)
disc("Piezo housing",(20,0,4.3),6.1,8.4,polym)
disc("Top lip",(20,0,8.6),6.25,.7,rubber)
disc("Sound aperture",(20,0,8.97),2,.12,dark)
mark("+",(23.8,0,8.98),1.6,white)
datum("HeaderFace",(-22,0,0))
finish()


start("pwm_distribution_hub", "四路 PWM 风扇集线板", "辨认主输入、转速反馈口与其余三个风扇分支。", "2.54 mm 针距，通用四路板布局；板长与固定孔按训练需求建模。")
block("FR4 board",(0,0,1),(50,23,1.6),board,1.4)
def header(label, x, y):
    block(label+" base",(x,y,2.85),(11.3,4.4,2),polym,.3)
    block(label+" key rail",(x,y+1.95,5.4),(7.4,.9,5.1),polym,.2)
    for i in range(4):
        block(label+" contact",(x+(i-1.5)*2.54,y,5.5),(.66,.66,5.1),nickel,.06)
    datum(label+" Mate",(x,y,7.8))
for i,x in enumerate((-17,-5.7,5.7,17)):
    header("FAN"+str(i+1),x,4.2)
    mark("F"+str(i+1),(x,-.4,1.82),1.8,white)
header("PWM IN",-9,-6.3)
mark("PWM  IN",(6,-6.4,1.82),2.4,white)
for x in [-21,21]:
    disc("Mounting ring",(x,-6,1.84),2.4,.15,nickel)
    disc("Mounting bore",(x,-6,1.94),1.42,.12,dark)
finish()


start("cable_tie_anchor", "背胶扎带固定座", "将扎带穿过抬高的桥孔，在机箱背侧固定一束线。", "常见 20 mm 方形固定座示意，胶层及拱桥可辨。")
block("Release paper",(0,0,.21),(20.4,20.4,.42),white,.65)
block("Foam adhesive",(0,0,.70),(19.8,19.8,.6),rubber,.5)
block("Base",(0,0,1.6),(20,20,1.3),polym,1.1)
for x in [-6.4,6.4]:
    block("Bridge foot",(x,0,3.4),(2.6,7.2,3.1),polym,.5)
block("Strap bridge",(0,0,5.3),(15.4,7.2,1.6),polym,.65)
datum("StrapPassage",(0,0,3.4))
finish()


bpy.ops.object.select_all(action="DESELECT")
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"service.blend"), compress=True)
(OUT/"manifest.json").write_text(json.dumps({"assets":rows},ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
print("Service pack:",len(rows),"assets")
