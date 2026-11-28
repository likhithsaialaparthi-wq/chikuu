"""Fast front-silhouette check of a puppet GLB against the picture's cutout (no browser, ~2 s).

    python tools3d/fit/glb_silhouette.py [model.glb] [--fill 0.12] [--out diff.png]

Mirrors compare_front.py / puppet3d.html #compare: rest pose (closed mouth skipped), perspective camera fov 20 deg
framed so the BARE meshes' projected bbox spans rows 39..959 with its x-centre at col 512. Each furry mesh is drawn
pushed out along its normals by FILL x extras.fur (where the shell fur's visible outline sits). Prints the IoU and
per-band row-extent differences; writes a diff picture (grey = both, red = picture only, blue = render only).
"""
import argparse
import json
import pathlib
import struct

import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[2]
CUT = ROOT / "art/surya/3d/surya_1_front_cutout.png"
GLB = ROOT / "art/surya/3d/model/surya_prim.glb"
OUT = ROOT / "tools3d/.scratch/silhouette_diff.png"
CTYPE = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def read_glb(path):
    data = open(path, "rb").read()
    off, gltf, binchunk = 12, None, b""
    while off < len(data):
        clen, ctype = struct.unpack_from("<I4s", data, off)
        chunk = data[off + 8: off + 8 + clen]
        if ctype == b"JSON":
            gltf = json.loads(chunk.decode("utf-8"))
        elif ctype == b"BIN\x00":
            binchunk = chunk
        off += 8 + clen
    return gltf, binchunk


def accessor(gltf, binchunk, i):
    a = gltf["accessors"][i]
    bv = gltf["bufferViews"][a["bufferView"]]
    dt, n = np.dtype(CTYPE[a["componentType"]]), NCOMP[a["type"]]
    start = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", dt.itemsize * n)
    raw = np.frombuffer(binchunk, np.uint8, count=stride * (a["count"] - 1) + dt.itemsize * n, offset=start)
    rows = np.lib.stride_tricks.as_strided(raw, (a["count"], dt.itemsize * n), (stride, 1))
    return np.ascontiguousarray(rows).view(dt).reshape(a["count"], n).squeeze()


def trs(node):
    if "matrix" in node:
        return np.array(node["matrix"], float).reshape(4, 4).T
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    R = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                  [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                  [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
    M = np.eye(4)
    M[:3, :3] = R * np.array(node.get("scale", [1, 1, 1]))[None, :]
    M[:3, 3] = node.get("translation", [0, 0, 0])
    return M


def meshes(path, fill, poses=None):
    """[(name, bare world verts, outer world verts, triangles)] in the rest pose (or poses: node -> extra 4x4)."""
    gltf, binchunk = read_glb(path)
    nodes = gltf["nodes"]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    out = []
    for i, nd in enumerate(nodes):
        if "mesh" not in nd:
            continue
        M, j, hidden = np.eye(4), i, False
        while j is not None:
            L = trs(nodes[j])
            if poses and nodes[j].get("name") in poses:
                L = L @ poses[nodes[j]["name"]]
            if nodes[j].get("scale", [1, 1, 1])[1] < 0.05:
                hidden = True
            M = L @ M
            j = parent.get(j)
        if hidden:
            continue
        mesh = gltf["meshes"][nd["mesh"]]
        fur = nd.get("extras", {}).get("fur", mesh.get("extras", {}).get("fur", 0.0))
        for prim in mesh["primitives"]:
            P = accessor(gltf, binchunk, prim["attributes"]["POSITION"]).astype(float)
            N = accessor(gltf, binchunk, prim["attributes"]["NORMAL"]).astype(float)
            T = accessor(gltf, binchunk, prim["indices"]).reshape(-1, 3)
            W = lambda p: p @ M[:3, :3].T + M[:3, 3]
            Nw = N @ np.linalg.inv(M[:3, :3])
            Nw /= np.linalg.norm(Nw, axis=1, keepdims=True)
            out.append((nd.get("name", "?"), W(P), W(P) + Nw * fill * fur, T))
    return out


def frame(pts, iters=10):
    """Camera (cx, cy, d) like puppet3d.html frameCompare."""
    d, cy, cx = 3.2, 0.5, 0.0
    t = np.tan(np.radians(10))
    for _ in range(iters):
        px, py = project(pts, cx, cy, d)
        top, bot, mid = py.min(), py.max(), (px.min() + px.max()) / 2
        per = 2 * d * t / 1024
        d *= (bot - top) / 920
        cy -= ((bot + top) / 2 - 499) * per
        cx += (mid - 512) * per
    return cx, cy, d


def project(p, cx, cy, d):
    t = np.tan(np.radians(10))
    z = d - p[:, 2]
    return 512 + (p[:, 0] - cx) / z / t * 512, 512 - (p[:, 1] - cy) / z / t * 512


def render(parts, cam, ss=2, exclude=()):
    img = Image.new("L", (1024 * ss, 1024 * ss), 0)
    dr = ImageDraw.Draw(img)
    for name, _, outer, T in parts:
        if any(name.startswith(e) for e in exclude):
            continue
        px, py = project(outer, *cam)
        q = np.stack([px, py], 1) * ss
        for a, b, c in T:
            dr.polygon([tuple(q[a]), tuple(q[b]), tuple(q[c])], fill=255)
    return np.asarray(img.resize((1024, 1024), Image.BILINEAR)) > 127


def report(ref, ren):
    iou = (ref & ren).sum() / (ref | ren).sum()
    print(f"IoU {iou:.4f}   picture-only px {int((ref & ~ren).sum())}, render-only px {int((ren & ~ref).sum())}")
    bands = [(39, 270, "ears"), (270, 520, "head"), (520, 575, "scarf"), (575, 800, "body+arms"),
             (800, 895, "legs"), (895, 960, "feet")]
    for r0, r1, nm in bands:
        a, b = ref[r0:r1], ren[r0:r1]
        print(f"  {nm:<10} rows {r0}-{r1}: picture-only {int((a & ~b).sum()):6d}  render-only {int((b & ~a).sum()):6d}")
    return iou


def row_extents(m, rows):
    out = []
    for r in rows:
        xs = np.nonzero(m[r])[0]
        out.append((xs.min(), xs.max()) if len(xs) else (None, None))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("glb", nargs="?", default=str(GLB))
    ap.add_argument("--fill", type=float, default=0.12)
    ap.add_argument("--out", default=str(OUT))
    ap.add_argument("--rows", default="", help="comma list of rows to print extents for")
    a = ap.parse_args()
    parts = meshes(a.glb, a.fill)
    cam = frame(np.vstack([p[1] for p in parts]))
    ren = render(parts, cam)
    ref = np.asarray(Image.open(CUT).convert("RGBA"))[..., 3] > 128
    report(ref, ren)
    if a.rows:
        rows = [int(r) for r in a.rows.split(",")]
        for r, e1, e2 in zip(rows, row_extents(ref, rows), row_extents(ren, rows)):
            print(f"  row {r}: picture {e1}  render {e2}")
    rgb = np.full(ref.shape + (3,), 255, np.uint8)
    rgb[ref & ren] = (170, 170, 170)
    rgb[ref & ~ren] = (220, 40, 40)
    rgb[ren & ~ref] = (40, 80, 230)
    pathlib.Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgb).save(a.out)
    print("wrote", a.out)


if __name__ == "__main__":
    main()
