"""Fit the primitive model of Surya to the reference outlines ("analysis by synthesis").

    python tools3d/fit/fit_silhouettes.py [--minutes 6] [--down 4]

Reads tools3d/model/surya_params.json, renders every primitive as an orthographic silhouette in each
reference view, and moves the numbers named in its "fit" list until the outlines match:

    loss = sum_views w * (1 - softIoU(model, reference)) + small regularisers

Writes tools3d/model/surya_params_fitted.json (same schema), overlay images and iou.json to
tools3d/fit/out/, and prints the per-view IoU before and after.

Rendering is analytic, so it is exact and fast. Every primitive is a segment swept by an ellipsoid
(ellipsoid / sphere: zero-length segment; capsule: radii (r, r, r*flatten); torus about the y axis:
the ring projects to a horizontal segment swept by a sphere of the minor radius). An orthographic
projection of such a shape is the 2D segment swept by the projected ellipse, so the inside test per
pixel is a clamped closest-point on the segment in the ellipse's metric.

Camera convention is hull3d.py's: u = centre + (x cos az + z sin az) * H, v = bot - y * H, with H the
view's outline height in pixels (model height 1.0 fills the outline in every view).
"""
import argparse
import copy
import json
import math
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage, optimize

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools3d"))
from hull3d import VIEWS, load_view  # noqa: E402

PARAMS_IN = ROOT / "tools3d/model/surya_params.json"
PARAMS_OUT = ROOT / "tools3d/model/surya_params_fitted.json"
OUT_DIR = Path(__file__).resolve().parent / "out"
ART = ROOT / "art/surya/3d"

WEIGHTS = {"front": 1.0, "back": 1.0, "side": 1.0, "three_quarter": 0.5}
# The side view shows the arms hanging in front of the body; the model (and the other views) has them in an A-pose.
EXCLUDE = {"side": {"armL", "armR"}}
PAIRS = [("earL", "earR"), ("armL", "armR"), ("legL", "legR"), ("footL", "footR")]
MIDLINE = ["head", "body", "muzzle", "scarf", "tail"]    # unpaired parts sit on x = 0
RADIUS_KEYS = {"r", "radius", "radii", "major", "minor"}
WHOLE_PART_FIELDS = {"capsule": ["a", "b", "r"], "ellipsoid": ["centre", "radii"], "sphere": ["centre", "radius"],
                     "torus": ["centre", "major", "minor"]}
STEP = 0.01            # optimiser unit, in model heights (about 9 front-view pixels)
POS_RANGE = 0.08       # how far a position may move from its hand-measured start
LAM_SYM, LAM_ATTACH, LAM_FACE = 3e-3, 1.0, 0.5


# ----------------------------------------------------------------------------------------------- geometry

def shapes_3d(parts):
    """Model -> list of (part name, a, b, D): the solid is segment a-b swept by the ellipsoid with radii sqrt(D)."""
    out = []
    for name, p in parts.items():
        t = p["type"]
        if t == "ellipsoid":
            c = np.array(p["centre"], float)
            out.append((name, c, c, np.array(p["radii"], float) ** 2))
        elif t == "sphere":
            c = np.array(p["centre"], float)
            out.append((name, c, c, np.full(3, p["radius"] ** 2)))
        elif t == "spheres":
            for c in p["centres"]:
                c = np.array(c, float)
                out.append((name, c, c, np.full(3, p["radius"] ** 2)))
        elif t == "capsule":
            r, f = p["r"], p.get("flatten", 1.0)
            out.append((name, np.array(p["a"], float), np.array(p["b"], float), np.array([r * r, r * r, (r * f) ** 2])))
            if "paw" in p:      # the hand: a ball of radius 'paw' at the free end
                b = np.array(p["b"], float)
                out.append((name, b, b, np.full(3, p["paw"] ** 2)))
        elif t == "torus":     # ring in the xz plane (around the neck), handled per view in project_shapes
            out.append((name, np.array(p["centre"], float), None, ("torus", p["major"], p["minor"])))
            if "tail" in p:    # the hanging scarf end: a flat strip, drawn as a thin flattened capsule
                tl = p["tail"]
                w = tl["width"] / 2
                out.append((name, np.array(tl["from"], float), np.array(tl["to"], float), np.array([w * w, w * w, (0.3 * w) ** 2])))
    return out


