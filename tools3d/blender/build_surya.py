"""Build Surya (plush bunny) from smooth primitives in Blender and export a phone-ready GLB.

Run headless:
  blender.exe -b --factory-startup --python tools3d/blender/build_surya.py -- [<params.json> <out.glb> <renders dir>] [--poses]
Defaults (paths relative to the repo): tools3d/model/surya_params_fitted.json, art/surya/3d/model/surya_prim.glb,
art/surya/3d/renders. Check the result with tools3d/blender/check_glb.py.

Geometry is built in the params' space (model height 1, feet at y=0, faces +z, x>0 = character's left) and
converted to Blender's z-up space only when meshes and nodes are created; the glTF exporter (+Y up) converts it back.
Node names and pivots are the ones the three.js puppet drives: body > head > earL/earR/lidL/lidR/mouth > tongue,
body > armL/armR/legL/legR/tail. --poses also renders pose checks (blink, open mouth, swung limbs).

Fur contract (the three.js viewer grows shell fur on top of these meshes):
  - Every exported mesh node carries extras.fur (three.js: mesh.userData.fur; the mesh's own extras say the same):
    the fur length in model units, 0 = no fur. FUR_LEN below is the single source:
      head_skin, neck 0.014 | body_skin 0.016 | earL/earR_skin 0.008 | armL/armR_skin, forearmL/R 0.013 | pawL/pawR 0.008
      legL/legR_skin 0.013 | footL/footR 0.012 | tail_skin 0.024 | tuft 0.018 | muzzle 0.008
      0 for lidL/lidR_shell, eyeL/eyeR (+ _shine), nose, smile, mouth_inner, tongue_mesh, arm bands, scarf, scarf_tail, ear inners.
  - Each furry primitive is the fitted one shrunk inward by its fur length (radii and capsule radius minus fur,
    same centre), so mesh + fur matches the fitted silhouette. Eyes, nose, smile, mouth pivot, cheek blush, scarf
    tail and arm bands are placed on the OUTER surface (mesh offset by its fur), so the fur never buries them.
  - Decals painted into a furry mesh's vertex colours (belly, cheek blush, ear tips, darker underside) are fur
    too: tint the fur from the vertex colour x texture.
  - Every mesh node has exactly one primitive and one material, so there is no per-material fur: the shared
    `plush` material spans several fur lengths and carries no fur value.
"""
import json
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
POSES = "--poses" in ARGV
POSITIONAL = [a for a in ARGV if not a.startswith("--")]
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
DEFAULTS = [os.path.join(ROOT, "tools3d", "model", "surya_params_fitted.json"),
            os.path.join(ROOT, "art", "surya", "3d", "model", "surya_prim.glb"),
            os.path.join(ROOT, "art", "surya", "3d", "renders")]
if len(POSITIONAL) not in (0, 3):
    raise SystemExit("usage: blender -b --factory-startup --python build_surya.py -- "
                     "[<params.json> <out.glb> <renders dir>] [--poses]")
PARAMS_PATH, OUT_GLB, RENDERS_DIR = POSITIONAL or DEFAULTS

P = json.load(open(PARAMS_PATH, encoding="utf-8"))
COLOURS = P["colours"]
PARTS = P["parts"]
RIG = P.get("face_rig", {})
CLOSED_DEG = float(RIG.get("closed_deg", 75))

TILE = 0.12            # world units per repeat of the fur detail texture
EYE_R = 0.0265          # visible eye radius measured on surya_1_front.png (outer 51 x 53 px with the brown rim, 919 px per unit)
EYE_SINK = 0.0032        # the bead sits this far below the fur's outer surface
EYE_CAP_DEG = 18.0     # half-angle of the visible eye bead on its (large, sunk) eyeball sphere; see eye_and_lid()
TEX_FUR = 512
TEX_PLAID = 256
MAX_TRIS = 45000

# Plush corrections on top of the silhouette fit (the fitter matches outlines, not fabric volume).
# Arms, measured on the front picture's image-left arm (tools3d/fit/out/measurements.json "arms", crop_arm.png) and
# mirrored; front x is given for the +x arm. Shoulder -> elbow band -> wrist band -> mitten tip.
ARM_ELBOW = (0.1956, 0.3719)      # elbow band centre (x, y). Both band centres and the tip sit 0.004 below the
ARM_WRIST = (0.2737, 0.3211)      # wrist band centre      measured ones: that lines the fur outline up with the picture
ARM_TIP = (0.347, 0.2545)         # end of the mitten's axis (the measured outline tip is 0.3553, 0.2655)
ARM_SEG_R = (0.034, 0.0365)       # outline radius of the upper arm / the (fatter) forearm
ARM_BAND = (0.0225, 0.013)        # silver band: radius, width along the arm
PAW_R = 0.026                     # mitten half-width (its half-length comes from wrist -> tip)
MUZZLE_SCALE = (1.2, 1.07, 1.0)   # reference muzzle is wider and a touch taller than the fitted blob ...
MUZZLE_PROTRUDE = 0.016           # ... and sits flatter on the face (front this far in front of the head)
BELLY_RISE = 0.014     # belly panel height above the body surface
SCARF_MINOR = 0.025    # soft knitted band, 52 px tall on the picture (radial half-thickness; the fitter only places the ring)
SCARF_MINOR_Y = 0.026  # vertical half-height

# Fur lengths (model units) per part: see the fur contract in the module docstring.
FUR_LEN = {"head": 0.014, "lid": 0.0, "body": 0.016, "ear": 0.008, "arm": 0.013, "paw": 0.008, "leg": 0.013, "foot": 0.012,
           "tail": 0.024, "tuft": 0.018, "muzzle": 0.008}
# The viewer's shell fur reads as an outline about FUR_FILL x fur beyond the mesh: each furry part's OUTER shape is
# built to the picture's outline and the mesh is that shape inset by FUR_FILL x fur.
FUR_FILL = 0.12   # calibrated 2026-11-28: glb_silhouette.py --fill 0.11 best matches the real fur-page mask (IoU 0.99)

# Plush shaping (stuffed fabric, not perfect spheres). Unit-sphere space unless noted.
HEAD_SQUARE = 2.12     # superellipsoid exponent: a stuffed head is a little boxier than a sphere
HEAD_TOP_FLAT = 0.045  # crown drops by this fraction of the y radius (flatter forehead/top)
HEAD_CHEEK = 0.07      # lower cheeks bulge sideways by this fraction near the muzzle line
HEAD_BACK_NARROW = 0.07
HEAD_SQUASH = 0.02     # y shrinks by this, x grows by half of it
BODY_SQUARE = 2.15
BODY_PEAR = 0.08       # x/z scale 1 - BODY_PEAR * y: wider bottom, narrower under the scarf (was egg 0.06)
BODY_BELLY = 0.06      # front belly bulge
EAR_WIDEN = 0.16       # ear half-width x (0.94 + EAR_WIDEN * sin(pi s)) along the ear
EAR_FLAT = 0.9         # extra front/back flattening of the ear
EAR_CURL = (0.018, 0.006)   # tip bends back / outward by these (model units) at the very tip
# Legs and feet, measured on the front picture (cols 410-492 / 398-500, rows 830-958) and the side picture
# (leg z -0.059..+0.032, foot z -0.061..+0.088); outline sizes, mirrored for the -x side.
LEG_X, LEG_Z, LEG_R = 0.0656, -0.0135, 0.0449   # leg axis (x, z) and outline radius: a straight vertical cylinder
LEG_Y = (0.195, 0.056)                          # top (inside the body) and bottom (inside the foot) of the leg
FOOT_C = (0.0675, 0.0335, 0.0135)               # foot centre
FOOT_R = (0.0555, 0.0345, 0.0745)               # foot outline radii (superellipsoid, LIMB_SQUARE)
TOE_CREASE = ((-0.31, 0.31), 0.0055, 0.008)     # crease x offsets (fraction of the foot's x radius), half-width, depth
PAW_FLAT = 0.85
LIMB_SQUARE = 2.4      # paws and feet
LUMP_WAVE = 0.11       # wavelength of the stuffed-fabric lumpiness
LUMP_AMP = {"head": 0.003, "body": 0.0035, "limb": 0.002, "tail": 0.004}

