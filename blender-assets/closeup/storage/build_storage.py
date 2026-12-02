"""Build workbench DDR5 and M.2 meshes in their existing Godot mating frames.

Run in Blender 4.5, after print_markings.py. Coordinates below are in Godot
millimetres (+Y up); conversion to Blender/right-handed glTF happens once.
Use the adjacent bake.gd in Godot to produce embedded, import-free scenes.
"""
from pathlib import Path
from math import cos, sin, pi
import bpy
import bmesh

HERE = Path(__file__).resolve().parent
MATERIALS = {}


def point(x, y, z):
    return x / 1000, -z / 1000, y / 1000


def material(name, rgb, metallic=0, roughness=.46, ink=None, mask=False):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bs = m.node_tree.nodes.get('Principled BSDF')
    linear = [((v / 255 + .055) / 1.055) ** 2.4 if v > 10 else v / 3294.6 for v in rgb]
    m.diffuse_color = (*linear, 1)
    bs.inputs['Base Color'].default_value = (*linear, 1)
    bs.inputs['Metallic'].default_value = metallic
    bs.inputs['Roughness'].default_value = roughness
    if ink:
        tex = m.node_tree.nodes.new('ShaderNodeTexImage')
        tex.image = bpy.data.images.load(str(HERE / ink), check_existing=True)
        tex.image.pack()
        m.node_tree.links.new(tex.outputs['Color'], bs.inputs['Base Color'])
        if mask:
            m.node_tree.links.new(tex.outputs['Alpha'], bs.inputs['Alpha'])
            m.surface_render_method = 'DITHERED'
    MATERIALS[name] = m
    return name


class Body:
    def __init__(self, name, finish, bevel=0):
        self.name = name
        self.finish = finish
        self.vertices = []
        self.faces = []
        self.bevel = bevel

    def prism(self, low, high):
        """Two matching polygon loops; Blender recalculates manifold normals."""
        start = len(self.vertices)
        n = len(low)
        self.vertices.extend(point(*v) for v in low + high)
        self.faces.extend([tuple(range(start + n - 1, start - 1, -1)), tuple(range(start + n, start + 2*n))])
        for j in range(n):
            k = (j+1) % n
            self.faces.append((start+j, start+k, start+n+k, start+n+j))

    def elevation(self, yz, x0, x1):
        # Front elevation is expressed as length (Z) and height (Y).
        self.prism([(x0, y, z) for z, y in yz], [(x1, y, z) for z, y in yz])

    def plan(self, xz, y0, y1):
        self.prism([(x, y0, z) for x, z in xz], [(x, y1, z) for x, z in xz])

    def box(self, x, y, z, dx, dy, dz):
        self.plan([(x+sx*dx/2, z+sz*dz/2) for sx, sz in [(-1,-1), (1,-1), (1,1), (-1,1)]], y-dy/2, y+dy/2)

    def finish_part(self):
        mesh = bpy.data.meshes.new(self.name)
        mesh.from_pydata(self.vertices, [], self.faces)
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        if self.bevel:
            # Chamfer the outside silhouette. Do not bevel tooling lines on one plane.
            edges = [e for e in bm.edges if e.calc_face_angle(0) > .31]
            bmesh.ops.bevel(bm, geom=edges, offset=self.bevel/1000, segments=2, affect='EDGES', clamp_overlap=True)
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(MATERIALS[self.finish])
        if self.finish == 'Anodised graphite':
            uv = mesh.uv_layers.new()
            for loop in mesh.loops:
                v = mesh.vertices[loop.vertex_index].co
                uv.data[loop.index].uv = (-v.y / .035, v.z / .019)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def decal(name, finish, corners):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([point(*p) for p in corners], [], [(0,1,2,3)])
    mesh.materials.append(MATERIALS[finish])
    uv = mesh.uv_layers.new()
    for loop, coord in zip(uv.data, [(0,0), (1,0), (1,1), (0,1)]):
        loop.uv = coord
    bpy.context.collection.objects.link(bpy.data.objects.new(name, mesh))


