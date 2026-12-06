"""Paint portable hand relief and pigment in the authored surface's anatomical coordinates."""

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter


def smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def surface_map(points, faces, texcoords, materials, size):
    atlas = np.zeros((size[1], size[0], 7), dtype=np.float32)
    hits = np.zeros(atlas.shape[:2], dtype=bool)
    normals = np.zeros_like(points)
    for quad in faces:
        p = points[quad]
        n = np.cross(p[1] - p[0], p[2] - p[0]) + np.cross(p[2] - p[0], p[3] - p[0])
        normals[quad] += n
    samples = np.column_stack((points, unit(normals)))
    for face, tex, mat in zip(faces, texcoords, materials):
        for idx in ([0, 1, 2], [0, 2, 3]):
            tri = tex[idx]
            lo = np.maximum(0, np.floor(tri.min(axis=0)).astype(int))
            hi = np.minimum(size, np.ceil(tri.max(axis=0)).astype(int))
            yy, xx = np.ogrid[lo[1] : hi[1], lo[0] : hi[0]]
            (u0, v0), (u1, v1), (u2, v2) = tri
            det = (v1 - v2) * (u0 - u2) + (u2 - u1) * (v0 - v2)
            if abs(det) < 1e-10:
                continue
            x = xx + 0.5 - u2
            y = yy + 0.5 - v2
            a = ((v1 - v2) * x + (u2 - u1) * y) / det
            b = ((v2 - v0) * x + (u0 - u2) * y) / det
            c = 1 - a - b
            mask = np.minimum(np.minimum(a, b), c) >= 0
            region = atlas[lo[1] : hi[1], lo[0] : hi[0]]
            region[mask, :6] = np.column_stack((a[mask], b[mask], c[mask])) @ samples[face[idx]]
            region[mask, 6] = mat
            hits[lo[1] : hi[1], lo[0] : hi[0]][mask] = True
    return atlas, hits