def project_shapes(shapes, az, exclude=()):
    """3D shapes -> 2D (name, a2, b2, Minv) in model units (u right, y up) for a camera at azimuth az."""
    ca, sa = math.cos(math.radians(az)), math.sin(math.radians(az))
    P = np.array([[ca, 0.0, sa], [0.0, 1.0, 0.0]])
    out = []
    for name, a, b, D in shapes:
        if name in exclude:
            continue
        if isinstance(D, tuple):
            _, major, minor = D
            a2 = P @ a
            out.append((name, a2 - [major, 0], a2 + [major, 0], np.eye(2) / minor ** 2))
            continue
        # D: squared radii of an axis-aligned ellipsoid, or a full 3x3 matrix R diag(r^2) R^T (tilted ellipsoid)
        M = P @ D @ P.T if np.ndim(D) == 2 else (P * D) @ P.T
        out.append((name, P @ a, P @ b, np.linalg.inv(M)))
    return out


def coverage(shapes2d, us, ys, pix):
    """Soft coverage in [0, 1] on the grid (us: column model-u, ys: row model-y); edges ramp over one pixel."""
    cov = np.zeros((len(ys), len(us)))
    for _, a2, b2, Mi in shapes2d:
        ext = np.sqrt(np.diag(np.linalg.inv(Mi))) + 2 * pix
        lo, hi = np.minimum(a2, b2) - ext, np.maximum(a2, b2) + ext
        c0, c1 = np.searchsorted(us, lo[0]), np.searchsorted(us, hi[0])
        r0, r1 = np.searchsorted(-ys, -hi[1]), np.searchsorted(-ys, -lo[1])
        if c1 <= c0 or r1 <= r0:
            continue
        du = us[c0:c1][None, :] - a2[0]
        dv = ys[r0:r1][:, None] - a2[1]
        e = b2 - a2
        Me = Mi @ e
        den = e @ Me
        if den > 1e-12:
            s = np.clip((du * Me[0] + dv * Me[1]) / den, 0.0, 1.0)
            du = du - s * e[0]
            dv = dv - s * e[1]
        g = Mi[0, 0] * du * du + 2 * Mi[0, 1] * du * dv + Mi[1, 1] * dv * dv
        grad = np.hypot(Mi[0, 0] * du + Mi[0, 1] * dv, Mi[0, 1] * du + Mi[1, 1] * dv)
        d = (g - 1.0) / (2.0 * grad + 1e-9)            # first-order signed distance to the outline
        c = np.clip(0.5 - d / pix, 0.0, 1.0)
        inside = g <= 1.0
        c[inside] = np.maximum(c[inside], 0.5)         # inside is always at least half covered
        sub = cov[r0:r1, c0:c1]
        np.maximum(sub, c, out=sub)
    return cov


# ----------------------------------------------------------------------------------------------- views

