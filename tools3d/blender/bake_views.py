"""Bakes the Gemini reference views onto the Surya GLB, so the model's base colour IS the picture's fur.

  blender -b --factory-startup --python tools3d/blender/bake_views.py -- <in.glb> <out.glb> [--size 2048] [--lit] [--only armR]
                                                                        [--quality 82] [--debug DIR] [--keep-spots]

Works on whatever GLB build_surya.py produced: every mesh whose material is `plush` gets a fresh atlas UV
(Smart UV Project, one shared atlas), then each reference picture in art/surya/3d/ is projected onto it
orthographically. Per texel the views are blended by visibility (z-buffer of ALL meshes from that view), facing
(dot(normal, view)^3) and a per-view priority (front and back first). Picture pixels that are background, or
that show something the model has as its own mesh (eyes, nose, scarf, arm bands: recognised by colour), are not
used. The muzzle mesh gets a clean cream picture of its own: the front picture with nose, mouth line and
everything that is not cream painted over from the surrounding cream fur (the model has its own nose and smile). Texels no view sees well get the smoothed colour of the nearest seen fur in 3D times a tiling fur-detail
patch cut from the back picture. Vertex colours are removed (the picture carries belly, blush, ear tips), and
small dark blotches are repainted from the fur around them (remove_dark_spots; --keep-spots skips it); the plush material becomes unlit (--lit keeps it lit): the picture's own soft shading carries the look.

--only NODE bakes just the plush meshes under that node (a trial on one part): they get their own material
`plush_baked`, everything else keeps the build's material, UVs and vertex colours.

Node names, hierarchy, transforms and extras (fur lengths) are checked to be unchanged after the round trip.
Model space (glTF): y up, feet at y=0, height 1.0, faces +z, x>0 = the character's left = picture right.
"""
import json
import math
import os
import struct
import sys

import bpy
import numpy as np
from mathutils import kdtree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ART = os.path.join(ROOT, "art", "surya", "3d")

# One entry per projected view. az: camera azimuth in degrees (0 = in front, -90 = at the character's right side,
# 180 = behind); scale: picture pixels per model unit; cx: picture column of x=0 (or z=0); row0: picture row of y=0.
# fit: which of (az, scale, cx, row0) to refine against the picture's silhouette. reject: picture boxes
# (x0, y0, x1, y1) never used (side: the picture's arm hangs down over the flank, the model's arm sticks out).
# power: exponent on dot(normal, view); the front view gets 1 and a high priority so it wins wherever it sees.
VIEWS = [
    dict(name="front", file="surya_1_front.png", cutout="surya_1_front_cutout.png", az=0.0, scale=919.0, cx=511.5,
         row0=958.0, prio=3.0, power=1.0, fit=(), reject=[(405, 535, 488, 655)]),   # the scarf tail and its (white) fringe threads
    dict(name="back", file="surya_3_back.png", az=180.0, scale=915.0, cx=511.0, row0=955.0, prio=1.0,
         fit=("cx", "row0", "scale"), reject=[]),
    dict(name="side", file="surya_2_side.png", az=-90.0, scale=937.0, cx=515.0, row0=962.0, prio=0.6,
         fit=(), reject=[(436, 540, 562, 765)]),
    dict(name="side_mirror", file="surya_2_side.png", flip=True, az=90.0, scale=937.0, cx=1023 - 515.0, row0=962.0,
         prio=0.6, fit=(), reject=[(1023 - 562, 540, 1023 - 436, 765)]),
    dict(name="three_quarter", file="surya_4_three_quarter.png", az=-40.0, scale=933.0, cx=515.0, row0=962.0,
         prio=0.3, fit=("az", "scale", "cx", "row0"), reject=[]),
]
BANDS = [(0.1956, 0.3759), (0.2737, 0.3251)]   # elbow and wrist band centres (x, y) measured on the front picture
FACING_POWER = 3.0
FRONT_OWN = 0.40           # texels facing the front camera more than about this (dot of normal and view) take no other view
ARM_X, ARM_Y = 0.15, 0.45  # |x| beyond the body's side and y below the scarf: the arms and paws
# Dark-spot cleanup (remove_dark_spots): fur whose smoothed lightness falls below SPOT_RATIO[1]..[0] of the fur
# around it (median over about +-2.5 SPOT_VOX in 3D) is a blotch from a projection seam, a metal band or the scarf's
# smear, not shading: it is repainted from the surrounding fur. Large soft shading is wider than that and stays.
SPOT_VOX = 0.012
SPOT_RATIO = (0.86, 0.74)
DEPTH_TOL = 0.008          # model units a texel may sit behind the z-buffer and still count as seen
DETAIL_BOX = (410, 300, 610, 460)   # clean fur on the back of the head in surya_3_back.png (x0, y0, x1, y1)


