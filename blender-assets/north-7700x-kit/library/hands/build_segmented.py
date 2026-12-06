"""Build two skinned C operator hands on the service-glove rig, in metres.

Run in Blender with -- --output-dir PATH. Preview renders can be written to
--preview-dir PATH, which alone leaves the asset library untouched.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from service_glove import BASE, make_rig, studio_view

MM = 0.001
WRIST = {"Wrist": 1.0}
MATERIAL_SPECS = (
    ("Mist | satin composite", "CBDDD9", 0.58),
    ("Graphite | flexible core", "263744", 0.78),
    ("Teal | contact elastomer", "488889", 0.72),
    ("Amber | wrist inlay", "E59C55", 0.56),
)
SHELL, CORE, PAD, AMBER = range(len(MATERIAL_SPECS))
ANGLES = [math.tau * i / 32 for i in range(32)]
DORSAL = Vector((0, 0, 1))


def materials():
    result = []
    for name, hex_rgb, roughness in MATERIAL_SPECS:
        channels = [int(hex_rgb[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        color = tuple((c + 0.055) ** 2.4 / 1.055 ** 2.4 if c > 0.04045 else c / 12.92 for c in channels)
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.diffuse_color = (*color, 1)
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = mat.diffuse_color
        bsdf.inputs["Roughness"].default_value = roughness
        result.append(mat)
    return result


def cross_section(angle, width, dorsal, palmar, exponent):
    cosine, sine = math.cos(angle), math.sin(angle)
    return (
        width * math.copysign(abs(cosine) ** exponent, cosine),
        (dorsal if sine >= 0 else palmar) * math.copysign(abs(sine) ** exponent, sine),
    )


def palm_ring(x, y, z, width, dorsal, palmar, exponent=0.76):
    return [Vector((x + u, y, z + v)) for u, v in (
        cross_section(angle, width, dorsal, palmar, exponent) for angle in ANGLES
    )]


class HandMesh:
    def __init__(self):
        self.vertices = []
        self.weights = []
        self.faces = []
        self.surfaces = []
        self.smooth = []

    def face(self, vertices, material, smooth=True):
        self.faces.append(vertices)
        self.surfaces.append(material)
        self.smooth.append(smooth)

    def loft(self, rings, weights, strip_materials, *, closed=False):
        start = len(self.vertices)
        count = len(rings[0])
        bases = [start + i * count for i in range(len(rings))]
        for ring, influences in zip(rings, weights, strict=True):
            self.vertices.extend(ring)
            self.weights.extend([influences] * count)
        ends = bases[1:] + (bases[:1] if closed else [])
        for (a, b), material in zip(zip(bases, ends), strip_materials, strict=True):
            for i in range(count):
                j = (i + 1) % count
                self.face((a+i, b+i, b+j, a+j), material)
        if not closed:
            self.face(tuple(bases[0] + i for i in range(count)), strip_materials[0], False)
            self.face(tuple(bases[-1] + i for i in reversed(range(count))), strip_materials[-1], False)

    def create(self, side, collection, rig, palette):
        sign = 1 if side == "R" else -1
        name = f"C {side} | Shell, joints and contact pads"
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(
            [(x * sign * MM, y * MM, z * MM) for x, y, z in self.vertices], [],
            self.faces if sign == 1 else [face[::-1] for face in self.faces],
        )
        for mat in palette:
            mesh.materials.append(mat)
        for face, material, smooth in zip(mesh.polygons, self.surfaces, self.smooth, strict=True):
            face.material_index = material
            face.use_smooth = smooth
        mesh.update()
        body = bpy.data.objects.new(name, mesh)
        collection.objects.link(body)
        body.parent = rig
        groups = {bone.name: body.vertex_groups.new(name=bone.name) for bone in rig.data.bones}
        for index, influences in enumerate(self.weights):
            for name, weight in influences.items():
                if weight > 0:
                    groups[name].add([index], weight, "REPLACE")
        skin = body.modifiers.new("Service hand skeleton", "ARMATURE")
        skin.object = rig
        return body


class DigitAxis:
    def __init__(self, start, end):
        self.start = start
        self.delta = end - start
        self.length = self.delta.length
        self.forward = self.delta.normalized()
        self.across = self.forward.cross(DORSAL).normalized()
        self.dorsal = self.across.cross(self.forward)

    def ring(self, distance, width, dorsal, palmar, *, relief=0, center=0, exponent=0.73):
        origin = self.start + self.forward * distance + self.dorsal * center
        return [origin + self.across * u + self.dorsal * v
                + self.forward * (relief * max(0, -math.sin(angle)))
                for angle, (u, v) in zip(ANGLES, (
                    cross_section(angle, width, dorsal, palmar, exponent) for angle in ANGLES
                ))]


def chassis(mesh):
    sections = [
        (0,-17,0,24.7,14.1,14.1), (0,-10,0,25.2,14.0,13.6),
        (0,0,0,25.7,12.6,12.0), (0,12,0,28.0,11.7,11.8),
        (1,24,0,31,11.8,12.4), (1,38,0,35.3,12.3,12.6),
        (1,50,-.1,36.9,12.7,11.9), (1,62,-.1,37.0,12.1,10.6),
        (1,72,-.2,36.7,10.4,8.9), (0,77,-.1,33.5,8.1,7.0),
        (-3,81,.2,26,6.3,5.3), (-6,84,.1,17,3.8,3.7),
        (-8,86,0,9,1.7,2.0),
    ]
    rings = [palm_ring(*section) for section in sections]
    # Scoop the thumb edge under the swivel while keeping the ulnar edge full.
    thumb_scoop = {24: .025, 38: .10, 50: .13, 62: .03}
    for section, ring in zip(sections, rings, strict=True):
        center_x, y = section[:2]
        for vertex in ring:
            vertex.x += max(0, center_x - vertex.x) * thumb_scoop.get(y, 0)
    mesh.loft(rings, [WRIST] * len(rings), [CORE] * (len(rings) - 1))
    return BVHTree.FromPolygons(mesh.vertices, mesh.faces)


def rounded_outline(corners, rounding):
    points = [Vector(pt) for pt in corners]
    outline = []
    for i, corner in enumerate(points):
        entry = corner.lerp(points[i - 1], rounding)
        exit = corner.lerp(points[(i + 1) % len(points)], rounding)
        for t in (0, .2, .4, .6, .8, 1):
            outline.append(entry.lerp(corner, t).lerp(corner.lerp(exit, t), t))
    return outline


def palm_panel(mesh, surface, corners, direction, material, layers, rounding):
    outline = rounded_outline(corners, rounding)
    if direction < 0:
        outline.reverse()
    center = sum(outline, Vector((0, 0))) / len(outline)
    base = len(mesh.vertices)
    count = len(outline)
    for scale, height in layers:
        for point in outline:
            x, y = center.lerp(point, scale)
            hit, _, _, _ = surface.ray_cast(Vector((x, y, direction * 38)), -direction * DORSAL)
            if hit is None:
                raise ValueError(f"Palm panel misses chassis at {(x, y)} mm")
            mesh.vertices.append(hit + DORSAL * (direction * height))
            mesh.weights.append(WRIST)
    for ring in range(len(layers) - 1):
        inside = base + ring * count
        outside = inside + count
        for i in range(count):
            j = (i + 1) % count
            mesh.face((inside+i, outside+i, outside+j, inside+j), material)
    for ring, sign in ((0, 1), (len(layers) - 1, -1)):
        x, y = center
        hit, _, _, _ = surface.ray_cast(Vector((x, y, direction * 38)), -direction * DORSAL)
        vertex = len(mesh.vertices)
        mesh.vertices.append(hit + DORSAL * (direction * layers[ring][1]))
        mesh.weights.append(WRIST)
        start = base + ring * count
        for i in range(count):
            j = (i + sign) % count
            mesh.face((vertex, start+i, start+j), material, sign == 1)


def wrist_cuff(mesh):
    # A continuous socket wraps the forearm's 25.5 × 15 mm half section.
    # The amber material follows the curved wall without an exposed step.
    outer = [(-24.6,26.5,16.1),(-24.2,27.2,16.7),(-23.5,27.5,16.9),
             (-19.0,27.6,16.9),(-16.4,27.6,16.8),(-9,27.5,16.4),
             (-4,27.2,15.7),(-1.4,26.7,14.7),(0,25.9,13.8),(0.7,24.8,12.8)]
    inner = [(-5.5,24.6,13.5),(-17.5,25.5,14.9),(-23.9,25.85,15.3),(-24.6,26.03,15.53)]
    rings = [palm_ring(0,y,0,w,h,h,1) for y,w,h in outer + inner]
    surfaces = [CORE] * len(rings)
    surfaces[3] = AMBER
    mesh.loft(rings, [WRIST] * len(rings), surfaces, closed=True)


def finger_bridge(mesh, before, after, incoming, outgoing, radius, root=False, swivel=False):
    span = 6.4 if root else 4.2
    station = [(-span,0.66,0),(-2.0,0.74,.18),(-0.85,0.69,.38),
               (0.15,0.77,.55),(1.1,0.70,.68),(2.3,0.74,.83),(4.5,0.65,1)]
    if root:
        extension = 3.0 if swivel else 0.0
        station.extend([(6.5,0.72,1), (8.1+extension,0.68,1), (10.6+extension,0.59,1)])
    rings = [(before if y < 0 else after).ring(
        (before.length if y < 0 and not root else 0) + y, radius * width,
        radius * width * .79, radius * width * .81, exponent=.88,
    ) for y,width,_ in station]
    weights = [{incoming: 1 - weight, outgoing: weight} for _,_,weight in station]
    mesh.loft(rings, weights, [CORE] * (len(rings) - 1))


def finger_shell(mesh, axis, bone, width, segment, thumb):
    length = axis.length
    rigid = {bone: 1.0}
    if segment == 2:
        rows = [
            (1.35,.81,1.6),(1.95,.94,1.45),(2.8,1.0,1.25),
            (.65*length,.96,-.28*length),(.79*length,.92,-.12*length),
            (length-1.8,.73,0),(length-.35,.48,0),(length+.1,.23,0),(length+.25,.08,0),
        ]
        strips = [SHELL] * 3 + [PAD] * 5
    else:
        start = 1.35
        if segment == 0:
            start = 9.5 if thumb else 6.5
        rows = [
            (start,.82,1.55),(start+.62,.94,1.32),(start+1.35,1,1.10),
            (length*.5,.99,0),(length-2.35,.94,-1.15),
            (length-1.62,.88,-1.40),(length-1.05,.77,-1.55),
        ]
        strips = [SHELL] * 6
        if thumb and segment == 0:
            strips = [CORE, CORE, CORE, SHELL, SHELL, SHELL]
    rings = [axis.ring(y, width*scale, width*scale*.78, width*scale*.81,
                       relief=relief, center=.45) for y,scale,relief in rows]
    mesh.loft(rings, [rigid] * len(rings), strips)


def build_geometry(paths, bones):
    mesh = HandMesh()
    palm = chassis(mesh)
    palm_panel(mesh, palm,
               [(-21,11),(18,11),(31,25),(34,64),(27,75),(-19,78),(-30,70),(-30,47),(-25,29)],
               1, SHELL, [(.33,2.55),(.69,2.48),(.91,2.17),(.97,1.61),(1,.74),(.99,.16),(.96,-.46)], .34)
    palm_panel(mesh, palm,
               [(-17,22),(-10,23),(-7,30),(-10,42),(-18,57),(-26,53),(-25,40)],
               -1, PAD, [(.45,.95),(.84,.94),(.96,.68),(1,.16),(.96,-.45)], .39)
    palm_panel(mesh, palm,
               [(10,22),(19,20),(27,25),(32,44),(32,64),(26,71),(18,69),(17,52),(12,37)],
               -1, PAD, [(.45,.96),(.85,.94),(.96,.67),(1,.16),(.95,-.45)], .36)
    wrist_cuff(mesh)
    widths = [(8.2,7.3,6.7),(8.55,7.7,7.0),(8.0,7.35,6.55),
              (6.6,5.9,5.45),(10.2,9.25,8.25)]
    for i, (path, chain, sizes) in enumerate(zip(paths, bones, widths, strict=True)):
        points = list(map(Vector, path))
        axes = [DigitAxis(a,b) for a,b in zip(points,points[1:])]
        for j, (axis, bone, width) in enumerate(zip(axes, chain, sizes, strict=True)):
            finger_bridge(mesh, axes[j-1] if j else axis, axis,
                          chain[j-1] if j else "Wrist", bone,
                          (sizes[j-1] + width) / 2 if j else width * 1.05,
                          root=j == 0, swivel=i == 4 and j == 0)
            finger_shell(mesh, axis, bone, width, j, i == 4)
    return mesh


def export_hand(collection, path):
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    for obj in collection.objects:
        obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True,
                              export_yup=True, export_extras=True, export_animations=False,
                              export_skins=True, export_cameras=False, export_lights=False)


def preview(scene, left, right, directory):
    directory.mkdir(parents=True, exist_ok=True)
    left.hide_render = True
    camera = bpy.data.objects.new("Review camera", bpy.data.cameras.new("Review camera"))
    scene.collection.objects.link(camera)
    camera.data.type = "ORTHO"
    camera.data.ortho_scale = .232
    scene.camera = camera
    world = bpy.data.worlds.new("Neutral studio")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (.61,.65,.71,1)
    bg.inputs["Strength"].default_value = .28
    scene.world = world
    for name, at, power, size, color in [
        ("Dorsal key",(-.23,.17,.30),3.7,.23,(.98,.99,1)),
        ("Dorsal fill",(.22,.05,.20),1.4,.24,(.83,.93,1)),
        ("Palm key",(-.20,.17,-.28),3.3,.21,(1,.97,.9)),
        ("Palm fill",(.21,-.04,-.22),1.5,.22,(.86,.95,1)),
        ("Fingers rim",(-.06,.38,.08),1.8,.19,(.89,.96,1)),
    ]:
        light = bpy.data.lights.new(name, "AREA")
        light.energy, light.size, light.color = power, size, color
        lamp = bpy.data.objects.new(name, light)
        scene.collection.objects.link(lamp)
        lamp.location = at
        lamp.rotation_euler = (Vector((0,.075,0)) - lamp.location).to_track_quat("-Z","Y").to_euler()
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.render.resolution_x = 650
    scene.render.resolution_y = 650
    for name, direction, aim, roll in [
        ("oblique",(-.59,-.21,1),(-.015,.067,0),-.18),
        ("dorsal",(0,0,1),(-.014,.073,0),0),
        ("palmar",(0,0,-1),(-.014,.073,0),0),
        ("side",(-1,0,0),(0,.073,-.002),0),
    ]:
        ray = Vector(direction).normalized()
        across = Vector((0,1,0)).cross(ray).normalized()
        up = ray.cross(across)
        view = Matrix((across, up, ray)).transposed() @ Matrix.Rotation(roll, 3, 'Z')
        camera.rotation_euler = view.to_euler()
        camera.location = Vector(aim) + ray * .55
        scene.render.filepath = str(directory / f"{name}.png")
        bpy.ops.render.render(write_still=True)
    left.hide_render = right.hide_render = False


def build(output, preview_dir):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.name = "C | Segmented operator hands"
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.length_unit = "MILLIMETERS"
    palette = materials()
    hands = {}
    for side in ("R", "L"):
        label = "Right" if side == "R" else "Left"
        collection = bpy.data.collections.new(f"C | {label} hand")
        scene.collection.children.link(collection)
        root = bpy.data.objects.new(f"operator_hand_{side.lower()}__ROOT", None)
        collection.objects.link(root)
        root["asset_id"] = f"operator-hand-{side.lower()}"
        root["handedness"] = label.lower()
        root["basis"] = "Godot -Z distal, +Y dorsal; right thumb -X."
        rig, paths, chains = make_rig(side, collection, root)
        if side == "R":
            geometry = build_geometry(paths, chains)
        body = geometry.create(side, collection, rig, palette)
        hands[side] = (root, collection, body)
    if output:
        parts = output / "parts"
        parts.mkdir(parents=True, exist_ok=True)
        for side, (_, collection, _) in hands.items():
            export_hand(collection, parts / f"operator-hand-{side.lower()}.glb")
        for side, (root, _, _) in hands.items():
            root.location.x = .091 if side == "R" else -.091
        studio_view("segmented")
        bpy.context.preferences.filepaths.save_version = 0
        bpy.ops.wm.save_as_mainfile(filepath=str(output / "operator-hands.blend"), compress=True)
        for root, _, _ in hands.values():
            root.location.x = 0
    if preview_dir:
        preview(scene, hands["L"][1], hands["R"][1], preview_dir)
    print("HEADLESS " + json.dumps({"hands": len(hands), "bones_per_hand": 16,
                                  "vertices_per_hand": len(geometry.vertices),
                                  "faces_per_hand": len(geometry.faces)}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--preview-dir", type=Path)
    tail = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    args = parser.parse_args(tail)
    build(args.output_dir or (BASE if args.preview_dir is None else None), args.preview_dir)