def dimm():
    # 133 × 34.9 × 8 mm in the workbench. The key pillar is at Z = +8 mm.
    pcb = Body('Keyed module PCB', 'Solder mask')
    pcb.elevation([(-65.9,-17.45), (6.8,-17.45), (6.8,-14.25), (9.2,-14.25), (9.2,-17.45),
                   (65.9,-17.45), (66.5,-16.75), (66.5,-11.8), (65.3,-11.2), (65.3,-9.2),
                   (66.5,-8.8), (66.5,10.5), (-66.5,10.5), (-66.5,-8.8), (-65.3,-9.2),
                   (-65.3,-11.2), (-66.5,-11.8), (-66.5,-16.75)], -.65, .65)
    pcb.finish_part()
    pads = Body('288 plated fingers', 'Hard gold')
    for side in [-1,1]:
        for z0,z1,count in [(-64.1,5.55,80), (10.5,64.1,64)]:
            for i in range(count):
                z = z0 + (z1-z0)*i/(count-1)
                pads.elevation([(z-.30,-17.27),(z+.30,-17.27),(z+.30,-14.10),(z+.16,-13.92),(z-.30,-13.92)], side*.65, side*.70)
    pads.finish_part()
    face = Body('Stamped aluminium shells', 'Anodised graphite', .17)
    wings = Body('Embossed stepped shoulders', 'Gunmetal satin', .17)
    lip = Body('Machined bright edges', 'Edge aluminium', .05)
    comb = Body('Ventilated fin crown', 'Gunmetal satin', .17)
    base = [(-65,-10.5), (-56,-11.4), (-24,-11.4), (-21,-10.7), (50,-10.7),(55,-11.4),
            (65,-10.5),(65,5.9),(57.5,12.6),(22,12.6),(18.6,10.9),(-22,10.9),(-26,12.6),(-56,12.6),(-65,5.9)]
    for side in [-1,1]:
        face.elevation(base, side*1.45, side*3.04)
        # Individual stepped end caps, a recessed central printed face and machined accent lips.
        for mirror in [-1,1]:
            def flare(shape):
                return [(z*mirror, y) for z,y in shape]
            wings.elevation(flare([(34,-9.4),(61,-9.4),(64,-7.4),(64,5.8),(57.3,11.8),(46.2,11.8),(54,3.5),(43,3.5)]),side*2.93,side*3.97)
            wings.elevation(flare([(29,-9.2),(32.2,-9.2),(41.2,4.5),(49.4,4.5),(43.4,11.75),(39.3,11.75),(44.5,6.7),(39.1,6.7)]),side*3.0,side*3.63)
            lip.elevation(flare([(44,3.65),(54.1,3.65),(57.8,7.7),(55.0,5.1),(45.1,5.1)]),side*3.96,side*3.99)
        # Slot gaps between individual machined top teeth remain transparent at oblique angles.
        for i in range(20):
            z=-57+i*5.85
            top=17.45 if (i<6 or i>13) else 16.1
            comb.elevation([(z,11.2),(z+3.8,11.2),(z+3.8,top-.45),(z+3.0,top),(z+.7,top),(z,top-.7)],side*.89,side*2.88)
        # UV text stays upright on both faces.
        x=side*3.07
        if side > 0:
            decal('Screen printed module markings', 'Screen ink',[(x,-7.7,32),(x,-7.7,-32),(x,8.3,-32),(x,8.3,32)])
        else:
            decal('Printed module rating', 'Product label',[(x,-6.0,-26),(x,-6.0,26),(x,5.6,26),(x,5.6,-26)])
    for piece in (face,wings,lip,comb):
        piece.finish_part()


