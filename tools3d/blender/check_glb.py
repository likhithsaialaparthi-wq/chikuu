"""Check a puppet GLB against the phone budgets and the node names the three.js puppet drives.

    python tools3d/blender/check_glb.py art/surya/3d/model/surya_prim.glb [--verbose]

Plain Python (no dependencies). Checks: required node names present, no node uses `matrix`,
triangles <= 45,000, file <= 3 MB, materials <= 8, at least one material uses KHR_materials_sheen,
every image is JPEG (mimeType and magic bytes) and at most 1024 px on a side.
Exit code 0 when every check passes, 1 otherwise.
"""
import json
import struct
import sys

REQUIRED_NODES = ["body", "head", "earL", "earR", "armL", "armR", "legL", "legR", "tail",
                  "lidL", "lidR", "mouth", "tongue"]
MAX_TRIS = 45000
MAX_BYTES = 3 * 1024 * 1024
MAX_MATERIALS = 8
MAX_IMAGE_PX = 1024


def read_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF" or version != 2:
        raise ValueError("not a glTF 2.0 binary")
    off, gltf, binchunk = 12, None, b""
    while off < length:
        clen, ctype = struct.unpack_from("<I4s", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == b"JSON":
            gltf = json.loads(chunk.decode("utf-8"))
        elif ctype == b"BIN\x00":
            binchunk = chunk
        off += 8 + clen
    return data, gltf, binchunk


def jpeg_size(b):
    """(width, height) from a JPEG's SOF marker, or None."""
    i = 2
    while i + 9 < len(b):
        if b[i] != 0xFF:
            return None
        marker = b[i + 1]
        if marker in (0xD8, 0x01) or 0xD0 <= marker <= 0xD7:
            i += 2
            continue
        seglen = struct.unpack_from(">H", b, i + 2)[0]
        if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
            h, w = struct.unpack_from(">HH", b, i + 5)
            return w, h
        i += 2 + seglen
    return None


def triangles(gltf):
    per_mesh, total = {}, 0
    for mesh in gltf.get("meshes", []):
        n = 0
        for prim in mesh["primitives"]:
            mode = prim.get("mode", 4)
            if "indices" in prim:
                count = gltf["accessors"][prim["indices"]]["count"]
            else:
                count = gltf["accessors"][prim["attributes"]["POSITION"]]["count"]
            n += count // 3 if mode == 4 else max(0, count - 2) if mode in (5, 6) else 0
        per_mesh[mesh.get("name", "?")] = n
        total += n
    # meshes instanced by several nodes count once per node
    uses = {}
    for node in gltf.get("nodes", []):
        if "mesh" in node:
            uses[node["mesh"]] = uses.get(node["mesh"], 0) + 1
    total = sum(per_mesh[gltf["meshes"][m].get("name", "?")] * k for m, k in uses.items())
    return total, per_mesh


def main(argv):
    if not argv:
        raise SystemExit(__doc__)
    path, verbose = argv[0], "--verbose" in argv[1:]
    data, gltf, binchunk = read_glb(path)
    results = []

    def check(name, ok, detail):
        results.append((name, ok, detail))

    names = [n.get("name") for n in gltf.get("nodes", [])]
    missing = [n for n in REQUIRED_NODES if n not in names]
    check("node names", not missing, "missing " + ", ".join(missing) if missing else f"{len(REQUIRED_NODES)} required present")

    with_matrix = [n.get("name", "?") for n in gltf.get("nodes", []) if "matrix" in n]
    check("no matrix nodes", not with_matrix, ", ".join(with_matrix) or "none")

    total, per_mesh = triangles(gltf)
    check("triangles", total <= MAX_TRIS, f"{total} (max {MAX_TRIS})")

    check("file size", len(data) <= MAX_BYTES, f"{len(data) / 1e6:.2f} MB (max {MAX_BYTES / 1048576:.0f} MiB)")

    mats = gltf.get("materials", [])
    check("materials", len(mats) <= MAX_MATERIALS, f"{len(mats)} (max {MAX_MATERIALS})")

    sheen = [m.get("name", "?") for m in mats if "KHR_materials_sheen" in m.get("extensions", {})]
    check("sheen used", bool(sheen), ", ".join(sheen) or "no material has KHR_materials_sheen")

    bad_img = []
    images = gltf.get("images", [])
    for k, img in enumerate(images):
        label = img.get("name", f"image{k}")
        if "bufferView" not in img:
            bad_img.append(f"{label}: external uri")
            continue
        bv = gltf["bufferViews"][img["bufferView"]]
        raw = binchunk[bv.get("byteOffset", 0): bv.get("byteOffset", 0) + bv["byteLength"]]
        size = jpeg_size(raw) if raw[:3] == b"\xff\xd8\xff" else None
        if img.get("mimeType") != "image/jpeg" or size is None:
            bad_img.append(f"{label}: not JPEG ({img.get('mimeType')})")
        elif max(size) > MAX_IMAGE_PX:
            bad_img.append(f"{label}: {size[0]}x{size[1]} > {MAX_IMAGE_PX}")
    check("images JPEG <= 1024 px", not bad_img, "; ".join(bad_img) or f"{len(images)} images ok")

    for name, ok, detail in results:
        print(f"{'PASS' if ok else 'FAIL'}  {name}: {detail}")
    if verbose:
        for name, n in sorted(per_mesh.items(), key=lambda kv: -kv[1]):
            print(f"      {n:6d}  {name}")
    failed = [r for r in results if not r[1]]
    print("ALL CHECKS PASS" if not failed else f"{len(failed)} CHECK(S) FAILED")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