# ---------------------------------------------------------------- small image helpers (numpy only)
def load_rgba(path):
    """Picture as float (H, W, 4) 0..1, row 0 at the top, values as stored (sRGB)."""
    img = bpy.data.images.load(path)
    w, h = img.size
    a = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(a)
    bpy.data.images.remove(img)
    return a.reshape(h, w, 4)[::-1].copy()


def morph(mask, r, grow):
    """Dilate (grow) or erode a boolean mask by r pixels (square)."""
    m = mask if grow else ~mask
    for axis in (0, 1):
        out = m.copy()
        for s in range(1, r + 1):
            a = np.roll(m, s, axis); b = np.roll(m, -s, axis)
            if axis == 0:
                a[:s] = False; b[-s:] = False
            else:
                a[:, :s] = False; b[:, -s:] = False
            out |= a | b
        m = out
    return m if grow else ~m


def box_blur(a, r):
    p = np.pad(a, ((r, r), (r, r)) + ((0, 0),) * (a.ndim - 2), mode="edge").cumsum(0).cumsum(1)
    p = np.pad(p, ((1, 0), (1, 0)) + ((0, 0),) * (a.ndim - 2))
    k = 2 * r + 1
    return (p[k:, k:] - p[:-k, k:] - p[k:, :-k] + p[:-k, :-k]) / (k * k)


def masked_blur(rgb, mask, r, passes=2):
    """Blur that only averages pixels inside `mask`."""
    m = mask.astype(np.float64)
    c = rgb.astype(np.float64) * m[..., None]
    for _ in range(passes):
        c = box_blur(c, r); m = box_blur(m, r)
    return (c / np.maximum(m, 1e-6)[..., None]).astype(np.float32)


def bilinear(img, col, row):
    h, w = img.shape[:2]
    col = np.clip(col, 0, w - 1.001); row = np.clip(row, 0, h - 1.001)
    c0 = np.floor(col).astype(np.int64); r0 = np.floor(row).astype(np.int64)
    fc = (col - c0)[:, None].astype(np.float32); fr = (row - r0)[:, None].astype(np.float32)
    return (img[r0, c0] * (1 - fc) + img[r0, c0 + 1] * fc) * (1 - fr) + (img[r0 + 1, c0] * (1 - fc) + img[r0 + 1, c0 + 1] * fc) * fr


# ---------------------------------------------------------------- GLB json access
def read_glb(path):
    data = open(path, "rb").read()
    n = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + n]), data[20 + n:]


def write_glb(path, gltf, rest):
    js = json.dumps(gltf, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + len(rest)))
        f.write(struct.pack("<I4s", len(js), b"JSON")); f.write(js); f.write(rest)


def node_table(gltf):
    out = {}
    for nd in gltf["nodes"]:
        out[nd.get("name")] = dict(children=sorted(gltf["nodes"][c].get("name") for c in nd.get("children", [])),
                                   extras=nd.get("extras"), t=nd.get("translation", [0, 0, 0]),
                                   r=nd.get("rotation", [0, 0, 0, 1]), s=nd.get("scale", [1, 1, 1]),
                                   mesh=gltf["meshes"][nd["mesh"]].get("name") if "mesh" in nd else None)
    return out


# ---------------------------------------------------------------- geometry
def mesh_arrays(ob):
    """World-space triangles of one object in glTF axes: positions (T,3,3), normals (T,3,3), uvs (T,3,2)."""
    me = ob.data
    me.calc_loop_triangles()
    nl, nv, nt = len(me.loops), len(me.vertices), len(me.loop_triangles)
    co = np.empty(nv * 3, np.float64); me.vertices.foreach_get("co", co)
    vi = np.empty(nl, np.int32); me.loops.foreach_get("vertex_index", vi)
    tl = np.empty(nt * 3, np.int32); me.loop_triangles.foreach_get("loops", tl)
    nr = np.empty(nl * 3, np.float64); me.corner_normals.foreach_get("vector", nr)
    uv = np.zeros(nl * 2, np.float64)
    if me.uv_layers.active:
        me.uv_layers.active.data.foreach_get("uv", uv)
    M = np.array(ob.matrix_world)
    P = co.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
    N = nr.reshape(-1, 3) @ np.linalg.inv(M[:3, :3])
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
    to_gltf = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)
    P, N = to_gltf(P), to_gltf(N)
    return P[vi[tl]].reshape(-1, 3, 3), N[tl].reshape(-1, 3, 3), uv.reshape(-1, 2)[tl].reshape(-1, 3, 2)


