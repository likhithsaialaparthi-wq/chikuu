"""Build a real 3D model of a character from a few views, on a normal PC, with no AI and no GPU.

Method ("visual hull" + photo projection):
  1. Cut the character's outline (silhouette) out of each view.
  2. Start from a solid block of voxels and carve away everything outside the outline in every view.
  3. Smooth the block and turn it into a triangle surface (marching cubes).
  4. Phone version: simplify the surface, unwrap it (xatlas) and paint a texture image where every texel takes
     the colour from the view that sees it best (visibility-checked). Mirrored views cover the unseen side.
  5. Save a GLB (works in browsers, Flutter, Android).

    python hull3d.py <views folder> <out.glb> [--step 4] [--faces 20000] [--texture 1024]
    python hull3d.py <views folder> <out.glb> --faces 0          (full detail, vertex colours, heavy)

World axes: X to the character's left (image right in the front view), Y up (feet at 0), Z toward the
front camera (the character faces +Z). The saved model is 1 unit tall.
"""
import argparse
import math
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree
from skimage import measure
import trimesh

VIEWS = {
    # name: (file, azimuth of the camera in degrees: 0 = front, 90 = the character's right side)
    "front": ("surya_1_front.png", 0),
    "three_quarter": ("surya_4_three_quarter.png", 45),
    "side": ("surya_2_side.png", 90),
    "back": ("surya_3_back.png", 180),
}


def load_view(path):
    rgb = np.asarray(Image.open(path).convert("RGB")).astype(np.float32)
    bg = rgb[5:40, 5:40].reshape(-1, 3).mean(0)
    mask = np.sqrt(((rgb - bg) ** 2).sum(-1)) > 30
    lab, n = ndimage.label(mask)
    if n > 1:
        sizes = ndimage.sum(mask, lab, range(1, n + 1))
        mask = lab == (1 + int(np.argmax(sizes)))
    mask = ndimage.binary_fill_holes(mask)
    ys, _ = np.nonzero(mask)
    top, bot = ys.min(), ys.max()
    row = top + int(0.45 * (bot - top))          # head row: the most stable centre across views
    cols = np.nonzero(mask[row])[0]
    return {"rgb": rgb, "mask": mask, "top": top, "bot": bot, "centre": (cols.min() + cols.max()) / 2.0}


def horiz(az_deg, X, Z):
    a = math.radians(az_deg)
    return X * math.cos(a) + Z * math.sin(a)


def project(view, az_deg, X, Y, Z, front_h):
    """World → pixel (u, v) for an orthographic camera at azimuth az."""
    s = (view["bot"] - view["top"]) / front_h
    return view["centre"] + horiz(az_deg, X, Z) * s, view["bot"] - Y * s


def cam_dir(az_deg):
    a = math.radians(az_deg)
    return np.array([-math.sin(a), 0.0, math.cos(a)])


class Painter:
    """Colours any surface points from the views, with visibility from depth buffers of the full-detail surface."""

    CELL = 3.0

    def __init__(self, views, front_h, surface_pts):
        self.views, self.front_h = views, front_h
        self.cams = []
        for k, (_, az) in VIEWS.items():
            self.cams.append((k, az, False))
            if az not in (0, 180):
                self.cams.append((k, -az, True))   # mirrored: the left side looks like the right side
        self.buffers = {}
        for k, az, _ in self.cams:
            d = cam_dir(az)
            U = horiz(az, surface_pts[:, 0], surface_pts[:, 2])
            depth = surface_pts @ d
            cu = np.floor((U + 2000) / self.CELL).astype(np.int64)
            cv = np.floor((surface_pts[:, 1] + 50) / self.CELL).astype(np.int64)
            key = cu * 4096 + cv
            best = np.full(key.max() + 1, -np.inf)
            np.maximum.at(best, key, depth)
            self.buffers[az] = best

    def paint(self, P, N, sharpness=4, only=None):
        """only: optional set of view names allowed to paint these points (e.g. arms: front/back only)."""
        acc = np.zeros((len(P), 3))
        wsum = np.zeros(len(P))
        for k, az, mirrored in self.cams:
            if only is not None and k not in only:
                continue
            v = self.views[k]
            d = cam_dir(az)
            Xs = -P[:, 0] if mirrored else P[:, 0]
            u, vv = project(v, VIEWS[k][1], Xs, P[:, 1], P[:, 2], self.front_h)
            ui = np.clip(np.round(u).astype(int), 0, v["rgb"].shape[1] - 1)
            vi = np.clip(np.round(vv).astype(int), 0, v["rgb"].shape[0] - 1)
            U = horiz(az, P[:, 0], P[:, 2])
            cu = np.floor((U + 2000) / self.CELL).astype(np.int64)
            cv = np.floor((P[:, 1] + 50) / self.CELL).astype(np.int64)
            key = np.clip(cu * 4096 + cv, 0, len(self.buffers[az]) - 1)
            visible = (P @ d) >= self.buffers[az][key] - 8.0
            w = np.clip(N @ d, 0, None) ** sharpness * visible * v["mask"][vi, ui]
            if mirrored:
                w *= 0.9
            acc += w[:, None] * v["rgb"][vi, ui]
            wsum += w
        seen = wsum > 1e-6
        out = np.zeros((len(P), 3))
        out[seen] = acc[seen] / wsum[seen, None]
        if (~seen).any() and seen.any():
            out[~seen] = out[seen][cKDTree(P[seen]).query(P[~seen])[1]]
        return out, seen.mean()