# ---------------------------------------------------------------- colour helpers
def lin(name_or_rgb):
    c = np.asarray(COLOURS[name_or_rgb] if isinstance(name_or_rgb, str) else name_or_rgb, float) / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def normalize(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


# ---------------------------------------------------------------- geometry container
class Geo:
    """Closed polygon mesh in params space: verts (V,3), faces (tuples), per-loop uvs, optional per-vertex colour."""

    def __init__(self, verts, faces, uvs):
        self.v = np.asarray(verts, float)
        self.f = [tuple(int(i) for i in f) for f in faces]
        self.uv = list(uvs)
        self.col = None

    def tris(self):
        return sum(len(f) - 2 for f in self.f)

    def transform(self, R=None, t=None):
        if R is not None:
            self.v = self.v @ np.asarray(R).T
        if t is not None:
            self.v = self.v + np.asarray(t)
        return self

    def fix_orientation(self):
        """Make faces point outward (positive signed volume)."""
        vol = 0.0
        for f in self.f:
            p0 = self.v[f[0]]
            for k in range(1, len(f) - 1):
                vol += np.dot(p0, np.cross(self.v[f[k]], self.v[f[k + 1]]))
        if vol < 0:
            uv_new, i = [], 0
            faces = []
            for f in self.f:
                n = len(f)
                uv_new.extend(self.uv[i:i + n][::-1])
                faces.append(f[::-1])
                i += n
            self.f, self.uv = faces, uv_new
        return self

    def bvh(self):
        return BVHTree.FromPolygons([tuple(p) for p in self.v], self.f)


def merge(geos):
    v, f, uv, col, off = [], [], [], [], 0
    for g in geos:
        v.append(g.v)
        f.extend(tuple(i + off for i in face) for face in g.f)
        uv.extend(g.uv)
        if g.col is not None:
            col.append(g.col)
        off += len(g.v)
    out = Geo(np.vstack(v), f, uv)
    if len(col) == len(geos):
        out.col = np.vstack(col)
    return out


# ---------------------------------------------------------------- lattice surfaces (all-quad closed meshes)
CYCLIC = {0: (1, 2), 1: (2, 0), 2: (0, 1)}


def lattice_surface(n):
    """Surface of an integer box lattice [0..nx]x[0..ny]x[0..nz]: lattice points (V,3) and outward quads."""
    index, pts, quads = {}, [], []

    def vid(p):
        key = tuple(p)
        if key not in index:
            index[key] = len(pts)
            pts.append(key)
        return index[key]

    for a in range(3):
        b, c = CYCLIC[a]
        for side, sgn in ((0, -1), (n[a], 1)):
            for i in range(n[b]):
                for j in range(n[c]):
                    corners = []
                    for di, dj in ((0, 0), (1, 0), (1, 1), (0, 1)):
                        p = [0, 0, 0]
                        p[a], p[b], p[c] = side, i + di, j + dj
                        corners.append(vid(p))
                    quads.append((corners if sgn > 0 else corners[::-1], a))
    return np.array(pts, int), quads


def lattice_geo(n, position_fn, arcs):
    """position_fn maps lattice points (V,3 ints) to positions; arcs[axis][i] gives world arc length for UVs."""
    L, quads = lattice_surface(n)
    verts = position_fn(L)
    faces, uvs = [], []
    for corners, a in quads:
        b, c = CYCLIC[a]
        faces.append(corners)
        for ci in corners:
            uvs.append((arcs[b][L[ci][b]] / TILE, arcs[c][L[ci][c]] / TILE))
    return Geo(verts, faces, uvs).fix_orientation()


def axis_coords(n_half, core, r, n_core):
    """Lattice coordinates along one axis of a rounded box: equal-angle caps (tan warp) around a linear core."""
    u = np.linspace(1.0, 0.0, n_half + 1)
    left = -(core + np.tan(u * np.pi / 4))
    left_arc = -(core * r + r * u * np.pi / 4)
    if core > 0:
        mid = np.linspace(-core, core, n_core + 1)
        pos = np.concatenate([left[:-1], mid, -left[::-1][1:]])
        arc = np.concatenate([left_arc[:-1], mid * r, -left_arc[::-1][1:]])
    else:
        pos = np.concatenate([left, -left[::-1][1:]])
        arc = np.concatenate([left_arc, -left_arc[::-1][1:]])
    return pos, arc


def rounded_box(r, cores=(0.0, 0.0, 0.0), N=8):
    """Rounded box of corner radius r around a core box of half extents cores (world units); sphere when cores=0.
    Built as an all-quad cube-sphere lattice cast onto the rounded surface."""
    seg = r * (np.pi / 2) / N
    axes = []
    for c in cores:
        core = c / r
        n_core = max(1, int(round(2 * c / seg))) if c > 0 else 0
        axes.append(axis_coords(N // 2, core, r, n_core))
    core_vec = np.array(cores) / r

    def fn(L):
        p = np.stack([axes[k][0][L[:, k]] for k in range(3)], 1)
        c = np.clip(p, -core_vec, core_vec)
        d = p - c
        return (c + normalize(d)) * r

    return lattice_geo([len(a[0]) - 1 for a in axes], fn, [a[1] for a in axes])


def frame_from_axis(Y, front=(0.0, 0.0, 1.0)):
    """Rotation whose columns are X, Y, Z with Y along the given axis and Z as close as possible to `front`."""
    Y = normalize(Y)
    Z = np.asarray(front, float) - Y * np.dot(Y, front)
    if np.linalg.norm(Z) < 1e-6:
        Z = np.array([1.0, 0.0, 0.0]) - Y * Y[0]
    Z = normalize(Z)
    X = np.cross(Y, Z)
    return np.column_stack([X, Y, Z])


def ellipsoid(centre, radii, N=10, R=None, egg=0.0, shape=None):
    """shape(u) -> u reshapes the unit sphere before the radii are applied (plush deformations)."""
    radii = np.asarray(radii, float)
    g = rounded_box(1.0, N=N)
    for k in range(len(g.uv)):  # scale UV arc lengths to the mean radius
        g.uv[k] = (g.uv[k][0] * radii.mean(), g.uv[k][1] * radii.mean())
    p = g.v if shape is None else shape(g.v)
    if egg:
        s = 1.0 - egg * p[:, 1]
        p[:, 0] *= s
        p[:, 2] *= s
    g.v = p * radii
    return g.transform(R, centre)


def capsule(a, b, r, flatten=1.0, N=8, taper=None):
    """taper=(fa, fb): the radius is scaled from fa at a to fb at b (linear along the axis, caps follow)."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    L = np.linalg.norm(b - a)
    g = rounded_box(r, cores=(0.0, L / 2, 0.0), N=N)
    g.v[:, 2] *= flatten
    if taper:
        s = np.clip(g.v[:, 1] / L + 0.5, 0, 1)
        f = taper[0] + (taper[1] - taper[0]) * s
        g.v[:, 0] *= f
        g.v[:, 2] *= f
    return g.transform(frame_from_axis(b - a), (a + b) / 2)


def stub(a, b, r, caps=(1.0, 1.0), N=8):
    """Fat round bar whose flat-ish outer ends lie exactly at a and b: the end caps are hemispheres of radius r
    squashed along the axis by caps=(at a, at b) (1 = a capsule's round end, small = nearly flat)."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    L = np.linalg.norm(b - a)
    h = max(0.5 * (L - r * (caps[0] + caps[1])), 1e-4)
    g = rounded_box(r, cores=(0.0, h, 0.0), N=N)
    y = g.v[:, 1]
    g.v[:, 1] = np.where(y > h, h + (y - h) * caps[1], np.where(y < -h, -h + (y + h) * caps[0], y))
    mid = a + (b - a) * ((r * caps[0] + h) / L)
    return g.transform(frame_from_axis(b - a), mid)


def squarer(u, p):
    """Unit-sphere points -> superellipsoid of exponent p (p > 2: boxier, axis extremes unchanged)."""
    return u / ((np.abs(u) ** p).sum(-1, keepdims=True) ** (1.0 / p))


def vertex_normals(geo):
    T = np.array([(f[0], f[k], f[k + 1]) for f in geo.f for k in range(1, len(f) - 1)])
    v = geo.v
    c = np.cross(v[T[:, 1]] - v[T[:, 0]], v[T[:, 2]] - v[T[:, 0]])
    n = np.zeros_like(v)
    for k in range(3):
        np.add.at(n, T[:, k], c)
    return normalize(n)


def offset(geo, d):
    """The surface `d` outward along the vertex normals (for a furry mesh: where the fur tips end)."""
    return Geo(geo.v + vertex_normals(geo) * d, geo.f, geo.uv)


def lumps(geo, amp, seed, weight=None, wavelength=LUMP_WAVE):
    """Low-frequency stuffed-fabric lumpiness: a smooth sum of plane waves (seamless), displaced along normals."""
    rng = np.random.default_rng(seed)
    k = normalize(rng.normal(size=(7, 3))) * (2 * np.pi / wavelength) * rng.uniform(0.75, 1.3, (7, 1))
    h = np.tanh(np.cos(geo.v @ k.T + rng.uniform(0, 2 * np.pi, 7)).sum(1) / np.sqrt(3.5))
    if weight is not None:
        h = h * weight
    geo.v = geo.v + vertex_normals(geo) * (amp * h)[:, None]
    return geo


class Hull:
    """Ray/inside queries on an outer (mesh + fur) surface, in params space."""

    def __init__(self, geo):
        self.bvh = geo.bvh()

    def front_z(self, x, y):
        hit = self.bvh.ray_cast(Vector((float(x), float(y), 2.0)), Vector((0.0, 0.0, -1.0)), 4.0)[0]
        return hit[2] if hit is not None else -np.inf

    def top_y(self, x, z):
        hit = self.bvh.ray_cast(Vector((float(x), 2.0, float(z))), Vector((0.0, -1.0, 0.0)), 4.0)[0]
        return hit[1] if hit is not None else -np.inf

    def front_point(self, x, y, d=0.008):
        """Point seen from the front at (x, y) and a smooth normal from neighbouring hits (not one facet's)."""
        P = lambda a, b: np.array([a, b, self.front_z(a, b)])
        n = normalize(np.cross(P(x + d, y) - P(x - d, y), P(x, y + d) - P(x, y - d)))
        return P(x, y), n

    def inside(self, pts):
        out = np.zeros(len(pts), bool)
        for i, p in enumerate(pts):
            loc, nrm, _, _ = self.bvh.find_nearest(Vector(p))
            out[i] = loc is not None and (Vector(p) - loc).dot(nrm) < 0
        return out


def torus(major, minor, nu=48, nv=12, minor_y=None, wobble=0.0, square=1.0, knit=0.0, ribs=0):
    """Torus around the y axis, all quads; minor_y gives an elliptical cross-section height. square < 1 makes the
    cross-section a rounded rectangle (superellipse, like a folded band); knit adds `ribs` soft puffs around the ring."""
    minor_y = minor if minor_y is None else minor_y
    verts = []
    for i in range(nu):
        u = 2 * np.pi * i / nu
        puff = (1 + wobble * np.sin(7 * u)) * (1 + knit * np.cos(ribs * u))
        rr = minor * puff
        for j in range(nv):
            w = 2 * np.pi * j / nv
            cw, sw = np.cos(w), np.sin(w)
            cw, sw = np.sign(cw) * abs(cw) ** square, np.sign(sw) * abs(sw) ** square
            rad = major + rr * cw
            verts.append((rad * np.cos(u), minor_y * puff * sw, rad * np.sin(u)))
    faces, uvs = [], []
    su, sv = 2 * np.pi * major / nu / TILE, 2 * np.pi * minor / nv / TILE
    for i in range(nu):
        for j in range(nv):
            corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            faces.append([(ci % nu) * nv + (cj % nv) for ci, cj in corners])
            uvs.extend((ci * su, cj * sv) for ci, cj in corners)
    return Geo(verts, faces, uvs).fix_orientation()


def catmull_rom(points, samples):
    P = np.asarray(points, float)
    P = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    out = []
    nseg = len(P) - 3
    for s in np.linspace(0, nseg, samples):
        i = min(int(s), nseg - 1)
        t = s - i
        p0, p1, p2, p3 = P[i:i + 4]
        out.append(0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                          + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
    return np.array(out)


def tube(path, radius, nring=8):
    """Closed tube along a polyline, radius tapering to points at both ends (pole vertices)."""
    n = len(path)
    tang = np.gradient(path, axis=0)
    tang = normalize(tang)
    verts, faces, uvs = [], [], []
    ts = np.linspace(0, 1, n)
    taper = np.clip(np.sin(np.pi * ts) * 2.2, 0, 1) ** 0.5
    for k in range(1, n - 1):
        R = frame_from_axis(tang[k])
        for j in range(nring):
            w = 2 * np.pi * j / nring
            verts.append(path[k] + radius * taper[k] * (np.cos(w) * R[:, 0] + np.sin(w) * R[:, 2]))
    start, end = len(verts), len(verts) + 1
    verts += [path[0], path[-1]]
    rings = n - 2
    for k in range(rings - 1):
        for j in range(nring):
            j2 = (j + 1) % nring
            faces.append([k * nring + j, (k + 1) * nring + j, (k + 1) * nring + j2, k * nring + j2])
    for j in range(nring):
        j2 = (j + 1) % nring
        faces.append([start, j, j2])
        faces.append([end, (rings - 1) * nring + j2, (rings - 1) * nring + j])
    for f in faces:
        uvs.extend((0.0, 0.0) for _ in f)
    return Geo(verts, faces, uvs).fix_orientation()


def disc(u, v):
    """Square [0,1]^2 -> unit disc (FG squircle mapping) so shell patches stay all-quad."""
    x, y = 2 * u - 1, 2 * v - 1
    return x * np.sqrt(1 - y * y / 2), y * np.sqrt(1 - x * x / 2)


def shell_patch(nu, nv, outer_fn, inner_fn, size):
    """Thin closed shell over a [0,1]^2 parameter square: outer_fn/inner_fn(u, v) -> (k,3) positions."""
    def fn(L):
        u, v, w = L[:, 0] / nu, L[:, 1] / nv, L[:, 2]
        out = np.empty((len(L), 3))
        o, i = w == 1, w == 0
        out[o] = outer_fn(u[o], v[o])
        out[i] = inner_fn(u[i], v[i])
        return out
    arcs = [np.linspace(0, size[0], nu + 1), np.linspace(0, size[1], nv + 1), np.array([0.0, 0.003])]
    return lattice_geo((nu, nv, 1), fn, arcs)


def conform_patch(host, centre, axis_x, axis_y, rx, ry, height, nu=10, nv=12, sink=0.002, depth=0.008):
    """Soft raised patch sewn onto a host mesh: points of an elliptical disc projected onto the host along the
    patch normal; the outer layer bulges by `height` and dips under the host at the rim, the inner layer is buried."""
    bvh = host.bvh()
    X, Y = normalize(axis_x), normalize(axis_y)
    Nrm = normalize(np.cross(X, Y))
    centre = np.asarray(centre, float)

    def surf(u, v):
        x, y = disc(u, v)
        pts = []
        for xi, yi in zip(x, y):
            origin = centre + X * xi * rx + Y * yi * ry + Nrm * 0.3
            hit = bvh.ray_cast(Vector(origin), Vector(-Nrm), 1.0)[0]
            pts.append(np.array(hit) if hit is not None else origin - Nrm * 0.3)
        rho2 = x * x + y * y
        return np.array(pts), rho2

    def outer(u, v):
        p, rho2 = surf(u, v)
        bump = height * np.clip(1 - rho2, 0, 1) ** 0.6 - sink
        return p + Nrm * bump[:, None]

    def inner(u, v):
        p, _ = surf(u, v)
        return p - Nrm * depth

    return shell_patch(nu, nv, outer, inner, (2 * rx, 2 * ry))


# ---------------------------------------------------------------- textures
def periodic_noise(n, f_lo, f_hi, aniso=1.0, seed=0):
    rng = np.random.default_rng(seed)
    F = np.fft.fft2(rng.normal(size=(n, n)))
    fy = np.fft.fftfreq(n)[:, None] * n
    fx = np.fft.fftfreq(n)[None, :] * n
    f = np.sqrt((fx / aniso) ** 2 + (fy * aniso) ** 2)
    filt = np.exp(-(f / f_hi) ** 2) * (1 - np.exp(-(f / f_lo) ** 2))
    out = np.real(np.fft.ifft2(F * filt))
    return out / (out.std() + 1e-9)


def make_image(name, rgb, non_color=False):
    n = rgb.shape[0]
    img = bpy.data.images.new(name, n, n, alpha=False)
    rgba = np.concatenate([rgb, np.ones((n, n, 1))], axis=2).astype(np.float32)
    img.pixels.foreach_set(rgba.ravel())
    img.file_format = "JPEG"
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    img.pack()
    return img


def fur_textures():
    """Tileable plush detail: albedo variation (multiplies the vertex colour) and a matching normal map.
    Frequencies are in repeats per tile (TILE world units): clumps and tufts land at 2-10 px in the 768 px renders
    and on a phone, so the pile reads as fur instead of averaging away."""
    n = TEX_FUR
    clump = periodic_noise(n, 2, 9, 1.0, 1)
    tuft = periodic_noise(n, 10, 34, 2.5, 2)
    fine = periodic_noise(n, 34, 110, 2.0, 3)
    alb = np.clip(0.90 + 0.045 * clump + 0.05 * tuft + 0.03 * fine, 0.70, 1.0)
    albedo = make_image("fur_albedo", np.repeat(alb[:, :, None], 3, axis=2))
    h = 0.45 * clump + 0.75 * tuft + 0.45 * fine
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    s = 0.55 / (np.sqrt((gx ** 2 + gy ** 2).mean()) + 1e-9)
    nrm = normalize(np.stack([-gx * s, -gy * s, np.ones_like(h)], 2))
    normal = make_image("fur_normal", nrm * 0.5 + 0.5, non_color=True)
    return albedo, normal, float(alb.mean())


def plaid_texture():
    n = TEX_PLAID
    red, light = np.asarray(COLOURS["scarf_red"], float), np.asarray(COLOURS["scarf_light"], float)
    red = red * 0.88 + light * 0.12                  # muted, like the picture's washed wool
    dark = red * 0.78
    t = (np.arange(n) * 3 // 2) % 128               # three repeats per tile: a finer check

    def stripe(t):
        c = np.tile(red, (len(t), 1))
        c[(t < 30)] = red * 0.5 + light * 0.5        # broad soft cream band
        c[(t >= 12) & (t < 17)] = red * 0.15 + light * 0.85
        c[(t >= 70) & (t < 75)] = red * 0.3 + light * 0.7
        c[(t >= 96) & (t < 118)] = dark
        return c

    warp = stripe(t)[None, :, :].repeat(n, 0)       # varies along x
    weft = stripe(t)[:, None, :].repeat(n, 1)       # varies along y
    yy, xx = np.mgrid[0:n, 0:n]
    twill = (((xx + yy) // 2) % 2 == 0)[:, :, None]
    rgb = np.where(twill, warp, weft) / 255.0
    rgb = rgb * (0.94 + 0.06 * periodic_noise(n, 30, 120, 1.0, 7)[:, :, None].clip(-1, 1))
    return make_image("scarf_plaid", np.clip(rgb, 0, 1))   # sRGB image data


# ---------------------------------------------------------------- materials
def new_material(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    return m, nt, nt.nodes["Principled BSDF"]


def sock(node, ident):
    return next(s for s in node.inputs if s.identifier == ident)


def out_sock(node, ident):
    return next(s for s in node.outputs if s.identifier == ident)


def vertex_colour_base(nt, bsdf, image=None):
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Col"
    if image is None:
        nt.links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
        return
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs[0].default_value = 1.0
    nt.links.new(tex.outputs["Color"], sock(mix, "A_Color"))
    nt.links.new(vc.outputs["Color"], sock(mix, "B_Color"))
    nt.links.new(out_sock(mix, "Result_Color"), bsdf.inputs["Base Color"])


def normal_map(nt, bsdf, image, strength):
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nm.inputs["Strength"].default_value = strength
    nt.links.new(tex.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])


def sheen(b, weight, tint, roughness):
    """Sheen with the weight folded into the tint: the glTF exporter writes Sheen Tint as sheenColorFactor and
    ignores Sheen Weight, so weight 1 with a scaled tint renders the same in Blender and in three.js."""
    b.inputs["Sheen Weight"].default_value = 1.0
    b.inputs["Sheen Tint"].default_value = (*(weight * np.asarray(tint, float)), 1.0)
    b.inputs["Sheen Roughness"].default_value = roughness


def make_materials(fur_albedo, fur_normal, plaid):
    """Plush = matte velvet: full roughness, almost no specular, a warm sheen at grazing angles. Only the eye beads
    are glossy and the arm bands mildly metallic."""
    M = {}
    m, nt, b = new_material("plush")
    vertex_colour_base(nt, b, fur_albedo)
    normal_map(nt, b, fur_normal, 0.2)     # stronger maps showed cube-face patches in Eevee; the albedo carries the pile
    b.inputs["Roughness"].default_value = 1.0
    b.inputs["Specular IOR Level"].default_value = 0.05
    sheen(b, 0.4, (1.0, 0.86, 0.62), 0.45)
    M["plush"] = m

    m, nt, b = new_material("eye")
    vertex_colour_base(nt, b)             # painted in eye_and_lid(): dark core, brown rim, soft reflection
    b.inputs["Roughness"].default_value = 0.55      # soft, not a mirror: the picture shows only a faint reflection
    b.inputs["Specular IOR Level"].default_value = 0.15
    M["eye"] = m

    m, nt, b = new_material("eye_shine")
    b.inputs["Base Color"].default_value = (1, 1, 1, 1)
    b.inputs["Roughness"].default_value = 0.3
    b.inputs["Emission Color"].default_value = (1, 1, 1, 1)
    b.inputs["Emission Strength"].default_value = 0.45
    M["shine"] = m

    m, nt, b = new_material("nose")
    b.inputs["Base Color"].default_value = (*lin("nose"), 1.0)
    b.inputs["Roughness"].default_value = 0.8
    b.inputs["Specular IOR Level"].default_value = 0.1
    sheen(b, 0.3, (1.0, 0.85, 0.85), 0.4)
    M["nose"] = m

    m, nt, b = new_material("mouth")
    vertex_colour_base(nt, b)
    b.inputs["Roughness"].default_value = 0.9
    b.inputs["Specular IOR Level"].default_value = 0.1
    M["mouth"] = m

    m, nt, b = new_material("band")
    b.inputs["Base Color"].default_value = (*lin("band"), 1.0)
    b.inputs["Metallic"].default_value = 0.4
    b.inputs["Roughness"].default_value = 0.45
    M["band"] = m

    m, nt, b = new_material("scarf")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = plaid
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    normal_map(nt, b, fur_normal, 0.25)
    b.inputs["Roughness"].default_value = 1.0
    b.inputs["Specular IOR Level"].default_value = 0.05
    sheen(b, 0.35, (1.0, 0.8, 0.78), 0.5)
    M["scarf"] = m
    return M


# ---------------------------------------------------------------- Blender objects
def to_b(p):
    """params space (y up, +z front) -> Blender (z up, -y front)."""
    p = np.asarray(p, float)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)


NODES = {}      # name -> (empty object, joint in params space)
MESHES = []     # (object, triangles)


def make_node(name, joint, parent):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_size = 0.03
    bpy.context.scene.collection.objects.link(obj)
    joint = np.asarray(joint, float)
    if parent is not None:
        pobj, pjoint = NODES[parent]
        obj.parent = pobj
        obj.location = Vector(to_b(joint - pjoint))
    else:
        obj.location = Vector(to_b(joint))
    NODES[name] = (obj, joint)
    return obj


def make_mesh(name, geo, material, node, fur=0.0):
    """fur: fur length (model units) exported as glTF extras on the node and the mesh (three.js userData.fur)."""
    pobj, pjoint = NODES[node]
    me = bpy.data.meshes.new(name)
    me["fur"] = float(fur)
    me.from_pydata([tuple(p) for p in to_b(geo.v - pjoint)], [], geo.f)
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    uv = me.uv_layers.new(name="UVMap")
    uv.data.foreach_set("uv", np.asarray(geo.uv, np.float32).ravel())
    if geo.col is not None:
        attr = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        rgba = np.hstack([np.clip(geo.col, 0, 1), np.ones((len(geo.v), 1))]).astype(np.float32)
        attr.data.foreach_set("color", rgba.ravel())
        me.color_attributes.active_color = attr
    me.materials.append(material)
    me.update()
    obj = bpy.data.objects.new(name, me)
    obj["fur"] = float(fur)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = pobj
    MESHES.append((obj, geo.tris()))
    return obj


def paint(geo, colour):
    geo.col = np.tile(colour, (len(geo.v), 1))
    return geo


# ---------------------------------------------------------------- eyes and lids
def fib_dirs(n):
    i = np.arange(n) + 0.5
    phi = np.arccos(1 - 2 * i / n)
    th = np.pi * (1 + 5 ** 0.5) * i
    return np.stack([np.cos(th) * np.sin(phi), np.cos(phi), np.sin(th) * np.sin(phi)], 1)


def eye_and_lid(side, eye, hull, fur, skin):
    """Glossy bead eye + highlight + upper-lid shell.

    A rigid lid that swings closed by only `closed_deg` about the eye centre can cover the whole visible bead only
    if the bead spans less than that angle as seen from the pivot. So the bead is the visible cap (half-angle
    EYE_CAP_DEG) of a larger eyeball sunk into the head: same visible size as the params' sphere (radius = visible
    radius), centred on the head's OUTER (skin + fur) surface at the params' (x, y), so the fur never buries it;
    the lidL/lidR pivot is that eyeball's centre. At rest the whole lid sits inside the head skin (`skin`, a Hull
    of the head mesh), so no brow shows above the open eye; the build stops if any resting lid vertex is outside."""
    a = min(float(eye["radius"]), EYE_R) * 1.01    # the deeper-set rim hides a little under the fur
    al = math.radians(EYE_CAP_DEG)
    x, y = eye["centre"][0], eye["centre"][1]
    s, n = hull.front_point(x, y)
    s = s - n * EYE_SINK
    re = a / math.sin(al)
    e = s - n * re * math.cos(al)
    F = frame_from_axis(np.cross(n, [1.0, 0, 0]), n)   # columns: t1, t2, n
    t1, t2 = F[:, 0], F[:, 1]

    def cap(radius, ext):
        def fn(u, v):
            px, py = disc(u, v)
            rho = np.sqrt(px * px + py * py)
            th = rho * ext
            with np.errstate(invalid="ignore", divide="ignore"):
                cx, cy = np.where(rho > 0, px / rho, 0), np.where(rho > 0, py / rho, 0)
            d = (np.cos(th)[:, None] * n + np.sin(th)[:, None] * (cx[:, None] * t1 + cy[:, None] * t2))
            return e + radius * d
        return fn

    # the cap stops at the visible half-angle: a wider cap pokes through the head skin all round, so the eye reads
    # bigger than EYE_R and its rim surfaces beside the eye as a faint arc
    ext = al + math.radians(1)
    # the bead's rim wall reaches below the skin (outer surface - fur), so no gap opens under the fur
    bead = shell_patch(18, 18, cap(re, ext), cap(re - 0.008 - FUR_LEN["head"], ext), (2 * a, 2 * a))

    hdir = normalize(n + np.array([-0.13, 0.17, 0.0]))
    # painted like the picture: brown-black bead, a lighter brown rim, a soft grey reflection around the small highlight
    bd = bead.v - e
    bd /= np.linalg.norm(bd, axis=1, keepdims=True)
    rho = np.arccos(np.clip(bd @ n, -1, 1)) / al
    core, rim, glow = np.array(lin("eye")), np.array(lin((58, 36, 22))), np.array(lin((150, 152, 158)))
    col = core + (rim - core) * smoothstep(0.72, 0.98, rho)[:, None]
    hl = np.exp(-(np.arccos(np.clip(bd @ hdir, -1, 1)) / (0.42 * al)) ** 2) * 0.32
    low = np.exp(-(np.arccos(np.clip(bd @ normalize(n + np.array([0.10, -0.16, 0.0])), -1, 1)) / (0.5 * al)) ** 2) * 0.10
    bead.col = col + (glow - col) * (hl + low)[:, None]
    shine = ellipsoid(e + hdir * (re + 0.0002), (0.0023, 0.0023, 0.0008), N=4, R=frame_from_axis(np.cross(hdir, [1.0, 0, 0]), hdir))

    # lid shell: lune between two meridian planes through the x axis at the eye centre; thinner than before
    # (fur grows on top of it), still clear of the bead
    r_out, r_in = re + 0.0035, re + 0.0015
    dirs = fib_dirs(40000)
    dirs = dirs[(dirs @ n) > math.cos(ext)]
    vis = dirs[~hull.inside(e + dirs * re)]
    vy = vis[:, 1] * re
    margin = math.radians(2.5)
    C = math.radians(CLOSED_DEG)
    bot_needed = math.asin(max(-1.0, vy.min() / r_out)) - 3 * margin    # closed lower edge must reach this (seen from slightly below too)
    top_needed = math.asin(min(1.0, vy.max() / r_out)) + margin         # rest lower edge must clear this
    lo_min, lo_max = top_needed - C, bot_needed
    if lo_min <= lo_max:
        lo_c = lo_max        # closed edge just past the bead's bottom -> the resting lid is as far up/in as it can be
    else:
        lo_c = lo_max
        print(f"WARNING {side}: closed_deg {CLOSED_DEG} < bead span; lid overlaps the open eye by "
              f"{math.degrees(lo_min - lo_max):.1f} deg so that it closes fully")
    phi_vis = np.arctan2(vis[:, 1], vis[:, 2])
    hi_c = max(phi_vis.max() + math.radians(14), lo_c + math.radians(60))
    gam = np.arccos(np.clip(vis[:, 0], -1, 1))
    g0, g1 = max(gam.min() - math.radians(12), math.radians(8)), min(gam.max() + math.radians(12), math.radians(172))

    def lid(radius):
        def fn(u, v):
            g = g0 + u * (g1 - g0)
            ph = lo_c + C + v * (hi_c - lo_c)        # rest pose = closed pose rotated back by closed_deg
            return e + radius * np.stack([np.cos(g), np.sin(g) * np.sin(ph), np.sin(g) * np.cos(ph)], 1)
        return fn

    lid_geo = paint(shell_patch(12, 10, lid(r_out), lid(r_in), (0.08, 0.06)), fur)
    hidden = skin.inside(lid_geo.v)
    if not hidden.all():
        raise SystemExit(f"lid{side}: {int((~hidden).sum())} of {len(hidden)} resting lid vertices are outside the head "
                         f"skin (would show as a brow); lower EYE_CAP_DEG or the lid's span")
    print(f"lid{side}: all {len(hidden)} resting lid vertices are inside the head skin")
    print(f"{side}: eyeball r {re:.4f} centre {np.round(e, 4)}; lid closed lower edge {math.degrees(lo_c):.1f} deg, "
          f"rest {math.degrees(lo_c + C):.1f} deg (bead top needs >= {math.degrees(top_needed):.1f}, "
          f"bottom needs <= {math.degrees(bot_needed):.1f})")
    return e, bead, shine, lid_geo


# Scarf tail corners measured on surya_1_front.png (x, y): the cloth hangs from under the ring on the character's
# right, leans a little towards the middle and ends in a slanted, frayed edge.
TAIL_QUAD = dict(tl=(-0.105, 0.452), tr=(-0.0495, 0.452), bl=(-0.091, 0.362), br=(-0.043, 0.392))
TAIL_FRINGE = 0.021


def scarf_tail(tl, host, thick=0.006, nu=10, nv=14):
    """Hanging scarf end: a cloth strip (TAIL_QUAD) that starts tucked inside the ring's front, lies on the ring and
    drapes down in front of the chest (never closer than a small gap to the host), with a fringe of loose threads."""
    bvh = host.bvh()
    q = {k: np.asarray(p, float) for k, p in TAIL_QUAD.items()}
    rng = np.random.default_rng(11)

    def host_z(x, y):
        hit = bvh.ray_cast(Vector((x, y, 1.0)), Vector((0.0, 0.0, -1.0)), 2.0)[0]
        return hit[2] if hit is not None else -1.0

    us, vs = np.linspace(0, 1, nu + 1), np.linspace(0, 1, nv + 1)
    Z = np.zeros((nu + 1, nv + 1))
    XY = np.zeros((nu + 1, nv + 1, 2))
    length = 0.5 * (np.linalg.norm(q["bl"] - q["tl"]) + np.linalg.norm(q["br"] - q["tr"]))
    for i, u in enumerate(us):
        prev = None
        for j, v in enumerate(vs):
            x, y = (q["tl"] + (q["tr"] - q["tl"]) * u) * (1 - v) + (q["bl"] + (q["br"] - q["bl"]) * u) * v
            x += 0.0015 * math.sin(7.0 * v + 2.0 * u)                    # cloth is never ruler-straight
            z = host_z(x, y) + 0.003 + 0.0025 * math.sin(math.pi * u) * v   # a soft fold across the width
            if prev is not None:
                z = max(z, prev - 0.35 * length / nv)                  # drape, don't hug
            prev = z
            XY[i, j], Z[i, j] = (x, y), z
    Z[:, 0] -= 0.012                                                    # top edge tucked into the ring

    def layer(off):
        def fn(u, v):
            i = np.clip(np.rint(u * nu).astype(int), 0, nu)
            j = np.clip(np.rint(v * nv).astype(int), 0, nv)
            return np.stack([XY[i, j, 0], XY[i, j, 1], Z[i, j] + off], 1)
        return fn

    width = np.linalg.norm(q["tr"] - q["tl"])
    parts = [shell_patch(nu, nv, layer(thick), layer(0.0), (width, length))]
    down = normalize(0.5 * (q["bl"] - q["tl"] + q["br"] - q["tr"]))
    n_thr = 15
    for k in range(n_thr):                                               # frayed end: loose threads of uneven length
        u = (k + 0.5) / n_thr
        i = min(nu, int(round(u * nu)))
        p0 = np.array([*(q["bl"] + (q["br"] - q["bl"]) * u), Z[i, nv] + 0.5 * thick])
        p0[:2] -= down[:2] * 0.003
        ln = TAIL_FRINGE * (0.55 + 0.6 * rng.random())
        splay = np.array([rng.normal(0, 0.18), 0.0, 0.3 + abs(rng.normal(0.0, 0.12))])   # outward: clear of the belly fur
        d = normalize(np.array([down[0], down[1], 0.0]) + splay)
        mid = p0 + d * ln * 0.5 + np.array([rng.normal(0, 0.0012), 0, rng.normal(0, 0.0012)])
        thread = tube(np.array([p0, mid, p0 + d * ln + (mid - p0 - d * ln * 0.5) * 2.0]), 0.0013, nring=5)
        thread.uv = [(0.02 + 0.5 * (k % 2), 0.02 + 0.5 * ((k // 2) % 2)) for _ in thread.uv]   # a red or a light thread
        parts.append(thread)
    return merge(parts)


# ---------------------------------------------------------------- build
def build():
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)

    fur_albedo, fur_normal, alb_mean = fur_textures()
    M = make_materials(fur_albedo, fur_normal, plaid_texture())

    def fabric(name):          # vertex colour compensating for the albedo texture's mean
        return np.clip(lin(name) / alb_mean, 0, 1)

    FUR, DARK, CREAM = fabric("fur"), fabric("fur_dark"), fabric("cream")

    head, body = PARTS["head"], PARTS["body"]
    make_node("body", body.get("joint", [0, 0, 0]), None)

    def shrunk(radii, fur):
        return np.asarray(radii, float) - FUR_FILL * fur

    def fit_report(name, outer, centre, radii):
        lo, hi = outer.v.min(0), outer.v.max(0)
        c, r = np.asarray(centre, float), np.asarray(radii, float)
        print(f"fit {name}: outer (mesh+fur) min {np.round(lo, 3)} max {np.round(hi, 3)} | "
              f"fitted min {np.round(c - r, 3)} max {np.round(c + r, 3)}")

    # body: pear-shaped plush shrunk by its fur; a little darker underneath, with the belly as a soft raised
    # cream panel of the same skin (displaced and painted, so it blends into the body instead of a stuck-on disc)
    def body_shape(u):
        u = squarer(u, BODY_SQUARE)
        x, y, z = u[:, 0], u[:, 1], u[:, 2]
        s = 1 - BODY_PEAR * y
        belly = BODY_BELLY * np.exp(-((y + 0.15) / 0.5) ** 2) * np.clip(z, 0, None) ** 2
        return np.stack([x * s, y, z * s + belly], 1)

    bf = FUR_LEN["body"]
    bg = lumps(ellipsoid(body["centre"], shrunk(body["radii"], bf), N=20, shape=body_shape), LUMP_AMP["body"], 11)
    yb = bg.v[:, 1]
    w = 0.35 * smoothstep(body["centre"][1] - 0.2 * body["radii"][1], body["centre"][1] - body["radii"][1], yb)
    col = FUR * (1 - w[:, None]) + DARK * w[:, None]
    bl = PARTS.get("belly")
    if bl:
        rx, ry = bl.get("radii", [bl.get("radius", 0.1)] * 2)
        nrm = vertex_normals(bg)
        front = smoothstep(0.05, 0.35, nrm[:, 2])
        rho = np.sqrt(((bg.v[:, 0] - bl["centre"][0]) / rx) ** 2 + ((bg.v[:, 1] - bl["centre"][1]) / ry) ** 2)
        rise = BELLY_RISE * smoothstep(1.12, 0.72, rho) * (0.8 + 0.2 * np.clip(1 - rho * rho, 0, 1)) * front
        bg.v = bg.v + nrm * rise[:, None]
        wc = smoothstep(1.03, 0.93, rho) * front
        col = col * (1 - wc[:, None]) + CREAM * wc[:, None]
    bg.col = col
    make_mesh("body_skin", bg, M["plush"], "body", bf)
    body_outer = offset(bg, FUR_FILL * bf)
    fit_report("body", body_outer, body["centre"], body["radii"])

    sc = PARTS.get("scarf")
    if sc:
        tilt = math.radians(8)
        Rx = np.array([[1, 0, 0], [0, math.cos(tilt), -math.sin(tilt)], [0, math.sin(tilt), math.cos(tilt)]])
        minor = max(float(sc["minor"]), SCARF_MINOR)
        ring = torus(sc["major"], minor, nu=72, nv=12, minor_y=max(float(sc["minor"]) * 1.1, SCARF_MINOR_Y),
                     wobble=0.02, square=0.8, knit=0.025, ribs=18)
        ring.transform(Rx, sc["centre"])
        make_mesh("scarf", ring, M["scarf"], "body")
        tl = sc.get("tail")
        if tl:   # drapes over the body's fur, not its skin
            make_mesh("scarf_tail", scarf_tail(tl, merge([body_outer, ring])), M["scarf"], "body")

    # head and face: a stuffed head, not a sphere -- boxier, flatter crown, chubby lower cheeks, narrower at the back
    def head_shape(u):
        u = squarer(u, HEAD_SQUARE)
        x, y, z = u[:, 0], u[:, 1], u[:, 2]
        y = y - HEAD_TOP_FLAT * np.clip(y, 0, None) ** 3
        cheek = np.exp(-((u[:, 1] + 0.32) / 0.3) ** 2) * smoothstep(-0.4, 0.4, z)
        x = x * (1 + HEAD_CHEEK * cheek) * (1 - HEAD_BACK_NARROW * np.clip(-z, 0, None) ** 2)
        return np.stack([x * (1 + 0.5 * HEAD_SQUASH), y * (1 - HEAD_SQUASH), z], 1)

    hf = FUR_LEN["head"]
    make_node("head", head["joint"], "body")
    hg = ellipsoid(head["centre"], shrunk(head["radii"], hf), N=14, shape=head_shape)
    face = smoothstep(0.45, 0.85, vertex_normals(hg)[:, 2])       # the face is stretched smooth
    lumps(hg, LUMP_AMP["head"], 21, weight=1 - 0.85 * face)
    head_outer = offset(hg, FUR_FILL * hf)
    head_hull = Hull(head_outer)
    fit_report("head", head_outer, head["centre"], head["radii"])
    col = np.tile(FUR, (len(hg.v), 1))
    w = 0.3 * smoothstep(head["centre"][1] - 0.35 * head["radii"][1], head["centre"][1] - head["radii"][1], hg.v[:, 1])
    col = col * (1 - w[:, None]) + DARK * w[:, None]
    for ck in ("cheekL", "cheekR"):
        c = PARTS.get(ck)
        if not c:
            continue
        p, n = head_hull.front_point(c["centre"][0], c["centre"][1])
        d = np.linalg.norm(hg.v - (p - n * hf), axis=1)
        wb = 0.75 * np.exp(-(d / (0.75 * c.get("radius", 0.045))) ** 2)
        col = col * (1 - wb[:, None]) + fabric(c.get("colour", "blush")) * wb[:, None]
    hg.col = col
    make_mesh("head_skin", hg, M["plush"], "head", hf)

    # neck filler: a sphere centred on the neck pivot, so turning the head never opens a gap above the scarf
    neck_r = (sc["major"] - 0.5 * max(float(sc["minor"]), SCARF_MINOR)) if sc else 0.1
    make_mesh("neck", paint(ellipsoid(head["joint"], [neck_r - FUR_FILL * hf] * 3, N=6), FUR), M["plush"], "head", hf)

    mz = PARTS.get("muzzle")
    face_hull = head_hull
    if mz:
        mf = FUR_LEN["muzzle"]
        r = np.asarray(mz["radii"], float) * MUZZLE_SCALE
        c = np.asarray(mz["centre"], float)
        c[2] = head_hull.front_z(c[0], c[1]) + MUZZLE_PROTRUDE - r[2]     # outer front as before
        mg = ellipsoid(c, r - FUR_FILL * mf, N=10, shape=lambda u: squarer(u, 2.2))
        make_mesh("muzzle", paint(mg, fabric(mz.get("colour", "cream"))), M["plush"], "head", mf)
        face_hull = Hull(merge([head_outer, offset(mg, FUR_FILL * mf)]))

    def face_z(x, y):
        return face_hull.front_z(x, y)

    ns = PARTS.get("nose")
    if ns:
        c = np.array(ns["centre"], float)
        c[2] = face_z(c[0], c[1]) + 0.5 * ns["radii"][2]
        make_mesh("nose", ellipsoid(c, ns["radii"], N=6), M["nose"], "head")

    for side in ("L", "R"):
        eye = PARTS.get("eye" + side)
        if not eye:
            continue
        e, bead, shine, lid = eye_and_lid(side, eye, head_hull, FUR, Hull(hg))
        make_mesh("eye" + side, bead, M["eye"], "head")
        make_mesh("eye" + side + "_shine", shine, M["shine"], "head")
        make_node("lid" + side, e, "head")
        make_mesh("lid" + side + "_shell", lid, M["plush"], "lid" + side, FUR_LEN["lid"])

    sm = PARTS.get("smile")
    mouth_col, tongue_col = lin("mouth"), lin("tongue")
    if sm:
        pts = np.asarray(sm["points"], float)
        pts[2, 1] = pts[1, 1] - 0.0015      # one gentle curve like the picture, not a W
        path = catmull_rom(pts, 28)
        path[:, 2] = [face_z(x, y) for x, y in path[:, :2]]
        make_mesh("smile", paint(tube(path, 0.4 * sm.get("thickness", 0.0035), nring=8), mouth_col), M["mouth"], "head")
        mc = pts.mean(0)
        mouth_joint = np.array([mc[0], mc[1], face_z(mc[0], mc[1]) - 0.010])
    else:
        mouth_joint = np.array([0.0, head["centre"][1] - 0.6 * head["radii"][1], head["radii"][2]])
    mouth = make_node("mouth", mouth_joint, "head")
    make_mesh("mouth_inner", paint(ellipsoid(mouth_joint, (0.030, 0.022, 0.012), N=6), mouth_col), M["mouth"], "mouth")
    make_node("tongue", mouth_joint + np.array([0.0, -0.010, 0.0]), "mouth")
    make_mesh("tongue_mesh", paint(ellipsoid(mouth_joint + np.array([0.0, -0.011, 0.005]), (0.016, 0.009, 0.0085), N=6),
                                   tongue_col), M["mouth"], "tongue")

    tf = PARTS.get("tuft")
    if tf:
        # a few uneven lumps rooted in the scalp (the long tuft fur makes them fluffy): base point, offset,
        # mesh radii (fur excluded), lean outward about z (deg)
        C = np.asarray(tf["centres"], float)
        mid = lambda i, j: (C[i] + C[j]) / 2
        skin = Hull(hg)
        spec = [(C[0], (-0.004, 0.0, 0.004), (0.011, 0.019, 0.010), 16),
                (C[1], (0.002, 0.0, -0.003), (0.013, 0.024, 0.012), -4),
                (C[2], (0.005, 0.0, 0.002), (0.010, 0.017, 0.010), -20),
                (mid(0, 1), (0.0, 0.0, 0.016), (0.008, 0.012, 0.008), 8),
                (mid(1, 2), (0.0, 0.0, -0.014), (0.009, 0.014, 0.009), -12)]
        balls = []
        for base, off, rad, lean in spec:
            x, z = base[0] + off[0], base[2] + off[2]
            cl, sl = math.cos(math.radians(lean)), math.sin(math.radians(lean))
            Rz = np.array([[cl, -sl, 0], [sl, cl, 0], [0, 0, 1]])
            c = np.array([x, skin.top_y(x, z) - 0.004 + rad[1] * cl, z])     # rooted 4 mm into the scalp
            balls.append(paint(ellipsoid(c, rad, N=4, R=Rz), FUR))
        make_mesh("tuft", merge(balls), M["plush"], "head", FUR_LEN["tuft"])

    ef = FUR_LEN["ear"]
    for side in ("L", "R"):
        ear = PARTS.get("ear" + side)
        if not ear:
            continue
        a, b, r = np.asarray(ear["a"], float), np.asarray(ear["b"], float), float(ear["r"])
        flat = float(ear.get("flatten", 1.0))
        joint = np.asarray(ear.get("joint", a), float)
        make_node("ear" + side, joint, "head")
        Y = normalize(b - a)
        L = np.linalg.norm(b - a)
        R = frame_from_axis(Y)
        a2 = joint - Y * 0.012                      # root reaches below the pivot, deep inside the head
        rn = r - FUR_FILL * ef
        eg = capsule(a2, b, rn, (r * flat - FUR_FILL * ef) / rn * EAR_FLAT, N=6)
        # plush ear: wider in the middle than a capsule, tip bending back and a little outward
        sa = (eg.v - a) @ Y / L
        wx = (eg.v - a) @ R[:, 0]
        eg.v = eg.v + np.outer(wx * (0.94 + EAR_WIDEN * np.sin(np.pi * np.clip(sa, 0, 1)) - 1), R[:, 0])
        bend = np.clip((sa - 0.6) / 0.6, 0, 1) ** 2
        out = np.array([1.0 if side == "L" else -1.0, 0.0, 0.0])
        eg.v = eg.v + np.outer(bend, -R[:, 2] * EAR_CURL[0] + out * EAR_CURL[1])
        lumps(eg, LUMP_AMP["limb"], 41 if side == "L" else 42)
        tip = smoothstep(0.86, 0.90, sa)
        eg.col = FUR * (1 - tip[:, None]) + fabric(ear.get("tip", "ear_tip")) * tip[:, None]
        make_mesh("ear" + side + "_skin", eg, M["plush"], "ear" + side, ef)
        # inner ear (no fur) raised to the fur tips so the ear's fur does not cover it
        inner = conform_patch(eg, a + Y * L * 0.46 + R[:, 2] * rn, R[:, 0], Y, 0.62 * rn, 0.40 * L,
                              height=ef + 0.0015, nu=8, nv=12, sink=0.0015, depth=0.006)
        make_mesh("ear" + side + "_inner", paint(inner, fabric(ear.get("inner", "ear_inner"))), M["plush"], "ear" + side)

    af = FUR_LEN["arm"]
    for side in ("L", "R"):
        arm = PARTS.get("arm" + side)
        if not arm:
            continue
        sx = 1.0 if side == "L" else -1.0
        joint = np.asarray(arm.get("joint", arm["a"]), float)
        make_node("arm" + side, joint, "body")
        z0, z1 = float(arm["a"][2]), float(arm["b"][2])
        E = np.array([sx * ARM_ELBOW[0], ARM_ELBOW[1], z0 + 0.3 * (z1 - z0)])
        W = np.array([sx * ARM_WRIST[0], ARM_WRIST[1], z0 + 0.65 * (z1 - z0)])
        T = np.array([sx * ARM_TIP[0], ARM_TIP[1], z1])
        Yu, Yf, Yp = normalize(E - joint), normalize(W - E), normalize(T - W)
        bw = 0.5 * ARM_BAND[1]
        ru, rf = (r - FUR_FILL * af for r in ARM_SEG_R)
        seed = 31 if side == "L" else 41
        # two fat fur segments with flat-ish (marshmallow) ends that butt against the bands
        upper = stub(joint - Yu * 0.03, E - Yu * bw * 0.5, ru, caps=(1.0, 0.55), N=6)
        make_mesh("arm" + side + "_skin", paint(lumps(upper, LUMP_AMP["limb"], seed), FUR), M["plush"], "arm" + side, af)
        fore = stub(E + Yf * bw * 0.5, W - Yf * bw * 0.5, rf, caps=(0.55, 0.55), N=6)
        make_mesh("forearm" + side, paint(lumps(fore, LUMP_AMP["limb"], seed + 1), FUR), M["plush"], "arm" + side, af)
        for k, (c, ax) in enumerate(((E, normalize(Yu + Yf)), (W, normalize(Yf + Yp)))):
            band = stub(c - ax * bw, c + ax * bw, ARM_BAND[0], caps=(0.1, 0.1), N=6)
            make_mesh(f"arm{side}_band{k + 1}", band, M["band"], "arm" + side)
        # mitten: an egg from the wrist band to the tip, plus a thumb lump low on the front near the wrist
        Rp = frame_from_axis(Yp)
        hl = 0.5 * (np.linalg.norm(T - W) - bw * 0.5)
        pc = T - Yp * hl
        radii = np.array([PAW_R, hl, PAW_R * PAW_FLAT]) - FUR_FILL * FUR_LEN["paw"]
        paw = ellipsoid(pc, radii, N=8, R=Rp, egg=0.16, shape=lambda u: squarer(u, LIMB_SQUARE))
        down = Rp[:, 0] * (1.0 if Rp[1, 0] < 0 else -1.0)
        thumb = ellipsoid(pc - Yp * hl * 0.38 + down * PAW_R * 0.70 + Rp[:, 2] * PAW_R * 0.30,
                          np.array([0.62, 0.95, 0.70]) * PAW_R, N=4, R=Rp)
        paw = lumps(merge([paw, thumb]), LUMP_AMP["limb"], seed + 2)
        make_mesh("paw" + side, paint(paw, FUR), M["plush"], "arm" + side, FUR_LEN["paw"])   # short pile: a soft round mitten

    # legs and feet, measured on the front and side pictures (LEG_* / FOOT_* above): short thick cylinders that stand
    # straight under the body, each on a big rounded foot with two toe creases (three toes)
    lf, ff = FUR_LEN["leg"], FUR_LEN["foot"]
    for side in ("L", "R"):
        leg = PARTS.get("leg" + side)
        if not leg:
            continue
        sx = 1.0 if side == "L" else -1.0
        make_node("leg" + side, leg.get("joint", leg["a"]), "body")
        top, bot = (np.array([sx * LEG_X, y, LEG_Z]) for y in LEG_Y)
        lg = lumps(stub(top, bot, LEG_R - FUR_FILL * lf, caps=(0.6, 0.6), N=8), LUMP_AMP["limb"], 61 if side == "L" else 62)
        make_mesh("leg" + side + "_skin", paint(lg, FUR), M["plush"], "leg" + side, lf)
        if PARTS.get("foot" + side):
            fc = np.array([sx * FOOT_C[0], FOOT_C[1], FOOT_C[2]])
            fr = shrunk(FOOT_R, ff)
            fg = lumps(ellipsoid(fc, fr, N=16, shape=lambda u: squarer(u, LIMB_SQUARE)), LUMP_AMP["limb"],
                       63 if side == "L" else 64)
            # toe creases: shallow grooves down the front of the foot, fading out over the top and under the sole
            u = (fg.v - fc) / fr
            where = smoothstep(0.15, 0.6, u[:, 2]) * (1 - smoothstep(0.35, 0.95, u[:, 1])) * smoothstep(-1.0, -0.6, u[:, 1])
            groove = sum(np.exp(-((fg.v[:, 0] - fc[0] - dx * fr[0]) / TOE_CREASE[1]) ** 2) for dx in TOE_CREASE[0]) * where
            fg.v = fg.v - vertex_normals(fg) * (TOE_CREASE[2] * groove)[:, None]
            make_mesh("foot" + side, paint(fg, FUR), M["plush"], "leg" + side, ff)

    tl = PARTS.get("tail")
    if tl:
        c, r = np.asarray(tl["centre"], float), float(tl["radius"])
        make_node("tail", c + np.array([0, 0, 0.6 * r]), "body")     # pivot from the fitted radius (unchanged)
        tg = lumps(ellipsoid(c, [r - FUR_FILL * FUR_LEN["tail"]] * 3, N=8, shape=lambda u: squarer(u, 2.1)), LUMP_AMP["tail"], 51,
                   wavelength=0.06)
        make_mesh("tail_skin", paint(tg, FUR), M["plush"], "tail", FUR_LEN["tail"])

    mouth.scale = (1.0, 1.0, 0.001)     # Blender z = glTF y: closed mouth at rest
    total = sum(t for _, t in MESHES)
    print(f"meshes {len(MESHES)}, triangles {total}")
    if total > MAX_TRIS:
        raise SystemExit(f"triangle budget exceeded: {total} > {MAX_TRIS}")
    return total


def export(path):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for ob, _ in NODES.values():
        ob.select_set(True)
    for ob, _ in MESHES:
        ob.select_set(True)
    kw = dict(filepath=os.path.abspath(path), export_format="GLB", use_selection=True, export_yup=True,
              export_apply=True, export_texcoords=True, export_normals=True, export_tangents=False,
              export_materials="EXPORT", export_vertex_color="MATERIAL", export_all_vertex_colors=False,
              export_image_format="JPEG", export_jpeg_quality=88, export_cameras=False, export_lights=False,
              export_animations=False, export_skins=False, export_morph=False, export_extras=True)
    props = bpy.ops.export_scene.gltf.get_rna_type().properties.keys()
    bpy.ops.export_scene.gltf(**{k: v for k, v in kw.items() if k in props})
    print(f"wrote {path} ({os.path.getsize(path)} bytes)")


# ---------------------------------------------------------------- renders
BG = (0.86, 0.86, 0.85)
TARGET = np.array([0.0, 0.5, 0.0])


def setup_render_scene():
    scene = bpy.context.scene
    scene.render.resolution_x = scene.render.resolution_y = 768
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGB"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    world = bpy.data.worlds.new("studio")
    scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    amb = nt.nodes.new("ShaderNodeBackground")
    amb.inputs["Color"].default_value = (0.5, 0.48, 0.45, 1)     # soft warm studio ambient
    bgn = nt.nodes.new("ShaderNodeBackground")
    bgn.inputs["Color"].default_value = (*[c ** 2.2 for c in BG], 1)
    lp = nt.nodes.new("ShaderNodeLightPath")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(lp.outputs["Is Camera Ray"], mix.inputs[0])
    nt.links.new(amb.outputs[0], mix.inputs[1])
    nt.links.new(bgn.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    cam_data = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    lights = []
    for name, pos, power, size in (("key", (-1.3, 1.9, 2.2), 130.0, 3.0), ("fill", (1.9, 0.9, 1.6), 55.0, 3.0),
                                   ("rim", (0.8, 1.6, -2.2), 90.0, 2.0)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy, ld.size = power, size
        lo = bpy.data.objects.new(name, ld)
        scene.collection.objects.link(lo)
        lights.append((lo, np.array(pos, float)))
    return scene, cam, lights


def look_at(obj, pos, target):
    obj.location = Vector(to_b(pos))
    d = Vector(to_b(target)) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def roty(v, ang):
    c, s = math.cos(ang), math.sin(ang)
    return np.array([c * v[0] + s * v[2], v[1], -s * v[0] + c * v[2]])


def set_engine(scene, kind):
    if kind == "workbench":
        scene.render.engine = "BLENDER_WORKBENCH"
        scene.display.shading.light = "STUDIO"
        scene.display.shading.color_type = "MATERIAL"
        return "BLENDER_WORKBENCH"
    for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
        try:
            scene.render.engine = eng
            scene.eevee.taa_render_samples = 48
            return eng
        except TypeError:
            continue
    raise RuntimeError("no Eevee engine")


VIEWS = [  # name, azimuth (deg, 0 = front, +90 = character's left), elevation offset, ortho
    ("front", 0, 0.03, False),
    ("side_right", -90, 0.03, False),
    ("back", 180, 0.03, False),
    ("three_quarter", -40, 0.32, False),
    ("ortho_front", 0, 0.0, True),
    ("ortho_side", -90, 0.0, True),
]


def render_views(scene, cam, lights, views, out_dir, prefix="", ortho_scale=1.2, target=TARGET):
    os.makedirs(out_dir, exist_ok=True)
    written = []
    for name, az, elev, ortho in views:
        azr = math.radians(az)
        dist = 3.0
        pos = target + roty(np.array([0.0, elev * dist / 3.0 * 3.0, dist]), azr)
        cam.data.type = "ORTHO" if ortho else "PERSP"
        cam.data.ortho_scale = ortho_scale
        cam.data.lens = 85 * (1.2 / ortho_scale)
        cam.data.sensor_width = 36
        look_at(cam, pos, target)
        for lo, lp in lights:
            look_at(lo, TARGET + roty(lp, azr), TARGET)
        path = os.path.abspath(os.path.join(out_dir, prefix + name + ".png"))
        scene.render.filepath = path
        bpy.ops.render.render(write_still=True)
        written.append(path)
    return written


def render_all(out_dir):
    scene, cam, lights = setup_render_scene()
    engine = None
    try:
        engine = set_engine(scene, "eevee")
        files = render_views(scene, cam, lights, VIEWS, out_dir)
    except Exception as exc:  # Eevee needs a GPU context; fall back to Workbench headless
        print(f"Eevee render failed ({exc}); falling back to Workbench")
        engine = set_engine(scene, "workbench")
        files = render_views(scene, cam, lights, VIEWS, out_dir)
    print(f"render engine {engine}")
    if POSES:
        rad = math.radians
        o = {n: NODES[n][0] for n in NODES}
        o["lidL"].rotation_euler.x = o["lidR"].rotation_euler.x = rad(CLOSED_DEG)
        o["mouth"].scale = (0.9, 1.0, 1.0)
        face = [("pose_face_blink_mouth", 0, 0.0, True), ("pose_face_blink_mouth_34", -35, 0.1, False)]
        files += render_views(scene, cam, lights, face, out_dir, ortho_scale=0.5, target=np.array([0, 0.6, 0]))
        # the puppet's poses, in three.js terms: armL.rotation.z = +90 (up), armR.rotation.z = -90, head nod
        # rotation.x = +20 (down), ears droop rotation.x = -35 (back) and spread outward; glTF z = Blender -Y.
        o["lidL"].rotation_euler.x = o["lidR"].rotation_euler.x = rad(CLOSED_DEG * 0.88)
        o["mouth"].scale = (0.8, 1.0, 0.6)
        o["armL"].rotation_euler.y = -rad(90)
        o["armR"].rotation_euler.y = rad(90)
        o["head"].rotation_euler = (rad(20), 0, rad(9))
        o["earL"].rotation_euler = (rad(-35), -rad(-16), 0)
        o["earR"].rotation_euler = (rad(-35), -rad(16), 0)
        o["legL"].rotation_euler.x = rad(-25)
        o["legR"].rotation_euler.x = rad(20)
        o["tail"].rotation_euler.z = rad(20)
        act = [("pose_action_front", 0, 0.03, False), ("pose_action_34", -40, 0.32, False),
               ("pose_action_side", -90, 0.03, False), ("pose_action_back", 180, 0.03, False)]
        files += render_views(scene, cam, lights, act, out_dir)
    for f in files:
        print("render", f)


total_tris = build()
export(OUT_GLB)
render_all(RENDERS_DIR)
print(f"DONE triangles={total_tris}")
