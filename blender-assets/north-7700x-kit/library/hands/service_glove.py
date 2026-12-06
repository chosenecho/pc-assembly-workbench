"""Build the Type A precision glove on the MakeHuman hm08 hand and game digit rig.

Blender +Y points toward the fingers and +Z toward the hand back. Geometry is
fitted in millimetres. Rig and GLB transforms are in metres. Historical asset
and node names remain stable for saved projects and contact animations.

Pass -- --style bare --output-dir <directory> to export the matte bare comparison.
"""

import argparse
import math
import sys
from collections import Counter
from pathlib import Path

import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix

BASE = Path(__file__).resolve().parent
SOURCE = BASE / "human-source"
DIGITS = (
    ("Index", -28.7, 78.5, 1.2, 5, [36, 23, 19], 8.8),
    ("Middle", -9.3, 83, 0.3, 1.5, [40, 26, 20], 9.0),
    ("Ring", 10, 81, 0, -3, [37, 24, 19], 8.45),
    ("Little", 28.1, 74.4, -1, -9, [29, 19, 16], 7.4),
    ("Thumb", -29.5, 36.3, -2, 51, [26, 25, 20], 9.5),
)
# Display-referred sRGB swatches from the sand cloth, petrol rubber and orange tab design.
PALETTE = {
    "shell": (192, 179, 158),
    "back_panel": (203, 192, 173),
    "gusset": (174, 162, 144),
    "topstitch": (157, 144, 124),
    "palm": (188, 174, 153),
    "grip": (95, 127, 132),
    "finger_cap": (106, 137, 141),
    "cuff": (104, 129, 137),
    "binding": (118, 144, 148),
    "sleeve_join": (124, 140, 145),
    "pull_tab": (201, 106, 70),
    "bare": (175, 128, 105),
}
COLOR_ATTRIBUTE = "Work glove panels"


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def make_rig(side, collection, root):
    prefix = f"service_glove_{side.lower()}__"
    sign = 1 if side == "R" else -1

    def marker(suffix, parent, offset):
        node = bpy.data.objects.new(prefix + suffix, None)
        collection.objects.link(node)
        node.parent = parent
        node.location = Vector(offset) * 0.001
        node.empty_display_size = 0.003
        return node

    paths = []
    names = []
    for digit, x, y, z, yaw, lengths, _ in DIGITS:
        previous = root
        local = Matrix.Identity(4)
        points = []
        chain = []
        tags = ("CMC", "MCP", "IP") if digit == "Thumb" else ("MCP", "PIP", "DIP")
        for k, tag in enumerate(tags):
            name = digit + "_" + tag
            chain.append(name)
            offset = (x * sign, y, z) if k == 0 else (0, lengths[k - 1], 0)
            control = marker(name, previous, offset)
            control["joint"] = tag
            control["finger"] = digit
            pitch = (-10 if digit == "Thumb" else -3) if k == 0 else -4
            turn = yaw if k == 0 else (-10 if digit == "Thumb" else 0)
            control.rotation_euler = (math.radians(pitch), 0, math.radians(sign * turn))
            local = (
                local
                @ Matrix.Translation(Vector(offset))
                @ control.rotation_euler.to_matrix().to_4x4()
            )
            points.append(tuple(local.translation))
            previous = control
        marker(digit + "_tip", previous, (0, lengths[-1], 0))
        points.append(tuple(local @ Vector((0, lengths[-1], 0))))
        paths.append(points)
        names.append(chain)
    marker("Grip_reference", root, (0, 61, -23))
    marker("Brace_reference", root, (0, 98, -16.22))
    arm = bpy.data.armatures.new(prefix + "Armature")
    rig = bpy.data.objects.new(prefix + "Rig", arm)
    collection.objects.link(rig)
    rig.parent = root
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    wrist = arm.edit_bones.new("Wrist")
    wrist.head = (0, 0, 0)
    wrist.tail = (0, 0.018, 0)
    for chain, points in zip(names, paths):
        previous = wrist
        for i, name in enumerate(chain):
            bone = arm.edit_bones.new(name)
            bone.head = Vector(points[i]) * 0.001
            bone.tail = Vector(points[i + 1]) * 0.001
            bone.parent = previous
            previous = bone
    bpy.ops.object.mode_set(mode="OBJECT")
    return rig, np.array(paths), names