def carve(views, front_h, step, tolerance, carve_list):
    inside, xs, ys, zs = carve_volume(views, front_h, step, tolerance, carve_list)
    return volume_to_mesh(inside, xs, ys, zs, step)


def volume_to_mesh(inside, xs, ys, zs, step, sigma=1.0):
    vol = ndimage.gaussian_filter(inside.astype(np.float32), sigma=sigma)
    verts, faces, _, _ = measure.marching_cubes(vol, level=0.5, spacing=(step, step, step))
    verts += np.array([xs[0], ys[0], zs[0]])
    mesh = trimesh.Trimesh(verts, faces[:, ::-1], process=True)
    mesh = max(mesh.split(only_watertight=False), key=lambda p: len(p.faces))
    mesh.fix_normals()
    if (((mesh.vertices - mesh.vertices.mean(0)) * mesh.vertex_normals).sum(1)).mean() < 0:
        mesh.invert()
    return mesh


def carve_volume(views, front_h, step, tolerance, carve_list):
    front = views["front"]
    cols = np.nonzero(front["mask"].any(0))[0]
    half_w = max(front["centre"] - cols.min(), cols.max() - front["centre"]) + 10
    xs = np.arange(-half_w, half_w + step, step)
    ys = np.arange(-step, front_h + 2 * step, step)
    zs = np.arange(-260, 260 + step, step)
    X, Y, Z = np.meshgrid(xs, ys, zs, indexing="ij")
    inside = np.ones(X.shape, dtype=bool)
    print(f"grid {X.shape} = {inside.size / 1e6:.1f} M voxels")
    for k in carve_list:
        v = views[k]
        m = ndimage.binary_dilation(v["mask"], iterations=tolerance) if tolerance else v["mask"]
        u, vv = project(v, VIEWS[k][1], X, Y, Z, front_h)
        ui, vi = np.round(u).astype(int), np.round(vv).astype(int)
        ok = (ui >= 0) & (ui < m.shape[1]) & (vi >= 0) & (vi < m.shape[0])
        hit = np.zeros(X.shape, dtype=bool)
        hit[ok] = m[vi[ok], ui[ok]]
        inside &= hit
        print(f"  carved with {k:14s}: {inside.mean() * 100:.1f}% of block left")
    return inside, xs, ys, zs


