"""Post-process a trimesh-written GLB for phones and animation.

  * node "matrix" -> translation / rotation (xyzw) / scale, so glTF animation (TRS) can drive every node;
  * textures re-encoded as JPEG (the art has no alpha);
  * KHR_materials_unlit on every material (the textures already carry the art's shading);
  * doubleSided per mesh name.
"""
import io
import json
import struct

import numpy as np
from PIL import Image
import trimesh


def matrix_to_trs(m):
    M = np.asarray(m, float).reshape(4, 4).T          # glTF stores column-major
    t = M[:3, 3]
    s = np.linalg.norm(M[:3, :3], axis=0)             # node matrices here are rotation @ scale (no shear)
    R = M[:3, :3] / s
    if np.linalg.det(R) < 0:
        s[0], R[:, 0] = -s[0], -R[:, 0]
    R4 = np.eye(4); R4[:3, :3] = R
    w, x, y, z = trimesh.transformations.quaternion_from_matrix(R4)
    return t.tolist(), [x, y, z, w], s.tolist()


def finalize(path, single_sided=(), jpeg_quality=85):
    data = open(path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + jlen])
    blen = struct.unpack_from("<I", data, 20 + jlen)[0]
    binc = data[28 + jlen:28 + jlen + blen]

    for node in gltf.get("nodes", []):
        if "matrix" in node:
            t, r, s = matrix_to_trs(node.pop("matrix"))
            node["translation"], node["rotation"], node["scale"] = t, r, s

    # re-encode images, then rebuild the binary chunk from the buffer views
    views = [binc[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]] for v in gltf["bufferViews"]]
    for img in gltf.get("images", []):
        im = Image.open(io.BytesIO(views[img["bufferView"]])).convert("RGB")
        out = io.BytesIO(); im.save(out, format="JPEG", quality=jpeg_quality, optimize=True)
        views[img["bufferView"]] = out.getvalue()
        img["mimeType"] = "image/jpeg"
    blob = bytearray()
    for v, raw in zip(gltf["bufferViews"], views):
        blob += b"\0" * (-len(blob) % 4)
        v["byteOffset"], v["byteLength"] = len(blob), len(raw)
        blob += raw
    blob += b"\0" * (-len(blob) % 4)
    gltf["buffers"] = [{"byteLength": len(blob)}]

    mats = gltf.get("materials", [])
    for m in mats:
        m.setdefault("extensions", {})["KHR_materials_unlit"] = {}
        m["doubleSided"] = True
    for mesh in gltf.get("meshes", []):         # single-sided only where every user of the material agrees
        for prim in mesh["primitives"]:
            if "material" in prim and mesh.get("name") in single_sided:
                mats[prim["material"]]["_single"] = mats[prim["material"]].get("_single", True)
            elif "material" in prim:
                mats[prim["material"]]["_single"] = False
    for m in mats:
        if m.pop("_single", False):
            m["doubleSided"] = False
    used = set(gltf.get("extensionsUsed", [])) | {"KHR_materials_unlit"}
    gltf["extensionsUsed"] = sorted(used)

    js = json.dumps(gltf, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(blob)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack("<II", len(blob), 0x004E4942)); f.write(bytes(blob))