class View:
    def __init__(self, key, down):
        fname, az = VIEWS[key]
        v = load_view(ART / fname)
        self.key, self.az, self.down = key, az, down
        self.rgb, self.mask = v["rgb"], v["mask"]
        self.top, self.bot, self.centre = v["top"], v["bot"], v["centre"]
        self.H = float(self.bot - self.top)
        h, w = self.mask.shape
        k = down
        self.ref = self.mask[: h // k * k, : w // k * k].reshape(h // k, k, w // k, k).mean((1, 3))
        self.us, self.ys = self.grid(k)
        self.pix = k / self.H

    def grid(self, k):
        h, w = self.mask.shape
        cols = np.arange(w // k) * k + (k - 1) / 2.0
        rows = np.arange(h // k) * k + (k - 1) / 2.0
        return (cols - self.centre) / self.H, (self.bot - rows) / self.H

    def render(self, shapes, full=False):
        sh2 = project_shapes(shapes, self.az, EXCLUDE.get(self.key, ()))
        if full:
            us, ys = self.grid(1)
            return coverage(sh2, us, ys, 1.0 / self.H)
        return coverage(sh2, self.us, self.ys, self.pix)

    def soft_iou(self, cov):
        return np.minimum(cov, self.ref).sum() / np.maximum(cov, self.ref).sum()

    def hard_iou(self, shapes):
        m = self.render(shapes, full=True) >= 0.5
        return (m & self.mask).sum() / (m | self.mask).sum(), m


# ----------------------------------------------------------------------------------------------- parameters

def fit_slots(model):
    """The 'fit' list -> [(part, field, index or None, is_radius)]."""
    slots = []
    for entry in model["fit"]:
        part, _, field = entry.partition(".")
        p = model["parts"][part]
        fields = [field] if field else WHOLE_PART_FIELDS[p["type"]]
        for f in fields:
            val = p[f]
            idx = range(len(val)) if isinstance(val, list) else [None]
            for i in idx:
                slots.append((part, f, i, f in RADIUS_KEYS))
    return slots


def get_vec(parts, slots):
    return np.array([parts[p][f] if i is None else parts[p][f][i] for p, f, i, _ in slots], float)


def set_vec(parts, slots, vec):
    for (p, f, i, _), x in zip(slots, vec):
        if i is None:
            parts[p][f] = float(x)
        else:
            parts[p][f][i] = float(x)


def ell_f(part, pt):
    """Implicit value of an ellipsoid part at a point (< 1 inside)."""
    c, r = np.array(part["centre"]), np.array(part["radii"])
    return float((((np.asarray(pt) - c) / r) ** 2).sum())


def toward(p, c, dist):
    p, c = np.asarray(p, float), np.asarray(c, float)
    d = c - p
    n = np.linalg.norm(d)
    return p + d / n * min(dist, n) if n > 1e-9 else p


class Regulariser:
    """Soft rules that keep the figure a plausible, connected, symmetric character."""

    def __init__(self, parts0):
        head, muzzle = parts0["head"], parts0["muzzle"]
        # face details are not fitted: keep them where they sit on the head / muzzle surface
        self.face = []
        for k in ("eyeL", "eyeR", "nose"):
            self.face.append(("head", k, None, ell_f(head, parts0[k]["centre"])))
        for i, c in enumerate(parts0["tuft"]["centres"]):
            self.face.append(("head", "tuft", i, ell_f(head, c)))
        self.face.append(("muzzle", "nose", None, ell_f(muzzle, parts0["nose"]["centre"])))
        for i, c in enumerate(parts0["smile"]["points"]):
            self.face.append(("muzzle", "smile", i, ell_f(muzzle, c)))

    @staticmethod
    def face_point(parts, k, i):
        p = parts[k]
        return p["centre"] if i is None else (p["centres"][i] if "centres" in p else p["points"][i])

    def terms(self, parts):
        sym = 0.0
        for L, R in PAIRS:
            pl, pr = parts[L], parts[R]
            for f in ("a", "b", "centre"):
                if f in pl:
                    a, b = np.array(pl[f]), np.array(pr[f])
                    sym += ((a[0] + b[0]) ** 2 + (a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) / STEP ** 2
            for f in ("r", "radii"):
                if f in pl:
                    sym += float(((np.array(pl[f]) - np.array(pr[f])) ** 2).sum()) / STEP ** 2
        for k in MIDLINE:
            sym += parts[k]["centre"][0] ** 2 / STEP ** 2

        att = []
        head, body = parts["head"], parts["body"]
        for e in ("earL", "earR"):
            att.append(ell_f(head, toward(parts[e]["a"], head["centre"], parts[e]["r"])))
        for a in ("armL", "armR"):
            att.append(ell_f(body, toward(parts[a]["a"], body["centre"], parts[a]["r"])))
        for leg, foot in (("legL", "footL"), ("legR", "footR")):
            att.append(ell_f(body, toward(parts[leg]["a"], body["centre"], parts[leg]["r"])))
            att.append(ell_f(parts[foot], toward(parts[leg]["b"], parts[foot]["centre"], parts[leg]["r"])))
        att.append(ell_f(body, toward(parts["tail"]["centre"], body["centre"], parts["tail"]["radius"])))
        att.append(ell_f(head, parts["muzzle"]["centre"]))
        attach = sum(max(0.0, f - 1.0) ** 2 for f in att)
        head_bot = head["centre"][1] - head["radii"][1]
        body_top = body["centre"][1] + body["radii"][1]
        attach += (max(0.0, head_bot - body_top - 0.04) / 0.04) ** 2   # head sits on the body (scarf fills the neck)
        scarf_off = abs(parts["scarf"]["centre"][1] - (head_bot + body_top) / 2)
        attach += (max(0.0, scarf_off - 0.04) / 0.04) ** 2             # scarf stays around the neck

        face = 0.0
        for host, k, i, f0 in self.face:
            face += (ell_f(parts[host], self.face_point(parts, k, i)) - f0) ** 2
        return {"sym": LAM_SYM * sym, "attach": LAM_ATTACH * attach, "face": LAM_FACE * face}


# ----------------------------------------------------------------------------------------------- fitting

class Problem:
    def __init__(self, model, views):
        self.model, self.views = model, views
        self.parts0 = model["parts"]
        self.slots = fit_slots(model)
        self.p0 = get_vec(self.parts0, self.slots)
        self.reg = Regulariser(self.parts0)
        self.work = copy.deepcopy(self.parts0)
        lo, hi = [], []
        for (_, _, _, is_r), x in zip(self.slots, self.p0):
            if is_r:
                lo.append(max(0.008, 0.5 * x))
                hi.append(1.6 * x)
            else:
                lo.append(x - POS_RANGE)
                hi.append(x + POS_RANGE)
        self.bounds = optimize.Bounds((np.array(lo) - self.p0) / STEP, (np.array(hi) - self.p0) / STEP)
        self.evals, self.best = 0, (np.inf, None)

    def parts_at(self, z):
        set_vec(self.work, self.slots, self.p0 + STEP * np.asarray(z))
        return self.work

    def loss(self, z, detail=False):
        parts = self.parts_at(z)
        shapes = shapes_3d(parts)
        data = {k: WEIGHTS[k] * (1.0 - v.soft_iou(v.render(shapes))) for k, v in self.views.items()}
        reg = self.reg.terms(parts)
        total = sum(data.values()) + sum(reg.values())
        self.evals += 1
        if total < self.best[0]:
            self.best = (total, np.array(z, float))
        return (total, data, reg) if detail else total


def write_overlay(view, mask_model, iou_before, iou_after, path, size=512):
    grey = view.rgb.mean(-1, keepdims=True)
    img = np.repeat(0.35 * grey + 0.65 * 235.0, 3, -1)
    blue = np.array([60, 120, 230], np.float32)
    img[mask_model] = 0.55 * img[mask_model] + 0.45 * blue
    edge_mod = mask_model & ~ndimage.binary_erosion(mask_model, iterations=2)
    edge_ref = view.mask & ~ndimage.binary_erosion(view.mask, iterations=3)
    img[edge_mod] = blue
    img[edge_ref] = [220, 40, 40]
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).resize((size, size), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    note = " (arms excluded)" if view.key in EXCLUDE else ""
    d.text((8, 6), f"{view.key}{note}  IoU {iou_before:.3f} -> {iou_after:.3f}", fill=(0, 0, 0))
    d.text((8, 20), "red = reference outline, blue = fitted model", fill=(0, 0, 0))
    im.save(path, optimize=True)


def dump_like(model):
    """JSON in the source file's compact style: one line per part, colour and top-level entry."""
    lines = ["{", f'  "_doc": {json.dumps(model["_doc"])},', '  "colours": {']
    cols = list(model["colours"].items())
    lines += [f"    {json.dumps(k)}: {json.dumps(v)}" + ("," if i < len(cols) - 1 else "") for i, (k, v) in enumerate(cols)]
    lines += ["  },", '  "parts": {']
    parts = list(model["parts"].items())
    lines += [f"    {json.dumps(k)}: {json.dumps(v)}" + ("," if i < len(parts) - 1 else "") for i, (k, v) in enumerate(parts)]
    rest = [k for k in model if k not in ("_doc", "colours", "parts")]
    lines.append("  }" + ("," if rest else ""))
    for i, k in enumerate(rest):
        lines.append(f"  {json.dumps(k)}: {json.dumps(model[k])}" + ("," if i < len(rest) - 1 else ""))
    lines.append("}")
    return "\n".join(lines) + "\n"


def fitted_model(model, slots, vec):
    """Copy of the model with the fitted numbers; joints follow what they hold."""
    fitted = copy.deepcopy(model)
    parts = fitted["parts"]
    set_vec(parts, slots, np.round(vec, 4))
    for name, p in parts.items():      # capsule joints move with the capsule start
        p0 = model["parts"][name]
        if "joint" in p and p["type"] == "capsule":
            p["joint"] = [round(j + a1 - a0, 4) for j, a0, a1 in zip(p0["joint"], p0["a"], p["a"])]
    # the neck joint stays at the visible neck: it follows the scarf's height and the head's x / z
    h0, h1 = model["parts"]["head"], parts["head"]
    shift = [h1["centre"][0] - h0["centre"][0],
             parts["scarf"]["centre"][1] - model["parts"]["scarf"]["centre"][1],
             h1["centre"][2] - h0["centre"][2]]
    h1["joint"] = [round(j + s, 4) for j, s in zip(h0["joint"], shift)]
    return fitted


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--minutes", type=float, default=6.0, help="time budget for the optimiser")
    ap.add_argument("--down", type=int, default=4, help="render at 1/down resolution while fitting")
    args = ap.parse_args()
    t0 = time.time()

    model = json.loads(PARAMS_IN.read_text(encoding="utf-8"))
    views = {k: View(k, args.down) for k in VIEWS}
    prob = Problem(model, views)
    print(f"{len(prob.slots)} parameters from 'fit'; views: {', '.join(views)}")

    shapes0 = shapes_3d(prob.parts0)
    before = {k: v.hard_iou(shapes0)[0] for k, v in views.items()}
    tot0, data0, reg0 = prob.loss(np.zeros(len(prob.p0)), detail=True)
    print(f"start loss {tot0:.4f}  data {sum(data0.values()):.4f}  reg " + ", ".join(f"{k} {v:.4f}" for k, v in reg0.items()))

    deadline = t0 + 60 * args.minutes
    z = np.zeros(len(prob.p0))
    rounds = 0
    while time.time() < deadline - 5:
        rounds += 1
        f_start = prob.loss(z)
        t_eval = (time.time() - t0) / max(prob.evals, 1)
        budget = max(50, int((deadline - time.time()) / t_eval))
        optimize.minimize(prob.loss, z, method="Powell", bounds=prob.bounds,
                          options={"xtol": 0.05, "ftol": 1e-6, "maxfev": budget, "maxiter": 1})
        z = prob.best[1]
        f_end = prob.loss(z)
        print(f"  round {rounds}: loss {f_start:.4f} -> {f_end:.4f}  ({prob.evals} evals, {time.time() - t0:.0f}s)")
        if f_start - f_end < 2e-4:
            break

    tot1, data1, reg1 = prob.loss(z, detail=True)
    print(f"end loss {tot1:.4f}  data {sum(data1.values()):.4f}  reg " + ", ".join(f"{k} {v:.4f}" for k, v in reg1.items()))

    fitted = fitted_model(model, prob.slots, prob.p0 + STEP * z)
    PARAMS_OUT.write_text(dump_like(fitted), encoding="utf-8")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    parts = fitted["parts"]
    shapes1 = shapes_3d(parts)
    after = {}
    for k, v in views.items():
        after[k], m = v.hard_iou(shapes1)
        write_overlay(v, m, before[k], after[k], OUT_DIR / f"overlay_{k}.png")

    moved = sorted(((abs(b - a), f"{p}.{f}" + ("" if i is None else f"[{i}]"), a, b)
                    for (p, f, i, _), a, b in zip(prob.slots, prob.p0, get_vec(parts, prob.slots))), reverse=True)
    report = {"iou_before": before, "iou_after": after, "weights": WEIGHTS,
              "excluded": {k: sorted(s) for k, s in EXCLUDE.items()},
              "loss_before": tot0, "loss_after": tot1, "regularisers_after": reg1,
              "largest_moves": [{"param": n, "from": round(a, 4), "to": round(b, 4)} for _, n, a, b in moved[:15]],
              "evals": prob.evals, "seconds": round(time.time() - t0, 1)}
    (OUT_DIR / "iou.json").write_text(json.dumps(report, indent=2), encoding="utf-8")

    print("\nview            weight  IoU before  IoU after")
    for k in views:
        note = "  (arms excluded)" if k in EXCLUDE else ""
        print(f"{k:15s} {WEIGHTS[k]:5.1f}   {before[k]:8.3f}   {after[k]:8.3f}{note}")
    print("\nlargest moves (model heights):")
    for d, n, a, b in moved[:10]:
        print(f"  {n:18s} {a:+.4f} -> {b:+.4f}  ({d:.4f})")
    print(f"\nwrote {PARAMS_OUT.relative_to(ROOT)} and {OUT_DIR.relative_to(ROOT)}/ in {time.time() - t0:.0f}s")


if __name__ == "__main__":
    main()
