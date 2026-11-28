"""Build the complete, phone-ready, jointed 3D Surya from the four Gemini views. No AI, no GPU.

    python surya3d.py <views folder> <out.glb> [--faces 24000] [--step 4]

Pipeline
  1. Carve the body from the outlines of all four views (visual hull, see hull3d.py).
  2. Replace the arms with round tubes traced from the front outline (the side view shows the arms hanging,
     so carving alone makes them flat). Arms are painted from the front, back and three-quarter views only.
  3. Simplify for phones, cut into parts (body, head, ears, arms; see parts3d.py) and paint three textures:
     head + ears 1024 px (sharp face), body 1024 px, arms 512 px.
  4. Add a real 3D face rig on the head: two eyelids (pivot at the top edge, scale Y 0 → 1 to close) and a mouth
     with a tongue (scale Y 0 → 1 to open), placed on the head's real surface and facing along its normal.
  5. Export one GLB: body → head → (earL, earR, lidL, lidR, mouth → tongue); body → armL, armR.
     Model is 1 unit tall, feet at 0, facing +Z; X > 0 is the character's left.
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree
import trimesh

import glbpost
import hull3d as H
import parts3d as R

GROUPS = {  # texture groups: parts sharing one texture image
    "head": (["head", "earL", "earR"], 1024, {}),
    "body": (["body"], 1024, {}),
    "arms": (["armL", "armR"], 512, {"only": {"front", "back", "three_quarter"}, "sharpness": 2}),
}
ARM_MIN_X = 145   # reference front pixels (see parts3d.FRONT_H) from the centre where the arm starts
ARM_Y = (190, 450)  # reference front pixels above the feet
BALL_FIT = 0.92   # joint ball radius / distance from the joint to the nearest surface (stays inside at rest)
SHOULDER_FUR = (-158, 362, 14)   # reference front pixels (X, Y, half size): plain fur on the lit (character's right)
                                 # shoulder below the scarf; both shoulder balls use it so they match
ATLAS, CELL, PAD = 256, 128, 3   # fur atlas for the eyelids and joint balls: 2 x 2 cells, PAD texels of margin each


# ---------- arms ----------
def trace_arm(front, side, front_h):
    """Centre line and radius of one arm from the front outline. side: +1 = character's left (image right)."""
    ys, xs = np.nonzero(front["mask"])
    X = xs - front["centre"]
    Y = front["bot"] - ys
    k = front_h / R.FRONT_H
    sel = (side * X > ARM_MIN_X * k) & (Y > ARM_Y[0] * k) & (Y < ARM_Y[1] * k)
    pts = np.stack([X[sel], Y[sel]], 1).astype(float)
    mu = pts.mean(0)
    w, v = np.linalg.eigh(np.cov((pts - mu).T))
    a = v[:, np.argmax(w)]
    if side * a[0] < 0:
        a = -a                                  # axis points out toward the paw
    n = np.array([-a[1], a[0]])
    up = 1.0 if n[1] >= 0 else -1.0             # +s toward the arm's top edge
    t = (pts - mu) @ a
    s = (pts - mu) @ n * up
    edges = np.arange(t.min(), t.max() + 4, 4)
    tc, top, rr, cut = [], [], [], []
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = np.nonzero((t >= lo) & (t < hi))[0]
        if len(m) < 3:
            continue
        o = m[np.argsort(-s[m])]
        # only the run of pixels joined to the arm's top edge: below the arm the body's side shows in the same
        # slice (separated by the armpit gap), and that is not arm
        gap = np.nonzero(-np.diff(s[o]) > 2.5)[0]
        run = o[:gap[0] + 1] if len(gap) else o
        tc.append((lo + hi) / 2)
        top.append(s[run[0]])
        rr.append((s[run[0]] - s[run[-1]]) / 2)
        cut.append(side * pts[run[-1], 0] < ARM_MIN_X * k + 2)    # slice cut short by the ARM_MIN_X line
    if len(tc) < 3 or all(cut):
        raise RuntimeError(f"arm trace found only {len(tc)} usable rings (side {side}): check ARM_MIN_X / ARM_Y")
    tc, top, rr, cut = map(np.asarray, (tc, top, rr, cut))
    # clean upper-arm radius: slices of the inner half of the arm that are not cut by the ARM_MIN_X line
    first = int(np.argmax(~cut))
    inner = ~cut & (tc <= (tc[first] + tc[-1]) / 2)
    r_up = float(np.median(rr[inner]))
    # near the root: slices cut by the ARM_MIN_X line take the first clean radius, and no slice is fatter than
    # 1.25 x the upper arm, so the shoulder opening stays small enough for its joint ball to cover
    root = tc <= tc[first] + 2 * r_up
    rr = np.where(cut, rr[first], rr)
    rr = np.where(root, np.minimum(rr, 1.25 * r_up), rr)
    sc = (top - rr) * up                         # keep the top edge where the outline puts it
    tc, sc, rr = map(np.asarray, (tc, sc, rr))
    sc = ndimage.uniform_filter1d(sc, 5, mode="nearest")
    rr = ndimage.uniform_filter1d(rr, 5, mode="nearest")
    # extend the tube inward to the shoulder joint so it merges with the body
    sh = np.array([side * R.JOINTS["armL"][0], R.JOINTS["armL"][1]], float) * k
    t_sh = (sh - mu) @ a
    if t_sh < tc[0]:
        tc = np.concatenate([[t_sh], tc])
        sc = np.concatenate([[(sh - mu) @ n], sc])
        rr = np.concatenate([[rr[0] * 0.95], rr])
    return {"mu": mu, "a": a, "n": n, "t": tc, "s": sc, "r": rr, "r_up": r_up, "r_root": float(np.interp(t_sh, tc, rr))}