def bake_texture(mesh, painter, size, **paint_kw):
    """Unwrap the light mesh and paint each texel from the views."""
    import xatlas
    atlas = xatlas.Atlas()
    atlas.add_mesh(mesh.vertices.astype(np.float32), mesh.faces.astype(np.uint32))
    pack = xatlas.PackOptions()
    pack.padding, pack.resolution = 4, size      # texels between charts so mipmaps do not bleed across seams
    atlas.generate(pack_options=pack)
    if atlas.atlas_count != 1:
        raise RuntimeError(f"xatlas made {atlas.atlas_count} atlases; expected one")
    vmap, idx, uvs = atlas[0]
    V = mesh.vertices[vmap]
    Nv = mesh.vertex_normals[vmap]
    tex_pos, tex_nrm, tex_px = [], [], []
    uvp = uvs * (size - 1)
    for tri in idx:
        a, b, c = uvp[tri]
        x0, y0 = np.floor(np.minimum(np.minimum(a, b), c)).astype(int)
        x1, y1 = np.ceil(np.maximum(np.maximum(a, b), c)).astype(int)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        pts = np.stack([gx.ravel() + 0.0, gy.ravel() + 0.0], 1)
        v0, v1 = b - a, c - a
        den = v0[0] * v1[1] - v1[0] * v0[1]
        if abs(den) < 1e-12:
            continue
        p = pts - a
        l1 = (p[:, 0] * v1[1] - v1[0] * p[:, 1]) / den
        l2 = (v0[0] * p[:, 1] - p[:, 0] * v0[1]) / den
        l0 = 1 - l1 - l2
        inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not inside.any():
            continue
        L = np.stack([l0, l1, l2], 1)[inside]
        tex_pos.append(L @ V[tri])
        tex_nrm.append(L @ Nv[tri])
        tex_px.append(pts[inside].astype(int))
    P = np.concatenate(tex_pos)
    N = np.concatenate(tex_nrm)
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
    px = np.concatenate(tex_px)
    colours, seen = painter.paint(P, N, **paint_kw)
    img = np.zeros((size, size, 3), np.float32)
    filled = np.zeros((size, size), bool)
    img[px[:, 1], px[:, 0]] = colours
    filled[px[:, 1], px[:, 0]] = True
    # grow colours into the empty gutters so texture filtering never shows black seams
    _, (iy, ix) = ndimage.distance_transform_edt(~filled, return_indices=True)
    img = img[iy, ix]
    img = np.flipud(img)                       # glTF texture v goes downward
    uv_out = uvs.copy()
    print(f"texture {size}px: {filled.mean() * 100:.0f}% used, {seen * 100:.0f}% painted directly")
    tex = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    out = trimesh.Trimesh(V, idx, process=False)
    out.visual = trimesh.visual.TextureVisuals(
        uv=uv_out,
        material=trimesh.visual.material.PBRMaterial(baseColorTexture=tex, metallicFactor=0.0, roughnessFactor=1.0))
    return out, tex


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("views")
    ap.add_argument("out")
    ap.add_argument("--step", type=float, default=4.0, help="voxel size in front-view pixels (smaller = finer, slower)")
    ap.add_argument("--tolerance", type=int, default=3, help="pixels of outline growth to forgive small view mismatches")
    ap.add_argument("--faces", type=int, default=20000, help="triangles in the phone version (0 = full detail, vertex colours)")
    ap.add_argument("--texture", type=int, default=1024, help="texture size for the phone version")
    ap.add_argument("--carve", default="front,side,back,three_quarter")
    args = ap.parse_args()

    views = {k: load_view(Path(args.views) / f) for k, (f, _) in VIEWS.items()}
    front_h = float(views["front"]["bot"] - views["front"]["top"])
    full = carve(views, front_h, args.step, args.tolerance, args.carve.split(","))
    print(f"full surface: {len(full.faces)} triangles")
    painter = Painter(views, front_h, full.vertices)

    if args.faces:
        light = full.simplify_quadric_decimation(face_count=args.faces)
        light.fix_normals()
        if (((light.vertices - light.vertices.mean(0)) * light.vertex_normals).sum(1)).mean() < 0:
            light.invert()
        print(f"phone surface: {len(light.faces)} triangles")
        mesh, tex = bake_texture(light, painter, args.texture)
    else:
        colours, seen = painter.paint(full.vertices, full.vertex_normals)
        print(f"vertex colours: {seen * 100:.0f}% painted directly")
        lin = 255.0 * (np.clip(colours, 0, 255) / 255.0) ** 2.2    # glTF vertex colours are linear
        rgba = np.concatenate([lin, np.full((len(lin), 1), 255)], 1).round().astype(np.uint8)
        mesh = full
        mesh.visual = trimesh.visual.ColorVisuals(mesh, vertex_colors=rgba)

    mesh.vertices = mesh.vertices / front_h        # 1 unit tall, feet at 0
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    mesh.export(out, include_normals=True)
    print(f"saved {out} ({out.stat().st_size // 1024} KB, {len(mesh.faces)} triangles)")


if __name__ == "__main__":
    main()