def palm_fit(points, source, target):
    # The whole palm uses one smoothly interpolated deformation. Paired radial and
    # ulnar wrist landmarks preserve its width and thickness while the knuckle arc fans out.
    fixed = np.array(
        [[-23, 3, -6], [2, 3, -6], [26, 3, -6], [-19, 44, -2], [5, 44, -1], [34, 43, 0]]
    )
    fitted = np.array([[-25, 1, 0], [0, 1, 0], [25, 1, 0], [-23, 37, -1], [-2, 37, 0], [29, 38, 0]])
    landmarks = np.concatenate((fixed, source[:, 0]))
    end = np.concatenate((fitted, target[:, 0]))
    coords = landmarks[:, :2] / 90

    def radial(a, b):
        radius = np.linalg.norm(a[:, None, :] - b[None, :, :], axis=2)
        return radius**2 * np.log(np.maximum(radius, 1e-8))

    affine = np.column_stack((np.ones(len(coords)), coords))
    matrix = np.block(
        [
            [radial(coords, coords) + np.eye(len(coords)) * 0.0002, affine],
            [affine.T, np.zeros((3, 3))],
        ]
    )
    base = landmarks * np.array([1, 1, 0.83])
    after = end - base
    coef = np.linalg.solve(matrix, np.vstack((after, np.zeros((3, 3)))))
    q = points[:, :2] / 90
    basis = np.column_stack((radial(q, coords), np.ones(len(q)), q))
    return points * np.array([1, 1, 0.83]) + basis @ coef


def fit_digit(points, source, target):
    # Transport the surface in the interpolated phalange frame. Respect the
    # authored nail rotation and pulp asymmetry, including the opposed thumb.
    axes = unit(np.diff(source, axis=0))
    dest_axes = unit(np.diff(target, axis=0))
    lengths = np.linalg.norm(np.diff(source, axis=0), axis=1)
    relative = points[:, None, :] - source[None, :-1]
    along = np.sum(relative * axes, axis=2)
    along = np.clip(along, 0, lengths)
    closest = source[None, :-1] + along[:, :, None] * axes[None, :, :]
    distance = np.linalg.norm(points[:, None, :] - closest, axis=2)
    section = np.argmin(distance, axis=1)
    rows = np.arange(len(points))
    t = along[rows, section] / lengths[section]
    # Continue past the end landmarks so rounded tips keep their physical length.
    raw = np.sum((points - source[section]) * axes[section], axis=1) / lengths[section]
    t = np.where(((section == 0) & (raw < 0)) | ((section == 2) & (raw > 1)), raw, t)
    arc = np.r_[0, np.cumsum(lengths)][section] + lengths[section] * t
    alpha = np.clip(t, 0, 1)[:, None]

    def frame(axis):
        tangents = np.vstack((axis[0], unit(axis[:-1] + axis[1:]), axis[-1]))
        tangent = unit(tangents[section] * (1 - alpha) + tangents[section + 1] * alpha)
        lateral = unit(np.cross(tangent, np.array([0, 0, 1])))
        return lateral, np.cross(lateral, tangent)

    sx, sz = frame(axes)
    tx, tz = frame(dest_axes)
    src = source[section] + (source[section + 1] - source[section]) * t[:, None]
    dst = target[section] + (target[section + 1] - target[section]) * t[:, None]
    offset = points - src
    fitted = (
        dst
        + tx * (np.sum(offset * sx, axis=1) * 0.94)[:, None]
        + tz * (np.sum(offset * sz, axis=1) * 0.79)[:, None]
    )
    return fitted, distance[rows, section], arc, lengths


