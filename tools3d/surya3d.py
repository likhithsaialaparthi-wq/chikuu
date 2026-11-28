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
    t = (pts - mu) @ a
    s = (pts - mu) @ n
    edges = np.arange(t.min(), t.max() + 4, 4)
    tc, sc, rr = [], [], []
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (t >= lo) & (t < hi)
        if m.sum() < 3:
            continue
        tc.append((lo + hi) / 2)
        sc.append((s[m].min() + s[m].max()) / 2)
        rr.append((s[m].max() - s[m].min()) / 2)
    if len(tc) < 3:
        raise RuntimeError(f"arm trace found only {len(tc)} usable rings (side {side}): check ARM_MIN_X / ARM_Y")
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
    return {"mu": mu, "a": a, "n": n, "t": tc, "s": sc, "r": rr}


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
        print(f"  arm {'L' if side > 0 else 'R'}: {len(arm['t'])} rings, radius {arm['r'].min():.0f}–{arm['r'].max():.0f} px, depth centre {z0:.0f}")
    return inside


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


def ring_colour(front, u, v, r0, r1):
    yy, xx = np.mgrid[0:front["rgb"].shape[0], 0:front["rgb"].shape[1]]
    d = np.hypot(xx - u, yy - v)
    m = (d > r0) & (d < r1) & front["mask"]
    c = np.median(front["rgb"][m], axis=0)
    return c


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
    inside = replace_arms(inside, xs, ys, zs, views, front_h)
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
    face_nodes = []
    head_pivot = R.scaled_joints(front_h)["head"]
    for side_name, e in zip(["lidR", "lidL"], eyes):   # image-left eye = character's right
        X, Y = e["u"] - front["centre"], front["bot"] - e["v"]
        p, nrm = surface_hit(full, X, Y)
        r = e["r"]
        fur = ring_colour(front, e["u"], e["v"] - 2 * r, 0, 0.9 * r)   # the fur above the eye (unlit, so no shading)
        lid = ellipsoid(1.5 * r, 1.25 * r, 0.5 * r)
        lid.apply_translation([0, -1.25 * r, 0])        # pivot at the lid's top edge
        coloured(lid, fur)
        M = basis(nrm)
        M[:3, 3] = p + nrm * 0.25 * r + M[:3, 1] * 1.25 * r - head_pivot
        face_nodes.append((side_name, lid, M, [1, 0.001, 1]))
        print(f"   {side_name}: eye at ({X:.0f},{Y:.0f}) r={r:.0f}px, lid colour {fur.round()}")
    X, Y = mouth_px["u"] - front["centre"], front["bot"] - mouth_px["v"]
    p, nrm = surface_hit(full, X, Y)
    er = np.mean([e["r"] for e in eyes])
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
    for name in ["body", "head", "earL", "earR", "armL", "armR"]:
        m = part_meshes[name].copy()
        m.apply_translation(-pivots[name])
        m.apply_scale(S)
        m.vertex_normals = light_nrm[light_tree.query(m.vertices / S + pivots[name])[1]]
        parent = R.PARENT.get(name)
        local = (pivots[name] - (pivots[parent] if parent else 0)) * S
        scene.add_geometry(m, node_name=name, geom_name=name, parent_node_name=parent,
                           transform=trimesh.transformations.translation_matrix(local))
    for name, geom, M, scale in face_nodes:
        g = geom.copy(); g.apply_scale(S)
        T = M.copy(); T[:3, 3] *= S
        T = T @ np.diag(scale + [1])
        scene.add_geometry(g, node_name=name, geom_name=name, parent_node_name="head", transform=T)
    # joint balls: closed fur spheres in the parent part, so a turned part never opens a see-through hole
    fur_eye = ring_colour(front, eyes[0]["u"], eyes[0]["v"] - 2 * eyes[0]["r"], 0, 0.9 * eyes[0]["r"])
    for ball, joint, parent in (("ballNeck", "head", "body"), ("ballArmL", "armL", "body"), ("ballArmR", "armR", "body"),
                                ("ballEarL", "earL", "head"), ("ballEarR", "earR", "head")):
        # the fattest spot within 24 px of the joint, so the ball fills the cut as fully as it can
        g = np.mgrid[-24:25:4, -24:25:4, -24:25:4].reshape(3, -1).T + pivots[joint]
        d = light_tree.query(g)[0]
        c = g[np.argmax(d)]
        r = BALL_FIT * d.max()
        if joint.startswith("arm"):     # shoulder fur right at the joint; neck (scarf) and ears (pink inside) use head fur
            col = ring_colour(front, front["centre"] + c[0], front["bot"] - c[1], 0, 0.5 * r)
        else:
            col = fur_eye
        g = coloured(trimesh.creation.icosphere(subdivisions=2, radius=r * S), col)
        local = (c - pivots[parent]) * S
        scene.add_geometry(g, node_name=ball, geom_name=ball, parent_node_name=parent,
                           transform=trimesh.transformations.translation_matrix(local))
        print(f"   {ball}: radius {r:.0f} px, colour {np.round(col)}")
    tg = tongue.copy(); tg.apply_scale(S)
    Mt2 = Mt.copy(); Mt2[:3, 3] *= S
    scene.add_geometry(tg, node_name="tongue", geom_name="tongue", parent_node_name="mouth", transform=Mt2)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    scene.export(out, include_normals=True)
    glbpost.finalize(out, single_sided={"body", "head", "face", "earL", "earR", "armL", "armR",
                                        "ballNeck", "ballArmL", "ballArmR", "ballEarL", "ballEarR"})
    tris = sum(len(g.faces) for g in scene.geometry.values())
    print(f"saved {out}: {out.stat().st_size // 1024} KB, {tris} triangles, {len(scene.geometry)} parts")


if __name__ == "__main__":
    main()
