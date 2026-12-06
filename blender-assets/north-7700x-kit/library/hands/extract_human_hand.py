"""Extract the hand-only artist mesh and cropped skin maps from official MakeHuman hm08.

Run with Python, numpy, scipy and Pillow: python extract_human_hand.py base.obj diffuse.png
See human-source/NOTICE.md for exact source members and licensing.
"""

import hashlib
import sys
from pathlib import Path
from collections import defaultdict

import numpy as np
from PIL import Image
from skin_detail import add_detail

OUT = Path(__file__).resolve().parent / "human-source"
OBJ_SHA = "8e761e6624b8f54536409135d1636da63b32486a90d4897f84e121d144f6fb4c"
SKIN_SHA = "e897c4cc1b6ad5d10a7d2b2be92402feda4e772e6582dfaf0a1e8fc4621d8097"
# Authored dorsal nail polygons, including lateral wall and the rolled free edge.
PLATES = [
    [
        1743,
        1744,
        1746,
        2465,
        2466,
        1745,
        1735,
        1736,
        1738,
        2463,
        2464,
        1734,
        1741,
        1742,
        2617,
        2618,
        2615,
        2616,
        1731,
        1733,
        1737,
        1739,
    ],
    [
        1929,
        1930,
        1932,
        2503,
        2504,
        1931,
        1921,
        1922,
        1924,
        2501,
        2502,
        1920,
        1927,
        1928,
        2655,
        2656,
        2653,
        2654,
        1917,
        1919,
        1923,
        1925,
    ],
    [
        2115,
        2116,
        2118,
        2541,
        2542,
        2117,
        2107,
        2108,
        2110,
        2539,
        2540,
        2106,
        2113,
        2114,
        2693,
        2694,
        2691,
        2692,
        2103,
        2105,
        2109,
        2111,
    ],
    [
        2301,
        2302,
        2304,
        2579,
        2580,
        2303,
        2293,
        2294,
        2296,
        2577,
        2578,
        2292,
        2299,
        2300,
        2731,
        2732,
        2729,
        2730,
        2289,
        2291,
        2295,
        2297,
    ],
    [2417, 2418, 2420, 2419, 2409, 2410, 2412, 2408, 2415, 2416, 2405, 2407, 2411, 2413],
]
FREE_EDGE = {
    2615,
    2616,
    2617,
    2618,
    1731,
    1733,
    2653,
    2654,
    2655,
    2656,
    1917,
    1919,
    2691,
    2692,
    2693,
    2694,
    2103,
    2105,
    2729,
    2730,
    2731,
    2732,
    2289,
    2291,
    2405,
    2407,
}
SKIN = np.array([184.0, 127.0, 99.0])


def unit(v):
    return v / np.linalg.norm(v)


def verified(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected MakeHuman source revision: {path.name}")
    return data


def extract(mesh_path, texture_path):
    OUT.mkdir(exist_ok=True)
    vertices, texcoords, faces, face_uv = [], [], [], []
    markers = defaultdict(set)
    group = ""
    for line in verified(mesh_path, OBJ_SHA).decode().splitlines():
        values = line.split()
        if not values:
            continue
        kind = values[0]
        if kind == "v":
            vertices.append([float(c) for c in values[1:]])
        elif kind == "vt":
            texcoords.append([float(c) for c in values[1:]])
        elif kind == "g":
            group = values[1]
        elif kind == "f" and group == "body":
            corners = [q.split("/") for q in values[1:]]
            faces.append([int(q[0]) - 1 for q in corners])
            face_uv.append([int(q[1]) - 1 for q in corners])
        elif kind == "f" and (group.startswith("joint-r-finger-") or group == "joint-r-hand"):
            markers[group].update(int(c.split("/")[0]) - 1 for c in values[1:])
    xyz = np.array(vertices)
    markers = {k: xyz[list(v)].mean(axis=0) for k, v in markers.items()}
    wrist = markers["joint-r-hand"]
    paths = np.array(
        [[markers[f"joint-r-finger-{i}-{j}"] for j in (1, 2, 3, 4)] for i in [2, 3, 4, 5, 1]]
    )
    distal = unit(paths[1, 0] - wrist)
    dorsal = unit(np.cross(paths[3, 0] - paths[0, 0], distal))
    frame = np.stack((np.cross(distal, dorsal), distal, dorsal), axis=1)
    xyz = (xyz - wrist) @ frame * 100
    joints = (paths - wrist) @ frame * 100
    uv = np.array(texcoords)
    selected = [
        i
        for i, face in enumerate(faces)
        if all(0.35 < u[0] < 0.56 and 0.009 < u[1] < 0.198 for u in uv[face_uv[i]])
        and xyz[face, 1].min() > -5
        and np.abs(xyz[face, 0]).max() < 90
    ]
    assert len(selected) == 1598, len(selected)
    verts, remap = np.unique(np.array([faces[i] for i in selected]), return_inverse=True)
    quads = remap.reshape(-1, 4)
    material_ids = np.array(
        [2 if i in FREE_EDGE else int(any(i in nail for nail in PLATES)) for i in selected],
        dtype="u1",
    )
    uv = np.array([uv[face_uv[i]] for i in selected])
    verified(texture_path, SKIN_SHA)
    source = Image.open(texture_path).convert("RGB")
    width, height = source.size
    px = uv * [width, -height] + [0, height]
    lo = np.floor(px.min(axis=(0, 1))).astype(int) - 8
    hi = np.ceil(px.max(axis=(0, 1))).astype(int) + 8
    crop = source.crop((*lo, *hi))
    size = hi - lo
    pixels = px - lo
    hand_v = add_detail(xyz[verts], quads, pixels, material_ids, joints, crop, SKIN, OUT)
    local_uv = pixels / size
    local_uv[:, :, 1] = (1 - local_uv[:, :, 1]) * hand_v
    np.savez_compressed(
        OUT / "hm08-hand.npz",
        points=xyz[verts].astype("f"),
        paths=joints.astype("f"),
        faces=quads.astype("i2"),
        uv=local_uv.astype("f"),
        materials=material_ids,
        hand_v=hand_v,
    )
    print("Exported hand:", len(verts), "vertices,", len(quads), "quads,", size, "texture pixels")


if __name__ == "__main__":
    extract(Path(sys.argv[1]), Path(sys.argv[2]))