def ssd():
    # 80 × 22 mm. Keep insertion tip at -X, the M-key at -Z and the half-hole at +X.
    pcb = Body('M-key 2280 laminate', 'SSD laminate')
    arc = [(40-3*cos(-pi/2 + i*pi/24), 3*sin(-pi/2+i*pi/24)) for i in range(25)]
    pcb.plan([(-40,-10.5),(-39.5,-11),(39.45,-11),(40,-10.45)] + arc + [(40,10.45),(39.45,11),(-39.5,11),(-40,10.5),(-40,-4.1),(-36.5,-4.1),(-36.5,-5.9),(-40,-5.9)],-1.15,-.35)
    pcb.finish_part()
    plates=Body('Plated contacts and ground lands','Hard gold')
    for y in [-1.16,-.34]:
        for za,zb,n in [(-10.1,-6.4,8),(-3.6,10.1,26)]:
            for i in range(n):
                z=za+(zb-za)*i/(n-1)
                plates.plan([(-39.8,z-.16),(-36.65,z-.16),(-36.45,z),(-36.65,z+.16),(-39.8,z+.16)], y, y+.012)
        inner=[(40-3.03*cos(-pi/2+i*pi/24),3.03*sin(-pi/2+i*pi/24)) for i in range(25)]
        outer=[(40-4.3*cos(-pi/2+i*pi/24),4.3*sin(-pi/2+i*pi/24)) for i in range(24,-1,-1)]
        plates.plan(inner+outer,y,y+.012)
    for row in range(2):
        for i in range(8):
            x,z=20+i*2.0, (-8.1 if row==0 else 8.1)
            plates.plan([(x+.4*cos(j*pi/6),z+.4*sin(j*pi/6)) for j in range(12)],-.349,-.31)
    plates.finish_part()
    chips=Body('Controller DRAM and NAND packages','Molded package', .13)
    for x,z,dx,dz in [(-25,0,12.5,12.5),(-11,1.4,9.0,11),(4,.3,13,15.8),(21,.3,13,15.8)]:
        chips.box(x,.22,z,dx,1.14,dz)
    chips.finish_part()
    ends=Body('SMD solder fillets','Solder tin')
    ceramic=Body('Passive packages','Ceramic dielectric')
    for i in range(19):
        x=-32+(i//2)*2.85
        z=6.9+i%2*1.55
        ends.box(x,-.12,z,1.32,.38,.62)
        ceramic.box(x,-.08,z,.76,.43,.64)
    for i in range(9):
        x=-33.1+(i%3)*1.63
        z=-4.4+(i//3)*1.96
        ends.box(x,-.12,z,1.18,.38,.6)
        ceramic.box(x,-.07,z,.7,.43,.61)
    ends.finish_part()
    ceramic.finish_part()
    label=Body('Heat spreading foil laminate','Foil edge', .045)
    label.plan([(-31.3,-8.7),(31.5,-8.7),(32.0,-8.15),(32,8.05),(31.45,8.6),(-31.25,8.6),(-31.8,8.05),(-31.8,-8.1)],.80,.99)
    label.finish_part()
    decal('Manufacturers drive label','Printed drive label',[(-31.22,1.0,8.00),(31.45,1.0,8.00),(31.45,1.0,-8.1),(-31.22,1.0,-8.1)])
    traces=Body('Masked underside differential pairs','Etched mask')
    for i in range(15):
        z=-8.85+i*.68
        bend=-26.8+i*.8
        a,b,c,d=(-36.30,z),(bend,z),(bend+3.2,z+2.7),(17.0+i*.66,z+2.7)
        for (x1,z1),(x2,z2) in [(a,b),(b,c),(c,d)]:
            traces.plan([(x1,z1-.07),(x2,z2-.07),(x2,z2+.07),(x1,z1+.07)],-1.155,-1.15)
    traces.finish_part()


def build(name, model):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATERIALS.clear()
    material('Solder mask',(43,53,50),.2,.45)
    material('Hard gold',(215,168,81),.56,.32)
    material('Anodised graphite',(54,60,66),.42,.49,'anodised_finish.png')
    material('Product label',(198,201,196),.03,.65,'dimm_spec.png')
    material('Gunmetal satin',(80,87,94),.57,.37)
    material('Edge aluminium',(153,160,161),.68,.31)
    material('Screen ink',(210,210,210),.16,.48,'dimm_mark.png',True)
    material('SSD laminate',(44,49,47),.2,.47)
    material('Etched mask',(71,80,70),.37,.40)
    material('Molded package',(37,39,43),.08,.62)
    material('Solder tin',(160,165,166),.60,.35)
    material('Ceramic dielectric',(152,124,92),.10,.47)
    material('Foil edge',(100,92,79),.60,.45)
    material('Printed drive label',(52,52,52),.10,.42,'ssd_label.png')
    model()
    bpy.context.scene.unit_settings.system='METRIC'
    bpy.context.preferences.filepaths.save_version = 0
    # SCN is the shipping asset. Keep semantic groups editable in the GLB.
    bpy.ops.export_scene.gltf(filepath=str(HERE/(name+'.glb')),export_format='GLB',export_apply=True,export_animations=False,export_yup=True)
    print(f'{name}: {len(bpy.context.scene.objects)} component groups')


build('fury_ddr5',dimm)
build('990_pro',ssd)