def tri_pixels(xy):
    """Pixel centres covered by one 2D triangle: (rows, cols, barycentric (n,3)) or None."""
    x0, y0 = np.floor(xy.min(0) - 0.5).astype(int); x1, y1 = np.ceil(xy.max(0) + 0.5).astype(int)
    (ax, ay), (bx, by), (cx, cy) = xy
    den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
    if abs(den) < 1e-12 or x1 <= x0 or y1 <= y0:
        return None
    gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
    u = ((by - cy) * (gx - cx) + (cx - bx) * (gy - cy)) / den
    v = ((cy - ay) * (gx - cx) + (ax - cx) * (gy - cy)) / den
    w = 1 - u - v
    ok = (u >= -1e-4) & (v >= -1e-4) & (w >= -1e-4)
    if not ok.any():
        return None
    return gy[ok].astype(int), gx[ok].astype(int), np.stack([u[ok], v[ok], w[ok]], 1)


def view_axes(az):
    a = math.radians(az)
    return np.array([math.cos(a), 0.0, -math.sin(a)]), np.array([math.sin(a), 0.0, math.cos(a)])   # right, to camera


def view_project(P, v):
    right, cam = view_axes(v["az"])
    return v["cx"] + v["scale"] * (P @ right), v["row0"] - v["scale"] * P[..., 1], P @ cam


def zbuffer(tris, v, W, H):
    """Nearest depth (largest value along the camera axis) per picture pixel over all triangles."""
    col, row, dep = view_project(tris, v)
    z = np.full((H, W), -np.inf)
    for t in range(len(tris)):
        xy = np.stack([col[t], row[t]], 1)
        if xy[:, 0].max() < 0 or xy[:, 0].min() > W or xy[:, 1].max() < 0 or xy[:, 1].min() > H:
            continue
        hit = tri_pixels(xy)
        if hit is None:
            continue
        r, c, b = hit
        ok = (r >= 0) & (r < H) & (c >= 0) & (c < W)
        r, c, d = r[ok], c[ok], (b[ok] @ dep[t])
        z[r, c] = np.maximum(z[r, c], d)
    return z


def silhouette_iou(pts, v, ref_small, k=4):
    """IoU of the splatted model points with the picture's foreground, at 1/k resolution."""
    col, row, _ = view_project(pts, v)
    h, w = ref_small.shape
    c = np.round(col / k).astype(int); r = np.round(row / k).astype(int)
    ok = (c >= 0) & (c < w) & (r >= 0) & (r < h)
    m = np.zeros((h, w), bool); m[r[ok], c[ok]] = True
    m = morph(morph(m, 1, True), 1, False)
    return (m & ref_small).sum() / max(1, (m | ref_small).sum())


def fit_view(v, pts, fg):
    ref = fg[::4, ::4]
    best = silhouette_iou(pts, v, ref)
    start = best
    steps = dict(az=4.0, scale=8.0, cx=4.0, row0=4.0)
    for _ in range(5):
        for key in v["fit"]:
            for sign in (1, -1):
                while True:
                    trial = dict(v); trial[key] = v[key] + sign * steps[key]
                    s = silhouette_iou(pts, trial, ref)
                    if s <= best + 1e-5:
                        break
                    v[key], best = trial[key], s
        steps = {k: x / 2 for k, x in steps.items()}
    print(f"view {v['name']}: silhouette IoU {start:.3f} -> {best:.3f}  az {v['az']:.1f} scale {v['scale']:.1f} "
          f"cx {v['cx']:.1f} row0 {v['row0']:.1f}")