def arm_depth_centre(side_view, front_h, y_px):
    """Z (front pixels) of the body's middle at a given height, from the side view outline."""
    s = (side_view["bot"] - side_view["top"]) / front_h
    row = int(round(side_view["bot"] - y_px * s))
    cols = np.nonzero(side_view["mask"][row])[0]
    return ((cols.min() + cols.max()) / 2 - side_view["centre"]) / s


def replace_arms(inside, xs, ys, zs, views, front_h):
    k = front_h / R.FRONT_H
    X, Y, Z = np.meshgrid(xs.astype(np.float32), ys.astype(np.float32), zs.astype(np.float32), indexing="ij")
    z0 = arm_depth_centre(views["side"], front_h, R.JOINTS["armL"][1] * k)
    arms = {}
    for side in (1, -1):
        arm = trace_arm(views["front"], side, front_h)
        zone = (side * X > ARM_MIN_X * k) & (Y > (ARM_Y[0] - 20) * k) & (Y < ARM_Y[1] * k)
        inside[zone] = False
        px = np.stack([X, Y], -1) - arm["mu"].astype(np.float32)
        t = px @ arm["a"]
        tcl = np.clip(t, arm["t"][0], arm["t"][-1])
        sc = np.interp(tcl, arm["t"], arm["s"])
        rr = np.interp(tcl, arm["t"], arm["r"])
        cx = arm["mu"][0] + tcl * arm["a"][0] + sc * arm["n"][0]
        cy = arm["mu"][1] + tcl * arm["a"][1] + sc * arm["n"][1]
        tube = (X - cx) ** 2 + (Y - cy) ** 2 + ((Z - z0) * 1.05) ** 2 <= rr ** 2
        inside |= tube
        nm = "armL" if side > 0 else "armR"
        arms[nm] = arm
        near = arm["t"] <= arm["t"][0] + 60
        print(f"  {nm}: {len(arm['t'])} rings, radius {arm['r'].min():.0f}-{arm['r'].max():.0f} px, upper arm {arm['r_up']:.1f}, "
              f"at the shoulder joint {arm['r_root']:.1f}, depth centre {z0:.0f}")
        print(f"     root profile (px): {' '.join(f'{r:.0f}' for r in arm['r'][near])}")
    return inside, arms