def fit_surface(points, source, target):
    palm = palm_fit(points, source, target)
    fits = []
    distances = []
    arcs = []
    lengths = []
    for a, b in zip(source, target):
        fit, dist, arc, length = fit_digit(points, a, b)
        fits.append(fit)
        distances.append(dist)
        arcs.append(arc)
        lengths.append(length)
    arcs = np.array(arcs).T
    ds = np.array(distances).T
    radii = np.array([d[-1] for d in DIGITS])
    near = ds / radii
    ownership = np.exp(-2.2 * (near**2 - np.min(near**2, axis=1)[:, None]))
    ownership /= ownership.sum(axis=1)[:, None]
    gates = smooth((arcs + 15) / 36) * smooth((3.2 - near) / 1.85)
    influence = gates * ownership
    fitted = palm * (1 - influence.sum(axis=1))[:, None] + (
        influence[:, :, None] * np.stack(fits, axis=1)
    ).sum(axis=1)
    # Transition from wrist to MCP is longer across the thumb saddle. Exclusive
    # distal control prevents movement bleeding through the gaps between digits.
    weights = np.zeros((len(points), 16))
    weights[:, 0] = 1
    for k, sl in enumerate(lengths):
        root = smooth((arcs[:, k] + 10) / 24) * smooth((3.1 - near[:, k]) / 1.8) * ownership[:, k]
        pip = smooth(0.5 + (arcs[:, k] - sl[0]) / 17)
        dip = smooth(0.5 + (arcs[:, k] - sum(sl[:2])) / 12)
        weights[:, 0] -= root
        weights[:, 1 + k * 3 : 4 + k * 3] = root[:, None] * np.column_stack(
            (1 - pip, pip - dip, dip)
        )
    return fitted, weights


def add_wrist(points, faces, weights, uv, hand_v):
    # hm08 has a natural closed loop exactly at the UV boundary. Extrapolate
    # the short wrist to the forearm's shared cross section, then cap it.
    counts = Counter(
        tuple(sorted((a, b))) for face in faces for a, b in zip(face, np.roll(face, 1))
    )
    boundary = sorted(set(j for edge, count in counts.items() if count == 1 for j in edge))
    assert len(boundary) == 20
    points = list(points)
    faces = list(faces)
    weights = list(weights)
    uv = list(uv)
    ring = sorted(boundary, key=lambda i: math.atan2(points[i][2] / 15, points[i][0] / 25.5))
    angles = np.unwrap([math.atan2(points[i][2] / 15, points[i][0] / 25.5) for i in ring])
    original = np.array([points[i] for i in ring])
    n = len(ring)
    for y, fade in [(-5, 0.5), (-12, 1), (-15, 1), (-17.6, 1), (-18, 1)]:
        new = []
        for i, ang in enumerate(angles):
            new.append(len(points))
            ellipse = np.array((25.5 * math.cos(ang), y, 15 * math.sin(ang)))
            xy = original[i] * (1 - fade) + ellipse * fade
            xy[1] = y
            points.append(xy)
            weights.append(np.r_[1.0, np.zeros(15)])
        for j in range(n):
            face = (ring[j - 1], ring[j], new[j], new[j - 1])
            faces.append(face)
            u0, u1 = (angles[[j - 1, j]] + math.pi) / math.tau
            if u1 < u0:
                u0 -= 1
            loop_uv = [
                (u, 1 - (7 - points[k][1]) / 25 * (1 - hand_v))
                for k, u in zip(face, (u0, u1, u1, u0))
            ]
            uv.append(loop_uv)
        ring = new
    faces.append(ring)
    uv.append(np.full((n, 2), 0.001))
    return np.array(points), faces, np.array(weights), uv


def linear_color(swatch):
    srgb = np.array(PALETTE[swatch]) / 255
    return np.where(srgb <= 0.04045, srgb / 12.92, ((srgb + 0.055) / 1.055) ** 2.4)


def digit_section(points, paths):
    """Locate a rest-space point relative to its nearest phalanx, in millimetres."""
    bases = paths[:, :-1].reshape(-1, 3)
    spans = np.diff(paths, axis=1).reshape(-1, 3)
    lengths = np.linalg.norm(spans, axis=1)
    axes = spans / lengths[:, None]
    offsets = points[:, None] - bases
    along = np.sum(offsets * axes, axis=2)
    radial = offsets - np.clip(along, 0, lengths)[:, :, None] * axes
    distances = np.linalg.norm(radial, axis=2)
    section = np.argmin(distances, axis=1)
    row = np.arange(len(points))
    return section, along[row, section], distances[row, section], axes[section], lengths[section]


