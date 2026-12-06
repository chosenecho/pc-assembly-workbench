"""Extract the refined board for bake_b650.gd. Run in Blender with b650-tomahawk.blend open.

The interchange lives in the project's ignored .godot directory. Godot builds a
self-contained PackedScene with a shared two-texture PBR material palette.
"""
from collections import defaultdict
import json
from pathlib import Path

import bpy
import numpy as np


BASE = Path(bpy.data.filepath).resolve().parents[3]
STAGING = BASE / '.godot' / 'b650-bake'
ROOT = bpy.data.objects['Move MSI MAG B650 TOMAHAWK WIFI']
AXES = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], dtype=float)
PCB = bpy.data.objects['ATX 6-layer PCB']
PCB_TOP = max((PCB.matrix_world @ vertex.co).z for vertex in PCB.data.vertices)
OFFSET = -AXES @ np.asarray(ROOT.matrix_world.translation)
OFFSET[1] = .0035 - PCB_TOP
MATERIALS = list(bpy.data.materials)
MATERIAL_IDS = {mat.name: idx for idx, mat in enumerate(MATERIALS)}
PIVOTS = {'PrimaryM2Shield': [-.0206, .0125, .0075],
          'AM5BracketNorth': [.0055, .0058, -.103], 'AM5BracketSouth': [.0055, .0058, -.027]}
GROUPS = defaultdict(list)
SOURCE_GROUPS = {
    'am5-load-frame': 'AM5LoadPlate', 'am5-actuation-lever': 'AM5Lever',
    'm2-ez-rotary-latch': 'M2RotaryLatch', 'm2-shield-slot-1': 'PrimaryM2Shield',
    'PCI_E1 • release lever': 'PCIe1Latch', 'Extended VRM heat spreader': 'VRMSide',
    'Extended VRM heat spreader.001': 'VRMTop', 'Integrated rear I/O shroud': 'RearIOHousing',
    'M.2 Shield Frozr 3': 'SecondaryM2Shield', 'B650 passive chipset heatsink': 'ChipsetHeatsink',
}
for slot in ('A1', 'A2', 'B1', 'B2'):
    for letter, side in [('S', 'South'), ('N', 'North')]:
        SOURCE_GROUPS[f'DIMM {slot} {letter} • latch pivot'] = f'Dimm{slot}{side}'
for source, group in SOURCE_GROUPS.items():
    if group.startswith('Dimm') or group in ('AM5LoadPlate', 'AM5Lever', 'M2RotaryLatch', 'PCIe1Latch'):
        PIVOTS[group] = (AXES @ np.asarray(bpy.data.objects[source].matrix_world.translation) + OFFSET).tolist()


def node_group(obj):
    name = obj.name
    family = obj.users_collection[0].name[:2]
    ancestor = obj
    while ancestor:
        if ancestor.name in SOURCE_GROUPS:
            return SOURCE_GROUPS[ancestor.name]
        ancestor = ancestor.parent
    if name == 'ATX 6-layer PCB':
        return 'PCB'
    if name.startswith(('PCB2 | AM5 stamped', 'PCB2 | AM5 electrical', 'PCB2 | AM5 swaged',
                        'PCB2 | AM5 visible', 'PCB2 | AM5 die-formed', 'AM5 | four plated')):
        return 'AM5Backplate'
    if obj.type == 'FONT' or name.startswith('RIO2 | Face legends'):
        return 'Silkscreen'
    if name.startswith(('PCB2 |', 'Plated mounting annulus')) or family == '30':
        return 'BoardTraces'
    if family == '40':
        if 'sprung contact' in name:
            return 'SocketContacts'
        return 'DIMM' + name.split()[1]
    if family in ('50', '52'):
        if name.startswith('PCI_E1 • release paddle'):
            return 'PCIe1Latch'
        if any(word in name for word in ('contact', 'heels', 'comb dividers')):
            return 'SocketContacts'
        return 'PCIe' + name[5] + 'Slot'
    if family == '60':
        return 'M2Socket'
    if family == '70':
        if name.startswith('LGA springs'):
            return 'SocketContacts'
        if any(word in name for word in ('Clip rail', 'Cooler hook', 'Screw collar', 'Bracket drive')):
            bracket = 'AM5BracketNorth' if name.endswith(' -1') else 'AM5BracketSouth'
            if 'Bracket drive' in name:
                return bracket + ('/StockScrewLeft' if 'drive -' in name else '/StockScrewRight')
            return bracket
        return 'AM5Socket'
    if family == '80':
        return 'ATX24Socket'
    if family == '82':
        return 'EPS' + name[7] + 'Socket'
    if family == '92':
        return 'RearIOHousing'
    if family == '87' and 'SATA' in name:
        return 'SATAStack'
    if family == '85' and name.startswith('RTC'):
        return 'BatteryHolder'
    if family == '10' and 'inductor' in name.lower():
        return 'PowerStages'
    if family in ('10', '20', '87'):
        return 'MicroComponents'
    if family == '85' or family == 'MS':
        return 'BoardComponents'
    raise ValueError(f'Unassigned {obj.name}')