# ---------- face ----------
def find_face(front):
    """Eye centres/radii and the mouth point on the front view (pixels)."""
    rgb = front["rgb"]
    L = rgb.mean(-1)
    top, bot = front["top"], front["bot"]
    H_ = bot - top
    band = np.zeros_like(front["mask"])
    band[int(top + 0.30 * H_):int(top + 0.55 * H_)] = True    # eye band, as fractions of the front height
    k2 = (H_ / R.FRONT_H) ** 2                                    # blob areas scale with height squared
    dark = (L < 70) & front["mask"] & band
    lab, n = ndimage.label(dark)
    blobs = []
    for k in range(1, n + 1):
        yy, xx = np.nonzero(lab == k)
        w, h = np.ptp(xx) + 1, np.ptp(yy) + 1
        blobs.append({"u": xx.mean(), "v": yy.mean(), "w": w, "h": h, "size": len(xx)})
    # eyes: the two biggest roughly round dark blobs (the scarf is wide and flat, so it is skipped)
    round_ = [b for b in blobs if 300 * k2 < b["size"] < 8000 * k2 and 0.7 < b["w"] / b["h"] < 1.4]
    round_.sort(key=lambda b: -b["size"])
    if len(round_) < 2:
        raise RuntimeError("could not find two eyes in the front view")
    eyes = [{"u": b["u"], "v": b["v"], "r": max(b["w"], b["h"]) / 2} for b in round_[:2]]
    eyes.sort(key=lambda e: e["u"])
    eye_v = np.mean([e["v"] for e in eyes])
    eye_r = np.mean([e["r"] for e in eyes])
    # mouth: the thin, wide smile line between and below the eyes
    smile = [b for b in blobs if b["w"] > 2 * eye_r and b["h"] < 0.5 * eye_r
             and eyes[0]["u"] < b["u"] < eyes[1]["u"] and eye_v < b["v"] < eye_v + 4 * eye_r]
    if smile:
        s = max(smile, key=lambda b: b["w"])
        mouth = {"u": s["u"], "v": s["v"] + 0.15 * eye_r}
    else:  # fall back: a fixed distance below the eyes
        mouth = {"u": (eyes[0]["u"] + eyes[1]["u"]) / 2, "v": eye_v + 3.2 * eye_r}
    nose = {"u": mouth["u"], "v": mouth["v"] - 1.2 * eye_r}
    return eyes, nose, mouth


def surface_hit(mesh, X, Y):
    """Front-most surface point near (X, Y) (front pixels) and the averaged surface normal there."""
    V, Nn = mesh.vertices, mesh.vertex_normals
    for radius in (4, 7, 11):
        near = (np.abs(V[:, 0] - X) < radius) & (np.abs(V[:, 1] - Y) < radius) & (Nn[:, 2] > 0)
        if near.sum() >= 3:
            break
    else:
        raise RuntimeError(f"no front-facing surface at {X:.0f},{Y:.0f}")
    idx = np.nonzero(near)[0]
    front_idx = idx[V[idx, 2] >= V[idx, 2].max() - 3]
    p = np.array([X, Y, V[front_idx, 2].mean()])
    nrm = Nn[front_idx].mean(0)
    return p, nrm / np.linalg.norm(nrm)


def basis(normal):
    z = normal / np.linalg.norm(normal)
    up = np.array([0, 1.0, 0])
    x = np.cross(up, z); x /= np.linalg.norm(x)
    y = np.cross(z, x)
    M = np.eye(4)
    M[:3, 0], M[:3, 1], M[:3, 2] = x, y, z
    return M


def lin(rgb):
    return list(((np.asarray(rgb) / 255.0) ** 2.2).tolist()) + [1.0]


def coloured(mesh, rgb):
    mesh.visual = trimesh.visual.TextureVisuals(
        material=trimesh.visual.material.PBRMaterial(baseColorFactor=lin(rgb), metallicFactor=0.0,
                                                     roughnessFactor=1.0, doubleSided=True))
    return mesh


def ellipsoid(rx, ry, rz, sub=2):
    m = trimesh.creation.icosphere(subdivisions=sub, radius=1.0)
    m.apply_scale([rx, ry, rz])
    return m


# ---------- fur atlas (eyelids, joint balls) and the face ----------
def front_crop(front, box, size):
    """The front image inside box = (u0, v0, u1, v1) (pixels, may be fractional) resampled to size (w, h)."""
    img = Image.fromarray(np.clip(front["rgb"], 0, 255).astype(np.uint8))
    return np.asarray(img.resize(size, Image.LANCZOS, box=tuple(float(b) for b in box)), np.float32)