def add_detail(points, faces, tex, materials, paths, crop, base, out):
    # Sample the photographic input at native scale, and paint submillimetre
    # details on a larger atlas so tiny wrinkles survive filtering at close range.
    size = np.array(crop.size) * 2
    raw = np.asarray(crop.resize(tuple(size), Image.Resampling.BICUBIC)).astype("f")
    atlas, mask = surface_map(points, faces, tex * 2, materials, size)
    dist, nearest = distance_transform_edt(~mask, return_indices=True)
    xyz = atlas[mask, :3]
    n = unit(atlas[mask, 3:6])
    mat = atlas[mask, 6]
    src = raw[mask]
    rgb = base + (src - np.median(src[mat == 0], axis=0)) * 1.03
    height = np.zeros(len(rgb))
    pigment = np.zeros(len(rgb))
    x, y, z = xyz.T
    # The dorsum is warmer near MCP heads. Across the palm the two major
    # transverse creases follow the stagger of the metacarpals.
    palmar = smooth((-n[:, 2] - 0.18) / 0.58) * (mat == 0)
    for curve, x0, width, depth in [
        (66 - 0.20 * x - 0.004 * x * x, 1, 35, 0.32),
        (56 + 0.35 * x - 0.004 * (x + 4) ** 2, 0, 30, 0.29),
    ]:
        dx = (x - x0) / width
        gate = np.exp(-(dx**6)) * palmar
        crease = np.exp(-(((y - curve - 0.45 * np.sin(x * 0.5)) / 0.65) ** 2)) * gate
        height -= depth * crease
        pigment += 9.5 * crease
    # Radial thenar crease sweeps from the thumb web to the heel of the hand.
    thenar_x = -19 + 0.29 * y - 0.0082 * (y - 33) ** 2
    thenar = np.exp(-(((x - thenar_x) / 0.86) ** 2) - ((y - 40) / 25) ** 4) * palmar
    height -= 0.34 * thenar
    pigment += 10 * thenar
    for idx, path in enumerate(paths):
        axes = unit(np.diff(path, axis=0))
        for j in (0, 1, 2):
            axis = axes[j] if j == 0 else unit(axes[j] + axes[j - 1])
            side = unit(np.cross(axis, [0, 0, 1]))
            up = np.cross(side, axis)
            if idx == 4:
                theta = np.radians(-54)
                up = up * np.cos(theta) + side * np.sin(theta)
                side = unit(np.cross(axis, up))
            rel = xyz - path[j]
            sidepos = rel @ side
            along = rel @ axis
            away = np.linalg.norm(rel, axis=1)
            radius = [9, 9.25, 8.65, 7.4, 10][idx]
            area = (
                np.exp(-(((sidepos + 0.3) / (radius * 0.83)) ** 4))
                * smooth((radius * 2.4 - away) / radius)
                * (mat == 0)
            )
            front = smooth((n @ up - 0.16) / 0.65)
            back = smooth((-n @ up - 0.15) / 0.66)
            for q, shift in enumerate((-2.0, 0.25, 2.15) if j == 1 else (-1.15, 1.25)):
                span = radius * (0.79 - 0.13 * (q % 2))
                edge = np.exp(-(((sidepos + 1.4 * np.sin(j * 5 + q + idx)) / span) ** 6))
                line = (
                    shift
                    - 0.017 * sidepos**2
                    + 0.11 * sidepos * np.sin(idx + 0.7 * j)
                    + 0.22 * np.sin(sidepos * 0.85 + j + 2.1 * q)
                )
                crease = np.exp(-(((along - line) / (0.44 if j else 0.68)) ** 2)) * area * edge
                height -= crease * (0.20 * front + 0.26 * back)
                pigment += crease * (8 * front + 12 * back)
            # Broad capillary warmth under the creases is distinct from the shallow grooves.
            warmth = np.exp(-((along / 4.8) ** 2)) * area * front
            rgb += warmth[:, None] * np.array([2.8, -1.5, -1.4])
        # The cropped source contains the nail beds. Keep their tonal variation
        # and add the pink nail bed, short pale free margin and a subtle lunula.
        end = path[-1]
        axis = axes[-1]
        side = unit(np.cross(axis, [0, 0, 1]))
        up = np.cross(side, axis)
        if idx == 4:
            theta = np.radians(-54)
            up = up * np.cos(theta) + side * np.sin(theta)
            side = unit(np.cross(axis, up))
        rel = xyz - end
        along = rel @ axis
        lateral = rel @ side
        plate = (mat > 0) & (np.linalg.norm(rel, axis=1) < 20)
        if not np.any(plate):
            continue
        start = np.percentile(along[plate], 2)
        end_y = np.percentile(along[plate], 98)
        tip = smooth((along - end_y + 0.8 + 0.035 * lateral * lateral) / 0.8)
        half_width = np.percentile(np.abs(lateral[plate]), 93)
        # Profile reflects the underlying matrix through a translucent nail plate.
        bed = rgb[plate] * 0.32 + np.array([197.0, 143.0, 133.0]) * 0.68
        lunula = np.exp(
            -(((along[plate] - start) / 1.8) ** 2) - (lateral[plate] / (0.58 * half_width)) ** 4
        )
        bed += lunula[:, None] * np.array([9.0, 11.0, 10.0])
        bed += tip[plate, None] * np.array([19.0, 23.0, 20.0])
        rgb[plate] = bed
    # Fine relief and colour are reduced smoothly across the natural wrist ring.
    seam = smooth((y - 5.5) / 22)
    rgb -= pigment[:, None] * np.array([0.75, 1.0, 0.9])
    rgb = base + (rgb - base) * seam[:, None]
    height *= seam
    field = np.zeros((*mask.shape, 3), dtype="f")
    field[mask] = rgb
    field = field[tuple(nearest)]
    field[dist > 8] = base
    skin_image = np.uint8(np.rint(np.clip(field, 0, 255)))
    photographic = raw @ np.array([0.299, 0.587, 0.114])
    photo = gaussian_filter(photographic, 1.05) - gaussian_filter(photographic, 5.0)
    displacement = np.zeros(mask.shape)
    displacement[mask] = height + photo[mask] * 0.011 * seam
    displacement = displacement[tuple(nearest)]
    pos = np.zeros((*mask.shape, 3), dtype="f")
    pos[mask] = xyz
    pos = pos[tuple(nearest)]
    dy, dx = np.gradient(gaussian_filter(displacement, 0.56))
    spacing_x = np.clip(np.linalg.norm(np.gradient(pos, axis=1), axis=2), 0.17, 2)
    spacing_y = np.clip(np.linalg.norm(np.gradient(pos, axis=0), axis=2), 0.17, 2)
    normal = unit(np.stack((-dx / spacing_x, dy / spacing_y, np.ones_like(dx)), axis=-1))
    normal[dist > 6] = [0, 0, 1]
    normal_image = np.uint8(np.rint((normal * 0.5 + 0.5) * 255))
    # A developed wrist strip occupies the top 128 atlas rows. A short inner
    # wrist crease and fine skin grain fade at both ends of the bridge.
    height = 128
    yy, xx = np.mgrid[0:height, 0 : size[0]]
    theta = xx / size[0] * 2 * np.pi - np.pi
    along = 7 - 25 * yy / (height - 1)
    gate = smooth((along + 16) / 6) * smooth((2 - along) / 4)
    palm = smooth((-np.sin(theta) - 0.12) / 0.76)
    line = (
        np.exp(-(((along + 5.6 - 1.9 * np.cos(theta) - 0.22 * np.sin(13 * theta)) / 0.62) ** 2))
        * palm
    )
    line += 0.48 * np.exp(-(((along + 9.2 - 1.25 * np.cos(theta)) / 0.64) ** 2)) * palm
    rng = np.random.default_rng(49271)
    grain = gaussian_filter(rng.standard_normal(theta.shape), 0.60)
    shade = gate * (grain * 1.35 - line * 8.5 + 1.3 * np.sin(theta * 4 + along * 0.30))
    wrist_color = np.uint8(np.rint(np.clip(base + shade[:, :, None] * [0.85, 1.0, 1.02], 0, 255)))
    wrist_height = gate * (grain * 0.022 - line * 0.20)
    dy, dx = np.gradient(wrist_height)
    wrist_normal = unit(np.stack((-dx / 0.18, dy / 0.20, np.ones_like(dx)), axis=-1))
    wrist_normal = np.uint8(np.rint((wrist_normal * 0.5 + 0.5) * 255))
    Image.fromarray(np.vstack((wrist_color, skin_image))).save(out / "skin.png", optimize=True)
    Image.fromarray(np.vstack((wrist_normal, normal_image))).save(
        out / "skin-normal.png", optimize=True
    )
    return size[1] / (size[1] + height)