def values(collection, attribute, width, dtype):
    result = np.empty(len(collection) * width, dtype=dtype)
    collection.foreach_get(attribute, result)
    return result.reshape(-1, width)


def collect(obj, graph):
    evaluated = obj.evaluated_get(graph)
    mesh = evaluated.to_mesh()
    if not mesh:
        return
    try:
        mesh.calc_loop_triangles()
        if not mesh.loop_triangles:
            return
        world = np.asarray(evaluated.matrix_world)
        basis = AXES @ world[:3, :3]
        points = values(mesh.vertices, 'co', 3, np.float32) @ basis.T + AXES @ world[:3, 3] + OFFSET
        normals = values(mesh.corner_normals, 'vector', 3, np.float32) @ np.linalg.inv(basis)
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-20)
        loops = values(mesh.loop_triangles, 'loops', 3, np.int32)
        if np.linalg.det(basis) > 0:  # Godot front faces wind clockwise.
            loops = loops[:, ::-1]
        indices = values(mesh.loops, 'vertex_index', 1, np.int32).ravel()[loops]
        face_mats = values(mesh.loop_triangles, 'material_index', 1, np.int32).ravel()
        slots = [MATERIAL_IDS[m.name] if m else 0 for m in mesh.materials] or [0]
        faces = np.column_stack([points[indices].reshape(-1, 3), normals[loops].reshape(-1, 3),
                                 np.repeat(np.asarray(slots)[face_mats], 3)]).astype(np.float32)
        group = node_group(obj)
        if '/StockScrew' in group:
            low, high = faces[:, :3].min(axis=0), faces[:, :3].max(axis=0)
            PIVOTS[group] = [(low[0] + high[0]) / 2, high[1], (low[2] + high[2]) / 2]
        if obj.name == 'M.2 Shield Frozr 2':
            # The visible captive heads are disconnected fastener-material islands in the cover mesh.
            triangles = faces.reshape(-1, 3, 7)
            head = triangles[:, 0, 6] == MATERIAL_IDS['B650 armor | blackened fastener']
            for side, selected in enumerate([head & (triangles[:, 0, 0] < 0), head & (triangles[:, 0, 0] > 0)], 1):
                part = triangles[selected].reshape(-1, 7)
                key = f'PrimaryM2Shield/CoverScrew{side}'
                low, high = part[:, :3].min(axis=0), part[:, :3].max(axis=0)
                PIVOTS[key] = [(low[0]+high[0])/2, high[1], (low[2]+high[2])/2]
                GROUPS[key].append(part)
            faces = triangles[~head].reshape(-1, 7)
        GROUPS[group].append(faces)
    finally:
        evaluated.to_mesh_clear()


def pbr(mat):
    bsdf = next((n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None) if mat.use_nodes else None
    if not bsdf:
        return [*mat.diffuse_color[:3], mat.roughness, mat.metallic]
    color = bsdf.inputs['Base Color']
    # Two anisotropic powder-coat ramps are represented by their authored mean reflectance.
    rgb = mat.diffuse_color[:3] if color.is_linked else color.default_value[:3]
    return [*rgb, bsdf.inputs['Roughness'].default_value, bsdf.inputs['Metallic'].default_value]


def bake():
    STAGING.mkdir(parents=True, exist_ok=True)
    graph = bpy.context.evaluated_depsgraph_get()
    for obj in bpy.context.scene.objects:
        if obj.type in ('MESH', 'FONT', 'CURVE') and obj.visible_get() and not obj.hide_render:
            collect(obj, graph)
    groups = []
    with (STAGING / 'mesh.bin').open('wb') as geometry:
        for name, blobs in sorted(GROUPS.items(), key=lambda item: item[0].count('/')):
            corners = np.concatenate(blobs)
            pivot = np.asarray(PIVOTS.get(name, [0., 0., 0.]), dtype=float)
            corners[:, :3] -= pivot.astype(np.float32)
            # Remove insignificant float noise between normals from coplanar faces.
            corners[:, 3:6] = np.round(corners[:, 3:6], decimals=5)
            vertices, index = np.unique(corners, axis=0, return_inverse=True)
            uv = np.zeros((len(vertices), 2), np.float32)
            uv[:, 0] = (vertices[:, 6] + .5) / len(MATERIALS)
            uv[:, 1] = .5
            for array in (vertices[:, :3], vertices[:, 3:6], uv, index.astype('<i4')):
                geometry.write(array.tobytes(order='C'))
            groups.append(dict(name=name, pivot=pivot.tolist(), vertices=len(vertices), indices=index.size))
    metadata = {'materials': [pbr(m) for m in MATERIALS], 'groups': groups}
    (STAGING / 'mesh.json').write_text(json.dumps(metadata), encoding='utf8')
    print('HEADLESS ' + json.dumps({g['name']: g['indices']//3 for g in groups}))


bake()