def fur_cell(front, box, lash=False, ball=False):
    """One CELL x CELL atlas cell showing box; the inner CELL - 2 PAD texels are exactly box (see cell_uv)."""
    u0, v0, u1, v1 = box
    g = PAD / (CELL - 2 * PAD)
    du, dv = (u1 - u0) * g, (v1 - v0) * g
    img = front_crop(front, (u0 - du, v0 - dv, u1 + du, v1 + dv), (CELL, CELL))
    yy, xx = np.mgrid[0:CELL, 0:CELL] + 0.5
    ex = (xx - PAD) / (CELL - 2 * PAD) * 2 - 1               # cell coordinates -1..1 (ey +1 at the top)
    ey = 1 - (yy - PAD) / (CELL - 2 * PAD) * 2
    rho = np.hypot(ex, ey)
    if ball:   # the materials are unlit: bake soft rim shading so a ball reads as round fur, not a flat disc
        img = img * (1 - 0.35 * np.clip(rho, 0, 1) ** 2)[..., None]
    if lash:   # closed-eye lash line along the lid's lower outline, thickest in the middle, fading at the corners
        half = 0.055 * np.sqrt(np.clip(1 - (ex / 0.8) ** 2, 0, 1))
        a = np.clip((half - np.abs(rho - 0.84)) / 0.02 + 0.5, 0, 1) * (ey < -0.2)
        img = img * (1 - a[..., None]) + np.array([48, 30, 20], np.float32) * a[..., None]
    return img


def cell_uv(uc, vc, cell):
    """Atlas UVs (trimesh convention, v up) for cell-local uc, vc in 0..1 (vc = 1 at the top of the box)."""
    col, row = cell
    u = (col * CELL + PAD + uc * (CELL - 2 * PAD)) / ATLAS
    r = row * CELL + PAD + (1 - vc) * (CELL - 2 * PAD)
    return np.stack([u, 1 - r / ATLAS], 1)


def split_face(head, front, eyes, mouth_px):
    """Cut the front of the head (eyes, nose, mouth, cheeks) into its own mesh, painted straight from the front image.

    The face box is sized from the detected eyes; triangles facing the viewer (normal z > 0.5) inside it become the
    face. Its UVs are front-image pixels into a crop of the front image, so the face is as sharp as the art, has no
    texture-atlas seams, and stays aligned with the eyes and smile the eyelids and mouth are placed on."""
    er = np.mean([e["r"] for e in eyes])
    eye_v = np.mean([e["v"] for e in eyes])
    box = (eyes[0]["u"] - 3.2 * er, eye_v - 2.5 * er, eyes[1]["u"] + 3.2 * er, mouth_px["v"] + 2.2 * er)
    c = head.triangles_center
    U, V = c[:, 0] + front["centre"], front["bot"] - c[:, 1]
    sel = (head.face_normals[:, 2] > 0.5) & (U > box[0]) & (U < box[2]) & (V > box[1]) & (V < box[3])
    fi, hi = np.nonzero(sel)[0], np.nonzero(~sel)[0]
    face = head.submesh([fi], append=True)
    rest = head.submesh([hi], append=True)
    Uv, Vv = face.vertices[:, 0] + front["centre"], front["bot"] - face.vertices[:, 1]
    crop = (Uv.min() - 2, Vv.min() - 2, Uv.max() + 2, Vv.max() + 2)   # every vertex lands inside the image
    img = Image.fromarray(front_crop(front, crop, (512, 512)).astype(np.uint8))
    uv = np.stack([(Uv - crop[0]) / (crop[2] - crop[0]), 1 - (Vv - crop[1]) / (crop[3] - crop[1])], 1)
    face = trimesh.Trimesh(face.vertices, face.faces, process=False)
    face.visual = trimesh.visual.TextureVisuals(uv=uv, material=trimesh.visual.material.PBRMaterial(
        baseColorTexture=img, metallicFactor=0.0, roughnessFactor=1.0))
    print(f"   face: {len(fi)} triangles cut from the head, front crop {crop[2] - crop[0]:.0f} x "
          f"{crop[3] - crop[1]:.0f} px -> 512 px texture")
    return face, rest