def shape_glove(mesh, right_paths, sign):
    """Soften the digit backs and widen the dorsal palm around the existing rig."""
    mirror = np.array([sign, 1, 1])
    points = np.array([v.co[:] for v in mesh.vertices]) * mirror * 1000
    normals = np.array([v.normal[:] for v in mesh.vertices]) * mirror
    x, y, z = points.T
    section, along, distance, axis, length = digit_section(points, right_paths)
    dorsal = smooth((normals[:, 2] - 0.12) / 0.68)
    palm = smooth((y - 10) / 18) * smooth((94 - y) / 24)
    ulnar = smooth((x + 4) / 42) * smooth((z + 8) / 17)
    ulnar *= smooth((normals[:, 2] + 0.45) / 0.65)
    digit = smooth((17 - distance) / 8) * smooth((along + 8) / 15)
    digit *= np.where(section % 3 == 2, smooth((length + 2 - along) / 6), 1)

    # A small, transverse fairing removes the nail and joint relief on the back.
    # Keep the fingertip extremity, the palmar pulp and the wrist contact ring.
    edges = np.array([e.vertices[:] for e in mesh.edges])
    start, end = np.concatenate((edges, edges[:, ::-1])).T
    degree = np.bincount(start, minlength=len(points))[:, None]
    shaped = points.copy()
    for _ in range(10):
        neighbors = np.zeros_like(shaped)
        np.add.at(neighbors, start, shaped[end])
        laplace = neighbors / degree - shaped
        transverse = laplace - np.sum(laplace * axis, axis=1)[:, None] * axis
        shaped += transverse * (0.53 * digit * dorsal)[:, None]

    # Build up cloth over the knuckles and the ulnar side, leaving the bearing
    # plane and thumb opposition surfaces at their original dimensions.
    shaped[:, 0] += 5.4 * palm * ulnar
    shaped[:, 1] += 4.6 * palm * dorsal * np.exp(-((x - 1) / 31) ** 4)
    shaped[:, 2] += 1.5 * palm * dorsal + 0.75 * digit * dorsal
    mesh.vertices.foreach_set("co", (shaped * mirror * 0.001).astype(np.float32).ravel())
    mesh.update()


def paint_glove(mesh, right_paths, sign):
    # The panel colours live on the skinned surface so pads and seams follow flex.
    points = np.array([v.co[:] for v in mesh.vertices]) * np.array([sign, 1, 1]) * 1000
    x, y, _ = points.T
    facing = np.array([v.normal.z for v in mesh.vertices])
    dorsal = smooth((facing - 0.14) / 0.60)
    palmar = smooth((0.09 - facing) / 0.31)
    color = np.broadcast_to(linear_color("shell"), points.shape).copy()

    def coat(swatch, mask):
        color[:] += (linear_color(swatch) - color) * mask[:, None]

    # The diagonal cut of the one-piece back panel leads into the thumb saddle.
    across = x + 0.20 * (y - 41)
    panel = (np.abs((across - 1) / 32) ** 3 + np.abs((y - 43) / 37) ** 3) ** (1 / 3)
    coat("gusset", smooth((0.44 - facing) / 0.65) * (1 - palmar) * 0.72)
    coat("topstitch", smooth((1.06 - panel) / 0.08) * dorsal * 0.53)
    coat("back_panel", smooth((0.99 - panel) / 0.10) * dorsal)

    coat("palm", palmar)
    # The heel insert leaves a sand textile border along the palm and thumb saddle.
    heel = (np.abs((x - 8 + 0.25 * (y - 38)) / 23) ** 3 + np.abs((y - 39) / 25) ** 3) ** (1 / 3)
    coat("grip", smooth((1.00 - heel) / 0.16) * palmar)

    section, along, distance, _, length = digit_section(points, right_paths)
    # A single dipped cap wraps each fingertip. Its lower lip is longer on the pulp.
    cap = (section % 3 == 2) * smooth((along - 0.22 * length + 3.4 * palmar) / 2.5)
    cap *= smooth((16 - distance) / 5)
    coat("finger_cap", cap)
    coat("grip", cap * palmar * 0.64)

    # A narrow folded band meets the existing sleeve at the final wrist ring.
    cuff_edge = 7.0 - 0.075 * x + 0.9 * facing
    coat("cuff", smooth((cuff_edge - y) / 3.6))
    binding = smooth((y + 12.5) / 2.3) * smooth((0.5 - y) / 2.6)
    coat("binding", binding)
    coat("sleeve_join", smooth((-13 - y) / 4.2))
    tab_radius = (np.abs((x + 15) / 7) ** 4 + np.abs((y - cuff_edge + 4.4) / 4.1) ** 4) ** 0.25
    coat("pull_tab", smooth((1.1 - tab_radius) / 0.33) * dorsal)

    rgba = np.column_stack((color, np.ones(len(points)))).astype(np.float32)
    attribute = mesh.color_attributes.new(name=COLOR_ATTRIBUTE, type="FLOAT_COLOR", domain="POINT")
    attribute.data.foreach_set("color", rgba.ravel())
    mesh.color_attributes.active_color = attribute


