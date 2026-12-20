#!/usr/bin/env python3
"""Convert a high-poly GLB character into a small game-ready GLB.

The source model (silide.glb) is a ~1.4M triangle Tripo scan. This script
clusters vertices to a low-poly mesh, keeps the base colour texture, bakes a
simple directional shade into COLOR_0, and writes a single-mesh GLB that
Raylib can load quickly. The result is centred with its feet at y = 0.
"""
import io
import json
import math
import struct
import sys

import numpy as np
from PIL import Image

SCALE = 1.8
CELL = 0.016
UV_BINS = 6
TEXTURE_SIZE = 1024
LIGHT = np.array([0.35, 0.85, 0.40], dtype=np.float32)
LIGHT /= np.linalg.norm(LIGHT)


def read_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<III", data, 0)
    if magic != 0x46546C67 or version != 2:
        raise ValueError("not a glTF 2.0 binary")
    offset = 12
    chunks = []
    while offset < length:
        chunk_len, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        chunks.append((chunk_type, data[offset:offset + chunk_len]))
        offset += chunk_len
    gltf = json.loads(chunks[0][1].decode("utf-8"))
    binary = chunks[1][1]
    return gltf, binary


def accessor(gltf, binary, index):
    acc = gltf["accessors"][index]
    view = gltf["bufferViews"][acc["bufferView"]]
    dtype = {5120: np.int8, 5121: np.uint8, 5122: np.int16,
             5123: np.uint16, 5125: np.uint32, 5126: np.float32}[acc["componentType"]]
    components = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    values = np.frombuffer(binary, dtype=dtype,
                           count=acc["count"] * components,
                           offset=start)
    if components > 1:
        values = values.reshape(-1, components)
    return values.astype(np.float32 if dtype == np.float32 else np.int64)


def pad4(data, fill=b"\0"):
    return data + fill * (-len(data) % 4)


def add_view(blob, data, target=None):
    while len(blob) % 4:
        blob += b"\0"
    view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)}
    if target is not None:
        view["target"] = target
    blob += data
    return view, blob