# ---------- main ----------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("views")
    ap.add_argument("out")
    ap.add_argument("--faces", type=int, default=24000)
    ap.add_argument("--step", type=float, default=4.0)
    args = ap.parse_args()

    views = {k: H.load_view(Path(args.views) / f) for k, (f, _) in H.VIEWS.items()}
    front = views["front"]
    front_h = float(front["bot"] - front["top"])
    R.check_front_height(front_h)
    S = 1.0 / front_h

    print("1. carving the body")
    inside, xs, ys, zs = H.carve_volume(views, front_h, args.step, 3, ["front", "side", "back", "three_quarter"])
    print("2. round arms")
    inside, arms = replace_arms(inside, xs, ys, zs, views, front_h)
    full = H.volume_to_mesh(inside, xs, ys, zs, args.step, sigma=1.1)
    print(f"   full surface {len(full.faces)} triangles")
    painter = H.Painter(views, front_h, full.vertices)

    print("3. simplify, cut into parts, paint")
    light = full.simplify_quadric_decimation(face_count=args.faces)
    light.fix_normals()
    if (((light.vertices - light.vertices.mean(0)) * light.vertex_normals).sum(1)).mean() < 0:
        light.invert()
    labels = R.classify(light.triangles_center, front_h)   # mesh is still in front pixels here
    light_nrm = light.vertex_normals.copy()                    # smooth normals shared by every part across seams
    light_tree = cKDTree(light.vertices)
    part_meshes = {}
    for gname, (members, size, kw) in GROUPS.items():
        idx = np.nonzero(np.isin(labels, members))[0]
        sub = light.submesh([idx], append=True)
        lab = labels[idx]
        textured, _ = H.bake_texture(sub, painter, size, **kw)
        for name in members:
            fi = np.nonzero(lab == name)[0]
            if len(fi):
                part_meshes[name] = textured.submesh([fi], append=True)
        print(f"   {gname}: {len(idx)} triangles, texture {size} px")

    print("4. face rig")
    eyes, nose, mouth_px = find_face(front)
    face_mesh, part_meshes["head"] = split_face(part_meshes["head"], front, eyes, mouth_px)
    er = np.mean([e["r"] for e in eyes])
    eye_v = np.mean([e["v"] for e in eyes])
    k = front_h / R.FRONT_H
    # fur atlas cells: (0,0) lidR, (1,0) lidL, (0,1) forehead fur (neck and ear balls), (1,1) shoulder fur
    sx, sy, sh = np.array(SHOULDER_FUR, float) * k
    su, sv = front["centre"] + sx, front["bot"] - sy
    fu = np.mean([e["u"] for e in eyes])
    cells = {"head_fur": ((0, 1), (fu - er, eye_v - 4.4 * er, fu + er, eye_v - 2.4 * er)),
             "shoulder_fur": ((1, 1), (su - sh, sv - sh, su + sh, sv + sh))}
    face_nodes = []
    head_pivot = R.scaled_joints(front_h)["head"]
    for (side_name, e), cell in zip(zip(["lidR", "lidL"], eyes), [(0, 0), (1, 0)]):   # image-left eye = char's right
        X, Y = e["u"] - front["centre"], front["bot"] - e["v"]
        p, nrm = surface_hit(full, X, Y)
        r = e["r"]
        lid = ellipsoid(1.5 * r, 1.25 * r, 0.5 * r)
        lid.apply_translation([0, -1.25 * r, 0])        # pivot at the lid's top edge
        # front projection of the fur patch right above this eye, the lid's size, so the fur runs on over the lid
        box = (e["u"] - 1.5 * r, e["v"] - 3.6 * r, e["u"] + 1.5 * r, e["v"] - 1.1 * r)
        cells[side_name] = (cell, box)
        lid.visual = trimesh.visual.TextureVisuals(
            uv=cell_uv(lid.vertices[:, 0] / (3 * r) + 0.5, lid.vertices[:, 1] / (2.5 * r) + 1, cell))
        M = basis(nrm)
        M[:3, 3] = p + nrm * 0.25 * r + M[:3, 1] * 1.25 * r - head_pivot
        face_nodes.append((side_name, lid, M, [1, 0.001, 1]))
        print(f"   {side_name}: eye at ({X:.0f},{Y:.0f}) r={r:.0f}px, fur from front box {np.round(box)}")
    atlas = np.zeros((ATLAS, ATLAS, 3), np.float32)
    for name, ((col, row), box) in cells.items():
        atlas[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = fur_cell(front, box, lash=name.startswith("lid"),
                                                                                ball=name.endswith("fur"))
    # one material (one image) shared by both lids and all five balls
    fur_mat = trimesh.visual.material.PBRMaterial(
        baseColorTexture=Image.fromarray(np.clip(atlas, 0, 255).astype(np.uint8)), metallicFactor=0.0, roughnessFactor=1.0)
    for _, lid, _, _ in face_nodes:
        lid.visual.material = fur_mat
    X, Y = mouth_px["u"] - front["centre"], front["bot"] - mouth_px["v"]
    p, nrm = surface_hit(full, X, Y)
    mouth = coloured(ellipsoid(0.95 * er, 0.75 * er, 0.35 * er), (70, 22, 18))
    M = basis(nrm)
    M[:3, 3] = p - nrm * 0.30 * er - head_pivot          # sunk so it does not bulge in profile
    face_nodes.append(("mouth", mouth, M, [1, 0.001, 1]))
    tongue = coloured(ellipsoid(0.55 * er, 0.4 * er, 0.25 * er), (214, 112, 110))
    Mt = np.eye(4)
    Mt[:3, 3] = [0, -0.45 * er, 0.08 * er]   # low in the mouth: in front of the mouth's lower curve, behind its front
    print(f"   mouth at ({X:.0f},{Y:.0f}); nose at ({nose['u'] - front['centre']:.0f},{front['bot'] - nose['v']:.0f})")

    print("5. export")
    pivots = R.scaled_joints(front_h)
    pivots["body"] = np.zeros(3)
    head_pivot = pivots["head"]
    scene = trimesh.Scene()
    part_meshes["face"] = face_mesh
    pivots["face"] = pivots["head"]                    # child of head with an identity transform
    for name in ["body", "head", "face", "earL", "earR", "armL", "armR"]:
        m = part_meshes[name].copy()
        m.apply_translation(-pivots[name])
        m.apply_scale(S)
        m.vertex_normals = light_nrm[light_tree.query(m.vertices / S + pivots[name])[1]]
        parent = "head" if name == "face" else R.PARENT.get(name)
        local = (pivots[name] - (pivots[parent] if parent else 0)) * S
        scene.add_geometry(m, node_name=name, geom_name=name, parent_node_name=parent,
                           transform=trimesh.transformations.translation_matrix(local))
    for name, geom, M, scale in face_nodes:
        g = geom.copy(); g.apply_scale(S)
        T = M.copy(); T[:3, 3] *= S
        T = T @ np.diag(scale + [1])
        scene.add_geometry(g, node_name=name, geom_name=name, parent_node_name="head", transform=T)
    # joint balls: closed fur spheres in the parent part, so a turned part never opens a see-through hole
    for ball, joint, parent in (("ballNeck", "head", "body"), ("ballArmL", "armL", "body"), ("ballArmR", "armR", "body"),
                                ("ballEarL", "earL", "head"), ("ballEarR", "earR", "head")):
        # the fattest spot within 24 px of the joint, so the ball fills the cut as fully as it can
        g = np.mgrid[-24:25:4, -24:25:4, -24:25:4].reshape(3, -1).T + pivots[joint]
        d = light_tree.query(g)[0]
        c = g[np.argmax(d)]
        r = BALL_FIT * d.max()
        # fur: the shoulder patch for both shoulders; forehead fur for the neck (scarf) and ears (pink inside)
        cell = cells["shoulder_fur" if joint.startswith("arm") else "head_fur"][0]
        g = trimesh.creation.icosphere(subdivisions=2, radius=1.0)
        g.visual = trimesh.visual.TextureVisuals(
            uv=cell_uv((g.vertices[:, 0] + 1) / 2, (g.vertices[:, 1] + 1) / 2, cell), material=fur_mat)
        g.apply_scale(r * S)
        local = (c - pivots[parent]) * S
        scene.add_geometry(g, node_name=ball, geom_name=ball, parent_node_name=parent,
                           transform=trimesh.transformations.translation_matrix(local))
        extra = f", arm radius at the joint {arms[joint]['r_root']:.1f} px" if joint.startswith("arm") else ""
        print(f"   {ball}: radius {r:.1f} px{extra}")
    tg = tongue.copy(); tg.apply_scale(S)
    Mt2 = Mt.copy(); Mt2[:3, 3] *= S
    scene.add_geometry(tg, node_name="tongue", geom_name="tongue", parent_node_name="mouth", transform=Mt2)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    scene.export(out, include_normals=True)
    glbpost.finalize(out, single_sided={"body", "head", "face", "earL", "earR", "armL", "armR", "lidL", "lidR",
                                        "ballNeck", "ballArmL", "ballArmR", "ballEarL", "ballEarR"})
    tris = sum(len(g.faces) for g in scene.geometry.values())
    print(f"saved {out}: {out.stat().st_size // 1024} KB, {tris} triangles, {len(scene.geometry)} parts")


if __name__ == "__main__":
    main()