def prepare_view(v):
    """Loads the picture: rgb, smoothed rgb, and the mask of pixels that may be projected."""
    rgba = load_rgba(os.path.join(ART, v["file"]))
    rgb = rgba[..., :3]
    if v.get("cutout"):
        fg = load_rgba(os.path.join(ART, v["cutout"]))[..., 3] > 0.5
    else:
        bg = np.median(rgb[:40].reshape(-1, 3), 0)
        d = np.abs(rgb - bg).max(-1) * 255; ch = (rgb.max(-1) - rgb.min(-1)) * 255
        fg = ((d > 22) & (ch > 14)) | (d > 60)
        fg = morph(morph(fg, 2, False), 2, True)          # drop specks
    r, g, b = rgb[..., 0] * 255, rgb[..., 1] * 255, rgb[..., 2] * 255
    lum = 0.3 * r + 0.59 * g + 0.11 * b
    if v["name"] == "front":           # clean muzzle picture: only cream fur survives, the rest is repainted from it
        H, W = lum.shape
        yy, xx = np.mgrid[0:H, 0:W]
        soft = box_blur(box_blur(lum.astype(np.float64), 7), 7)
        box = (xx > 405) & (xx < 619) & (yy > 395) & (yy < 512)
        nose = (np.abs(xx - 512) < 36) & (yy > 404) & (yy < 454) & (((g - b) < 16) | ((r - g) > 45))
        line = (xx > 436) & (xx < 588) & (yy > 436) & (yy < 488) & (lum < 0.9 * soft)
        # cream = pale fur (little yellow) inside a round patch on the muzzle, never a rectangle: the box's corners held
        # eye rims, shaded mustard and blush, which showed on the muzzle as straight-edged patches
        ell = ((xx - 512) / 84.0) ** 2 + ((yy - 456) / 56.0) ** 2 < 1
        cream = box & ell & ((r - b) < 0.42 * r) & ~morph(nose | line, 4, True)
        cream = morph(cream, 2, False)
        near, far = masked_blur(rgb, cream, 9, passes=3), masked_blur(rgb, cream, 45, passes=2)
        k = np.clip(box_blur(box_blur(box_blur(cream.astype(np.float64), 9), 9), 9) / 0.05, 0, 1)[..., None].astype(np.float32)
        fillc = near * k + far * (1 - k)          # defined everywhere in the box (under the nose too), soft
        tile = detail_tile()
        det = tile[yy % tile.shape[0], xx % tile.shape[1]][..., None]
        t = box_blur(box_blur(cream.astype(np.float64), 4), 4)[..., None].astype(np.float32)   # feathered
        clean = rgb * t + np.clip(fillc * (1 + 0.6 * (det - 1)), 0, 1) * (1 - t)
        # outside the round patch the muzzle's rim keeps the picture's own face fur, feathered: no hard cream edge
        e = box_blur(box_blur((ell & box).astype(np.float64), 6), 6)[..., None].astype(np.float32)
        v["clean"] = (clean * e + rgb * (1 - e)).astype(np.float32)
    # not fur: scarf reds and pinkish whites, nose, metal bands, eye highlights (green ~ blue); eyes (dark, no colour);
    # bands again (bright, nearly grey)
    notfur = ((g - b) < 14) | ((lum < 70) & ((r - b) < 40)) | ((lum > 150) & ((r - b) < 42))
    # the scarf and its hanging tail (reds), with a wide margin: never painted onto the chest or belly
    scarf = (r - g > 60) & (g - b < 22) & (r > 110)
    notfur = notfur | morph(scarf & fg, 9, True)          # no speck removal: the fringe threads are thin
    if v["name"] == "front":           # the silver arm bands, by position and colour: fur there comes from the neighbours
        H, W = lum.shape
        yy, xx = np.mgrid[0:H, 0:W]
        band = np.zeros((H, W), bool)
        for bx, by in BANDS:
            for sx in (-1, 1):
                d2 = (xx - (v["cx"] + sx * bx * v["scale"])) ** 2 + (yy - (v["row0"] - by * v["scale"])) ** 2
                band |= (d2 < 40 ** 2) & ((r - b) < 0.5 * r)   # grey, bright or dark: fur keeps r - b above half of r
        notfur = notfur | morph(morph(band, 1, False), 6, True)
    valid = morph(fg, 3, False) & ~morph(notfur & fg, 3, True)
    if v.get("flip"):
        rgb, fg, valid = rgb[:, ::-1].copy(), fg[:, ::-1].copy(), valid[:, ::-1].copy()
    # reject boxes: on the front picture only the cloth and its pale threads inside the box go (by colour, grown),
    # the fur around them stays, so no box-shaped patch is left on the chest; the side pictures lose the whole box
    thread = morph(scarf | ((lum > 150) & ((r - b) < 30)), 12, True)
    if v.get("flip"):
        thread = thread[:, ::-1]
    for x0, y0, x1, y1 in v["reject"]:
        sl = (slice(int(y0), int(y1)), slice(int(x0), int(x1)))
        valid[sl] = valid[sl] & ~thread[sl] if v["name"] == "front" else False
    v["rgb"], v["fg"], v["valid"] = rgb, fg, valid
    v["low"] = masked_blur(rgb, valid, 5)