def surface_material(style):
    name = "Type A | sand textile and petrol rubber" if style == "glove" else "Bare comparison | matte"
    existing = bpy.data.materials.get(name)
    if existing:
        return existing
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.diffuse_color = (*linear_color("shell" if style == "glove" else "bare"), 1)
    tree = mat.node_tree
    bs = tree.nodes.get("Principled BSDF")
    bs.inputs["Roughness"].default_value = 0.96 if style == "glove" else 0.82
    if style == "glove":
        bs.inputs["Specular IOR Level"].default_value = 0.12
        colors = tree.nodes.new("ShaderNodeVertexColor")
        colors.layer_name = COLOR_ATTRIBUTE
        tree.links.new(colors.outputs["Color"], bs.inputs["Base Color"])
    else:
        bs.inputs["Base Color"].default_value = mat.diffuse_color
    return mat


def make_glove(side, collection, root, style="glove"):
    sign = 1 if side == "R" else -1
    prefix = f"service_glove_{side.lower()}__"
    root["handedness"] = "right" if sign == 1 else "left"
    root["basis"] = "Godot -Z distal, +Y dorsal; right thumb -X."
    rig, paths, names = make_rig(side, collection, root)
    right_paths = paths * np.array([sign, 1, 1])
    with np.load(SOURCE / "hm08-hand.npz") as source:
        points, weights = fit_surface(source["points"], source["paths"], right_paths)
        points, faces, weights, uv = add_wrist(
            points, source["faces"], weights, source["uv"], source["hand_v"].item()
        )
    me = bpy.data.meshes.new(prefix + "Skin")
    me.from_pydata(points * np.array([sign, 1, 1]) * 0.001, [], faces)
    me.update()
    body = bpy.data.objects.new(prefix + "Tailored_shell", me)
    collection.objects.link(body)
    body.parent = rig
    layer = me.uv_layers.new(name="Hand UV")
    for face, texture in zip(me.polygons, uv):
        face.use_smooth = True
        for loop, c in zip(face.loop_indices, texture):
            layer.data[loop].uv = c
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    me.update()
    groups = [body.vertex_groups.new(name=name) for name in ["Wrist"] + sum(names, [])]
    for i, row in enumerate(weights):
        ids = np.argsort(row)[-4:]
        ids = ids[row[ids] > 1e-6]
        total = row[ids].sum()
        for j in ids:
            groups[j].add([i], float(row[j] / total), "REPLACE")
    sub = body.modifiers.new("Subdivide anatomical quads", "SUBSURF")
    sub.levels = 1
    sub.render_levels = 1
    sub.uv_smooth = "PRESERVE_BOUNDARIES"
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.modifier_apply(modifier=sub.name)
    # Keep the end ring exactly elliptical after subdivision. It meets the
    # independently animated forearm and must retain its specified section.
    me = body.data
    for vertex in me.vertices:
        x, y, z = vertex.co
        if y < -0.0148:
            r = math.hypot(x / 0.0255, z / 0.015)
            if r > 0.89:
                vertex.co.x = x / r
                vertex.co.z = z / r
            if y < -0.0177:
                vertex.co.y = -0.018
        # Specify the same four normalized influences in Blender and the engine.
        if len(vertex.groups) > 4:
            ranked = sorted([(g.weight, g.group) for g in vertex.groups], reverse=True)
            for weight, j in ranked[4:]:
                groups[j].remove([vertex.index])
            total = sum(weight for weight, j in ranked[:4])
            for weight, j in ranked[:4]:
                groups[j].add([vertex.index], weight / total, "REPLACE")
    me.update()
    if style == "glove":
        shape_glove(me, right_paths, sign)
    # Split the cap from the visible wall. Match the forearm's elliptical
    # cylinder normals on each wall corner across their common junction.
    normals = np.asarray([n.vector[:] for n in me.corner_normals])
    for face in me.polygons:
        for loop in face.loop_indices:
            x, y, z = me.vertices[me.loops[loop].vertex_index].co
            if y < -0.0148:
                normals[loop] = (
                    [0, -1, 0]
                    if face.center.y < -0.01799
                    else unit(np.array([x / 0.0255**2, 0, z / 0.015**2]))
                )
    me.normals_split_custom_set(normals.tolist())
    me.update()
    me.materials.append(surface_material(style))
    if style == "glove":
        paint_glove(me, right_paths, sign)
    mod = body.modifiers.new("Hand skin", "ARMATURE")
    mod.object = rig
    return body