def build_glb(path, positions, normals, uvs, colors, indices, png_bytes):
    blob = bytearray()
    views = []
    accessors = []

    def float_accessor(array, typ, components, normalized=False, minmax=False):
        view, _ = add_view(blob, array.tobytes(), 34962)
        views.append(view)
        acc = {"bufferView": len(views) - 1,
               "componentType": 5126,
               "count": len(array),
               "type": typ}
        if minmax:
            acc["min"] = array.min(axis=0).tolist()
            acc["max"] = array.max(axis=0).tolist()
        if normalized:
            acc["normalized"] = True
        accessors.append(acc)
        return len(accessors) - 1

    pos_acc = float_accessor(positions.astype(np.float32), "VEC3", 3, minmax=True)
    nrm_acc = float_accessor(normals.astype(np.float32), "VEC3", 3)
    uv_acc = float_accessor(uvs.astype(np.float32), "VEC2", 2)
    col_acc = float_accessor(colors.astype(np.float32), "VEC4", 4)

    idx = indices.astype(np.uint16 if len(positions) < 65536 else np.uint32)
    view, _ = add_view(blob, idx.tobytes(), 34963)
    views.append(view)
    accessors.append({"bufferView": len(views) - 1,
                      "componentType": 5123 if idx.dtype == np.uint16 else 5125,
                      "count": int(idx.size),
                      "type": "SCALAR"})

    view, _ = add_view(blob, png_bytes)
    views.append(view)
    image_view = len(views) - 1

    gltf = {
        "asset": {"version": "2.0", "generator": "magnetar glb_to_character.py"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": "Character"}],
        "meshes": [{
            "name": "Character",
            "primitives": [{
                "attributes": {"POSITION": pos_acc, "NORMAL": nrm_acc,
                               "TEXCOORD_0": uv_acc, "COLOR_0": col_acc},
                "indices": len(accessors) - 1,
                "material": 0,
                "mode": 4,
            }],
        }],
        "materials": [{
            "name": "Character",
            "pbrMetallicRoughness": {
                "baseColorTexture": {"index": 0, "texCoord": 0},
                "metallicFactor": 0.0,
                "roughnessFactor": 0.9,
            },
            "doubleSided": False,
        }],
        "textures": [{"sampler": 0, "source": 0}],
        "images": [{"name": "BaseColor", "mimeType": "image/png",
                    "bufferView": image_view}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987,
                      "wrapS": 10497, "wrapT": 10497}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": len(blob)}],
    }

    json_bytes = pad4(json.dumps(gltf, separators=(",", ":")).encode("utf-8"), b" ")
    bin_bytes = pad4(bytes(blob))
    total = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
    with open(path, "wb") as out:
        out.write(struct.pack("<III", 0x46546C67, 2, total))
        out.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        out.write(json_bytes)
        out.write(struct.pack("<II", len(bin_bytes), 0x004E4942))
        out.write(bin_bytes)


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "silide.glb"
    dst = sys.argv[2] if len(sys.argv) > 2 else "game/assets/character.glb"
    gltf, binary = read_glb(src)

    prim = gltf["meshes"][0]["primitives"][0]
    attrs = prim["attributes"]
    positions = accessor(gltf, binary, attrs["POSITION"])
    normals = accessor(gltf, binary, attrs["NORMAL"])
    uvs = accessor(gltf, binary, attrs["TEXCOORD_0"])
    indices = accessor(gltf, binary, prim["indices"]).reshape(-1, 3).astype(np.int64)

    node_scale = 1.0
    for node in gltf.get("nodes", []):
        if node.get("mesh") == 0 and "scale" in node:
            node_scale = float(node["scale"][0])
            break
    positions = positions * node_scale
    positions[:, 1] += 0.5 * node_scale

    mat = gltf["materials"][prim.get("material", 0)]
    tex_index = mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image_index = gltf["textures"][tex_index]["source"]
    image = gltf["images"][image_index]
    view = gltf["bufferViews"][image["bufferView"]]
    start = view.get("byteOffset", 0)
    png = binary[start:start + view["byteLength"]]
    texture = Image.open(io.BytesIO(png)).convert("RGB")
    texture.thumbnail((TEXTURE_SIZE, TEXTURE_SIZE), Image.LANCZOS)
    out = io.BytesIO()
    texture.save(out, format="PNG", optimize=True)
    png = out.getvalue()

    keys = np.column_stack([
        np.floor(positions[:, 0] / CELL),
        np.floor(positions[:, 1] / CELL),
        np.floor(positions[:, 2] / CELL),
        np.floor((uvs[:, 0] % 1.0) * UV_BINS),
        np.floor((uvs[:, 1] % 1.0) * UV_BINS),
    ]).astype(np.int64)
    _, inverse = np.unique(keys, axis=0, return_inverse=True)
    count = int(inverse.max()) + 1

    sums = np.zeros((count, 3), dtype=np.float64)
    np.add.at(sums, inverse, positions)
    norm_sums = np.zeros((count, 3), dtype=np.float64)
    np.add.at(norm_sums, inverse, normals)
    uv_sums = np.zeros((count, 2), dtype=np.float64)
    np.add.at(uv_sums, inverse, uvs)
    counts = np.bincount(inverse, minlength=count).astype(np.float64)

    new_pos = sums / counts[:, None]
    new_norm = norm_sums / counts[:, None]
    lengths = np.linalg.norm(new_norm, axis=1)
    lengths[lengths < 1e-8] = 1.0
    new_norm /= lengths[:, None]
    new_uv = uv_sums / counts[:, None]

    remapped = inverse[indices]
    keep = ((remapped[:, 0] != remapped[:, 1])
            & (remapped[:, 1] != remapped[:, 2])
            & (remapped[:, 0] != remapped[:, 2]))
    tris = np.unique(np.sort(remapped[keep], axis=1), axis=0)

    used = np.unique(tris)
    compact = np.full(count, -1, dtype=np.int64)
    compact[used] = np.arange(len(used))
    tris = compact[tris]
    new_pos = new_pos[used]
    new_norm = new_norm[used]
    new_uv = new_uv[used]

    shade = 0.62 + 0.38 * np.clip(new_norm @ LIGHT, 0.0, 1.0)
    colors = np.column_stack([shade, shade, shade, np.ones_like(shade)])

    if len(new_pos) >= 65536:
        raise SystemExit("decimated mesh still has too many vertices: %d"
                         % len(new_pos))

    build_glb(dst, new_pos, new_norm, new_uv, colors,
              tris.reshape(-1), png)
    print("wrote %s: %d verts, %d tris, texture %s"
          % (dst, len(new_pos), len(tris), texture.size))


if __name__ == "__main__":
    main()