def remove_dark_spots(final, P, N, skip):
    """Repaints small dark blotches of the baked fur from the fur around them; the picture's tone, soft shading and
    fine strands stay. skip: texels never touched nor used (muzzle, ear lining); ear tips and blush (redder) too."""
    lumw = np.array([0.30, 0.59, 0.11])
    lumv = final @ lumw
    red = (final[:, 0] - final[:, 1]) / np.maximum(final[:, 1] - final[:, 2], 0.02)
    ok = np.nonzero(~skip & (red < 0.9) & (lumv > 0.02))[0]
    Pk, Lk, Ck = P[ok], lumv[ok], final[ok]
    ax = np.abs(N[ok]).argmax(1)
    cls = ax * 2 + (N[ok][np.arange(len(ok)), ax] > 0)          # the two faces of a thin part (ears) stay apart
    B = 4096
    offs = np.array([(i, j, k) for i in range(-2, 3) for j in range(-2, 3) for k in range(-2, 3)])
    w_acc = np.zeros(len(ok)); col_acc = np.zeros((len(ok), 3)); med_acc = np.zeros(len(ok))
    shifts = ((0, 0, 0), (0.5, 0.5, 0), (0.5, 0, 0.5), (0, 0.5, 0.5))
    for sh in shifts:
        q = np.floor(Pk / SPOT_VOX + np.asarray(sh)).astype(np.int64) + B // 2
        key = ((q[:, 0] * B + q[:, 1]) * B + q[:, 2]) * 6 + cls
        uniq, inv, cnt = np.unique(key, return_inverse=True, return_counts=True)
        order = np.lexsort((Lk, inv))
        start = np.cumsum(cnt) - cnt
        med = Lk[order][start + cnt // 2]
        vcol = np.stack([np.bincount(inv, Ck[:, k], len(uniq)) for k in range(3)], 1) / cnt[:, None]
        uq = np.stack([uniq // 6 // B // B, uniq // 6 // B % B, uniq // 6 % B], 1); uc = uniq % 6
        nb = np.full((len(uniq), len(offs)), np.nan); nbi = np.zeros((len(uniq), len(offs)), np.int64)
        for j, o in enumerate(offs):
            nq = uq + o
            nk = ((nq[:, 0] * B + nq[:, 1]) * B + nq[:, 2]) * 6 + uc
            idx = np.clip(np.searchsorted(uniq, nk), 0, len(uniq) - 1)
            hit = (uniq[idx] == nk) & (cnt[idx] >= 4)
            nb[hit, j] = med[idx[hit]]; nbi[:, j] = idx
        with np.errstate(all="ignore"):
            ref = np.nanmedian(nb, 1)
        enough = np.isfinite(nb).sum(1) >= 12
        clean = np.isfinite(nb) & (nb >= 0.92 * ref[:, None])            # the neighbours that are not blotched themselves
        rcol = (vcol[nbi] * clean[..., None]).sum(1) / np.maximum(clean.sum(1), 1)[:, None]
        ratio = np.where(enough, med / np.maximum(ref, 1e-4), 1.0)
        u = np.clip((ratio - SPOT_RATIO[1]) / (SPOT_RATIO[0] - SPOT_RATIO[1]), 0, 1)
        wv = 1 - u * u * (3 - 2 * u)
        w_acc += wv[inv]; col_acc += rcol[inv]; med_acc += med[inv]
    w = w_acc / len(shifts); rcol = col_acc / len(shifts); med = med_acc / len(shifts)
    # single dark specks inside clean fur: far below their surroundings
    w = np.maximum(w, np.clip((0.62 - Lk / np.maximum(rcol @ lumw, 1e-4)) / 0.12, 0, 1))
    target = rcol * np.clip(Lk / np.maximum(med, 1e-4), 0.75, 1.3)[:, None]      # surrounding fur x the texel's own strands
    out = final.copy()
    out[ok] = Ck * (1 - w[:, None]) + target * w[:, None]
    print(f"dark spots: {(w > 0.5).sum() / len(final) * 100:.2f}% of texels repainted, {(w > 0.05).sum() / len(final) * 100:.2f}% touched")
    return out


def detail_tile():
    """Tiling fur detail (lightness ratio around 1) cut from the back picture, mirrored so it wraps."""
    rgb = load_rgba(os.path.join(ART, "surya_3_back.png"))[..., :3]
    x0, y0, x1, y1 = DETAIL_BOX
    lum = rgb[..., :3].mean(-1).astype(np.float64)
    d = (lum / np.maximum(box_blur(box_blur(lum, 6), 6), 1e-3))[y0:y1, x0:x1]
    return np.block([[d, d[:, ::-1]], [d[::-1], d[::-1, ::-1]]]).astype(np.float32)


# ---------------------------------------------------------------- main
def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    opts = dict(size=2048, quality=82, debug=None, lit=False, only=None, spots=True)
    pos = []
    i = 0
    while i < len(argv):
        if argv[i] == "--lit":
            opts["lit"] = True
        elif argv[i] == "--keep-spots":
            opts["spots"] = False
        elif argv[i] in ("--size", "--quality", "--debug", "--only"):
            opts[argv[i][2:]] = argv[i + 1] if argv[i] in ("--debug", "--only") else int(argv[i + 1]); i += 1
        else:
            pos.append(argv[i])
        i += 1
    if len(pos) != 2:
        raise SystemExit(__doc__)
    src, dst = (os.path.abspath(p) for p in pos)
    S = opts["size"]
    before = node_table(read_glb(src)[0])

    bpy.ops.object.select_all(action="SELECT"); bpy.ops.object.delete()
    bpy.ops.import_scene.gltf(filepath=src, merge_vertices=True)
    bpy.context.view_layer.update()
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    plush = [o for o in meshes if o.data.materials and o.data.materials[0] and o.data.materials[0].name.split(".")[0] == "plush"]
    if opts["only"]:
        def under(o):
            while o:
                if o.name == opts["only"]:
                    return True
                o = o.parent
            return False
        plush = [o for o in plush if under(o)]
    if not plush:
        raise SystemExit("no mesh uses the `plush` material")
    print(f"{len(meshes)} meshes, {len(plush)} plush")

    # ---- one atlas for all plush meshes
    bpy.ops.object.select_all(action="DESELECT")
    for o in plush:
        o.select_set(True)
    bpy.context.view_layer.objects.active = plush[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(50), island_margin=0.0, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.uv.pack_islands(margin=0.003)
    bpy.ops.object.mode_set(mode="OBJECT")

    # ---- texel -> surface point
    all_tris = np.concatenate([mesh_arrays(o)[0] for o in meshes if min(abs(x) for x in o.matrix_world.to_scale()) > 0.05])
    pos_map = np.zeros((S, S, 3), np.float32); nrm_map = np.zeros((S, S, 3), np.float32); cover = np.zeros((S, S), bool)
    is_muzzle = np.zeros((S, S), bool); no_spot = np.zeros((S, S), bool)
    area3 = area2 = 0.0
    for o in plush:
        P, N, UV = mesh_arrays(o)
        area3 += 0.5 * np.linalg.norm(np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]), axis=1).sum()
        e1, e2 = UV[:, 1] - UV[:, 0], UV[:, 2] - UV[:, 0]
        area2 += 0.5 * np.abs(e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]).sum()
        for t in range(len(P)):
            hit = tri_pixels(UV[t] * S)
            if hit is None:
                continue
            r, c, b = hit
            ok = (r >= 0) & (r < S) & (c >= 0) & (c < S)
            r, c, b = r[ok], c[ok], b[ok]
            pos_map[r, c] = b @ P[t]; nrm_map[r, c] = b @ N[t]; cover[r, c] = True
            if "inner" in o.name or o.name.split(".")[0] == "muzzle":
                no_spot[r, c] = True
            if o.name.split(".")[0] == "muzzle":
                is_muzzle[r, c] = True
    texels_per_unit = S * math.sqrt(area2 / area3)
    print(f"atlas {S} px: {cover.mean() * 100:.0f}% used, {texels_per_unit:.0f} texels per model unit (front picture: 919)")
    rr, cc = np.nonzero(cover)
    P = pos_map[rr, cc].astype(np.float64)
    N = nrm_map[rr, cc].astype(np.float64); N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)

    # ---- project the views
    pts = np.concatenate([all_tris.reshape(-1, 3), all_tris.mean(1), (all_tris + np.roll(all_tris, 1, 1)).reshape(-1, 3) / 2])
    acc = np.zeros((len(P), 3)); acc_low = np.zeros((len(P), 3)); wsum = np.zeros(len(P)); wmax = np.zeros(len(P))
    for v in VIEWS:
        prepare_view(v)
        if v["fit"]:
            fit_view(v, pts, v["fg"])
        H, W = v["fg"].shape
        z = zbuffer(all_tris, v, W, H)
        zf = z.copy()
        for axis in (0, 1):                        # 5x5 max: occluders grow by 2 px
            zf = np.maximum.reduce([np.roll(zf, s, axis) for s in (-2, -1, 0, 1, 2)])
        col, row, dep = view_project(P, v)
        inside = (col >= 1) & (col < W - 2) & (row >= 1) & (row < H - 2)
        ci = np.clip(np.round(col).astype(int), 0, W - 1); ri = np.clip(np.round(row).astype(int), 0, H - 1)
        seen = inside & (dep >= zf[ri, ci] - DEPTH_TOL) & v["valid"][ri, ci]
        facing = np.clip(N @ view_axes(v["az"])[1], 0, 1)
        w = seen * facing ** v.get("power", FACING_POWER)
        if v["name"] == "front":
            g_front = (inside & (dep >= zf[ri, ci] - DEPTH_TOL)) * facing
        else:
            # what faces the front camera is the front picture's or, where that is masked (scarf tail and fringe,
            # arm bands, eyes) or shows background, fur inpainted from its neighbours below: the other pictures
            # have those things elsewhere and painted pale / grey blotches there
            w = w * np.clip((FRONT_OWN - g_front) / 0.15, 0, 1)
        if v["name"] == "three_quarter":      # its arms do not line up with the model's
            w = w * ~((np.abs(P[:, 0]) > ARM_X) & (P[:, 1] < ARM_Y))
        ws = (w * v["prio"]) ** 2                 # squared: narrow blend zones keep the strands crisp
        acc += ws[:, None] * bilinear(v["rgb"], col, row); acc_low += ws[:, None] * bilinear(v["low"], col, row)
        wsum += ws; wmax = np.maximum(wmax, w)
    proj = acc / np.maximum(wsum, 1e-9)[:, None]
    low = acc_low / np.maximum(wsum, 1e-9)[:, None]

    # ---- texels no view sees well: nearest seen fur in 3D (smoothed colour) x tiling fur detail
    good = np.nonzero(wmax > 0.1)[0]
    rng = np.random.default_rng(7)
    sample = good if len(good) <= 150000 else rng.choice(good, 150000, replace=False)
    kd = kdtree.KDTree(len(sample))
    for j, idx in enumerate(sample):
        kd.insert(P[idx], j)
    kd.balance()
    low_s = low[sample]; N_s = N[sample]
    need = np.nonzero(wmax < 0.2)[0]
    base = np.zeros((len(need), 3))
    for j, idx in enumerate(need):
        hits = kd.find_n(P[idx], 12)
        ww = np.array([1.0 / (h[2] * h[2] + 1e-5) for h in hits])
        # fur facing the same way only: the muzzle is not filled from the head skin underneath it
        ww = ww * (np.clip(N_s[[h[1] for h in hits]] @ N[idx], 0, 1) ** 2 + 1e-3)
        base[j] = (low_s[[h[1] for h in hits]] * ww[:, None]).sum(0) / ww.sum()
    tile = detail_tile()
    k = 919.0 / texels_per_unit
    det = tile[(rr[need] * k).astype(int) % tile.shape[0], (cc[need] * k).astype(int) % tile.shape[1]]
    # inpainted holes in what the front picture owns (cloth, bands): half the tile's contrast, they sit in smooth fur
    det = np.where(g_front[need] > FRONT_OWN, 1 + 0.5 * (det - 1), det)
    fill = base * det[:, None]
    t = np.clip((wmax[need] - 0.02) / 0.18, 0, 1); t = (t * t * (3 - 2 * t))[:, None]
    final = proj.copy()
    final[need] = fill * (1 - t) + proj[need] * t
    mz = np.nonzero(is_muzzle[rr, cc])[0]
    if len(mz) and "clean" in VIEWS[0]:
        col, row, _ = view_project(P[mz], VIEWS[0])
        final[mz] = bilinear(VIEWS[0]["clean"], col, row)
        print(f"muzzle: {len(mz)} texels from the clean cream picture")
    if opts["spots"]:
        final = remove_dark_spots(final, P, N, no_spot[rr, cc])
    print(f"filled {len(need) / len(P) * 100:.0f}% of texels from neighbours (never seen: {(wmax <= 0).mean() * 100:.0f}%)")

    # ---- atlas image: pad the islands outward, the rest gets the mean colour
    atlas = np.zeros((S, S, 3), np.float32); atlas[rr, cc] = np.clip(final, 0, 1)
    known = cover.copy()
    for _ in range(12):
        s = np.zeros_like(atlas); n = np.zeros((S, S), np.float32)
        for dr, dc in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            s += np.roll(atlas * known[..., None], (dr, dc), (0, 1)); n += np.roll(known, (dr, dc), (0, 1))
        new = ~known & (n > 0)
        atlas[new] = s[new] / n[new][:, None]; known |= new
    atlas[~known] = atlas[cover].mean(0)
    img = bpy.data.images.new("surya_bake", S, S, alpha=False)
    img.pixels.foreach_set(np.concatenate([atlas, np.ones((S, S, 1), np.float32)], 2).ravel())
    if opts["debug"]:
        os.makedirs(opts["debug"], exist_ok=True)
        img.filepath_raw = os.path.join(os.path.abspath(opts["debug"]), "surya_bake.png"); img.file_format = "PNG"; img.save()
    img.pack()

    # ---- material: the atlas alone (no vertex colours, no detail maps)
    mat = plush[0].data.materials[0]
    if opts["only"]:
        mat = mat.copy(); mat.name = "plush_baked"
        for o in plush:
            o.data.materials[0] = mat
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial"); bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled"); tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    bsdf.inputs["Roughness"].default_value = 1.0; bsdf.inputs["Metallic"].default_value = 0.0
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"]); nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    for o in plush:
        for a in list(o.data.color_attributes):
            o.data.color_attributes.remove(a)

    # ---- export like build_surya.py, then patch the json
    bpy.ops.object.select_all(action="SELECT")
    kw = dict(filepath=dst, export_format="GLB", use_selection=False, export_yup=True,
              export_apply=True, export_texcoords=True, export_normals=True, export_tangents=False,
              export_materials="EXPORT", export_vertex_color="MATERIAL", export_all_vertex_colors=False,
              export_image_format="JPEG", export_jpeg_quality=opts["quality"], export_cameras=False, export_lights=False,
              export_animations=False, export_skins=False, export_morph=False, export_extras=True)
    props = bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    bpy.ops.export_scene.gltf(**{k: x for k, x in kw.items() if k in props})
    gltf, rest = read_glb(dst)
    for m in gltf["materials"]:
        if m.get("name") != mat.name:
            continue
        m.pop("normalTexture", None)
        m["doubleSided"] = True
        m["pbrMetallicRoughness"].update(metallicFactor=0.0, roughnessFactor=1.0)
        if opts["lit"]:
            m.pop("extensions", None)
        else:
            m["extensions"] = {"KHR_materials_unlit": {}}
            gltf["extensionsUsed"] = sorted(set(gltf.get("extensionsUsed", [])) | {"KHR_materials_unlit"})
    write_glb(dst, gltf, rest)

    # ---- the rig must be untouched
    after = node_table(gltf)
    problems = []
    for name, a in before.items():
        b = after.get(name)
        if b is None:
            problems.append(f"node {name} is gone"); continue
        if a["children"] != b["children"] or a["extras"] != b["extras"] or a["mesh"] != b["mesh"]:
            problems.append(f"node {name}: children/extras/mesh changed: {a} -> {b}")
        if any(not np.allclose(a[k], b[k], atol=1e-5) for k in "ts") or not (
                np.allclose(a["r"], b["r"], atol=1e-5) or np.allclose(a["r"], -np.array(b["r"]), atol=1e-5)):
            problems.append(f"node {name}: transform changed")
    problems += [f"new node {n}" for n in after if n not in before]
    size = os.path.getsize(dst)
    print(f"wrote {dst} ({size} bytes); nodes checked: {len(before)}")
    if size > 3 * 1024 * 1024:
        problems.append(f"GLB is {size} bytes, over 3 MB")
    if problems:
        raise SystemExit("bake_views: " + "; ".join(problems))


main()