def studio_view(style):
    # Frame the authored pair with its colour and without control overlays.
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    for area in bpy.context.screen.areas:
        if area.type != "VIEW_3D":
            continue
        view = area.spaces.active
        view.overlay.show_overlays = False
        view.shading.type = "SOLID"
        view.shading.color_type = "VERTEX" if style == "glove" else "MATERIAL"
        view.shading.light = "STUDIO"
        view.clip_start = 0.0004
        view.region_3d.view_distance = 0.48
        view.region_3d.view_location = (0, 0.072, 0)
        view.region_3d.view_rotation = Vector((-0.07, 0.28, -1)).to_track_quat("-Z", "Y")
        view.region_3d.view_perspective = "ORTHO"


def build_pair(style="glove", output_dir=BASE):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts_dir = output_dir / "parts"
    parts_dir.mkdir(parents=True, exist_ok=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    sc.unit_settings.scale_length = 1
    for side in ("R", "L"):
        slug = "service-glove-" + side.lower()
        coll = bpy.data.collections.new(slug)
        sc.collection.children.link(coll)
        root = bpy.data.objects.new(slug.replace("-", "_") + "__ROOT", None)
        coll.objects.link(root)
        root["asset_id"] = slug
        make_glove(side, coll, root, style)
        for obj in bpy.context.selected_objects:
            obj.select_set(False)
        for obj in coll.objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = root
        bpy.ops.export_scene.gltf(
            filepath=str(parts_dir / (slug + ".glb")),
            export_format="GLB",
            use_selection=True,
            export_yup=True,
            export_extras=True,
            export_animations=False,
            export_skins=True,
            export_vertex_color="MATERIAL",
            export_cameras=False,
            export_lights=False,
        )
    for side, x in [("r", 0.1), ("l", -0.1)]:
        bpy.data.objects["service_glove_" + side + "__ROOT"].location.x = x
    studio_view(style)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output_dir / "service-gloves.blend"), compress=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--style", choices=("glove", "bare"), default="glove")
    parser.add_argument("--output-dir", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else [])
    if args.style == "bare" and args.output_dir is None:
        parser.error("--style bare requires a separate --output-dir")
    build_pair(args.style, args.output_dir.resolve() if args.output_dir else BASE)
