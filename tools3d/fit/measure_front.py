"""Measure Surya's outline, panels and colours from the reference pictures (input for fit_v2.py).

    python tools3d/fit/measure_front.py

Reads art/surya/3d/surya_*.png (the front view's mask is the alpha >= 128 of surya_1_front_cutout.png when it
exists; other views use hull3d.load_view's background difference) and prints / writes
tools3d/fit/out/measurements.json. Every length is in model units: the outline height of each view is 1.0,
y up from the feet, u = (col - centre) / H (front: u = x, side: u = z).

Pixel convention: a pixel belongs to the shape when its centre does, so a run of mask columns c0..c1 has
continuous edges c0 - 0.5 and c1 + 0.5.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage, optimize

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools3d"))
from hull3d import VIEWS, load_view  # noqa: E402

ART = ROOT / "art/surya/3d"
OUT_DIR = Path(__file__).resolve().parent / "out"

# Row ranges (front / side picture rows) where an outline belongs to one part only.
CLEAN = {
    "head_w": [(285, 515)],                    # front: below the ears / tuft, above the scarf
    "head_zf": [(268, 410), (495, 515)],       # side front edge: tuft above 268, muzzle 415-490
    "head_zb": [(262, 520)],                   # side back edge
    "body_w": [(640, 790)],                    # front: below the arms / scarf, above the legs
    "body_zf": [(650, 790)],
    "body_zb": [(578, 670), (790, 800)],       # side back edge; the tail covers 680-780
}


# ----------------------------------------------------------------------------------------------- views

def cutout_mask(fname):
    p = ART / fname.replace(".png", "_cutout.png")
    if not p.exists():
        return None
    im = Image.open(p)
    return np.asarray(im)[..., 3] >= 128 if im.mode == "RGBA" else None


def load_views():
    """key -> {rgb, mask, top, bot, centre, H, az, file}; framing as hull3d.load_view (centre = head row)."""
    out = {}
    for key, (fname, az) in VIEWS.items():
        v = load_view(ART / fname)
        m = cutout_mask(fname)
        if m is not None:
            ys, _ = np.nonzero(m)
            top, bot = ys.min(), ys.max()
            cols = np.nonzero(m[top + int(0.45 * (bot - top))])[0]
            v.update(mask=m, top=top, bot=bot, centre=(cols.min() + cols.max()) / 2.0)
        v.update(H=float(v["bot"] - v["top"]), az=az, file=fname, cutout=m is not None)
        out[key] = v
    return out


def row_y(v, row):
    return (v["bot"] - np.asarray(row, float)) / v["H"]


def col_u(v, col):
    return (np.asarray(col, float) - v["centre"]) / v["H"]


def runs(row_mask):
    cols = np.nonzero(row_mask)[0]
    if len(cols) == 0:
        return []
    parts = np.split(cols, np.nonzero(np.diff(cols) > 1)[0] + 1)
    return [(int(p[0]), int(p[-1])) for p in parts]


def run_at(row_mask, col):
    """The run containing col (or the nearest one)."""
    rs = runs(row_mask)
    if not rs:
        return None
    return min(rs, key=lambda r: 0 if r[0] <= col <= r[1] else min(abs(col - r[0]), abs(col - r[1])))


def edge_samples(v, ranges, side, col):
    """[(y, u)] of the left ('lo') or right ('hi') outline edge of the run through col."""
    out = []
    for r0, r1 in ranges:
        for row in range(r0, r1 + 1):
            r = run_at(v["mask"][row], col)
            if r is None:
                continue
            c = r[0] - 0.5 if side == "lo" else r[1] + 0.5
            out.append((float(row_y(v, row)), float(col_u(v, c))))
    return out


# ----------------------------------------------------------------------------------------------- shapes

def egg_superellipse(mask, cx=None):
    """Front-projected egg (superellipse with separate top / bottom half-heights) of a filled mask.

    Returns pixel params: centre col, row of the widest line, half-width, top / bottom half-heights, exponent.
    With cx given only the right half (cols >= cx) is used for the width (the left may be occluded)."""
    ys, xs = np.nonzero(mask)
    top, bot = ys.min(), ys.max()
    rows = np.arange(top, bot + 1)
    half = np.zeros(len(rows))
    for i, row in enumerate(rows):
        c = np.nonzero(mask[row])[0]
        if len(c):
            half[i] = (c.max() + 0.5 - cx) if cx is not None else (c.max() - c.min() + 1) / 2
    if cx is None:
        cx = (xs.min() + xs.max()) / 2
    # smooth widest row: centre of rows within 2 % of the max width
    wmax = half.max()
    yc = rows[half >= 0.98 * wmax].mean()
    ryt, ryb = yc - (top - 0.5), (bot + 0.5) - yc

    def resid(p):
        n, = p
        t = np.where(rows < yc, (yc - rows) / ryt, (rows - yc) / ryb)
        model = wmax * np.clip(1 - np.abs(t) ** n, 0, None) ** (1 / n)
        return model - half

    n = optimize.least_squares(resid, [2.2], bounds=([1.2], [6.0])).x[0]
    return {"cx": float(cx), "cy": float(yc), "rx": float(wmax), "ry_top": float(ryt), "ry_bot": float(ryb), "n": float(n)}


def egg_to_model(v, e):
    return {"centre": [round(float(col_u(v, e["cx"])), 4), round(float(row_y(v, e["cy"])), 4)],
            "rx": round(e["rx"] / v["H"], 4), "ry_top": round(e["ry_top"] / v["H"], 4),
            "ry_bot": round(e["ry_bot"] / v["H"], 4), "n": round(e["n"], 3)}


def biggest(mask, k=1):
    lab, n = ndimage.label(mask)
    if n == 0:
        return [np.zeros_like(mask)]
    sizes = ndimage.sum(mask, lab, range(1, n + 1))
    return [lab == 1 + i for i in np.argsort(-sizes)[:k]]


# ----------------------------------------------------------------------------------------------- measuring

def measure_front_regions(v):
    rgb, m = v["rgb"], v["mask"]
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    br = b / (r + 1)
    cream = ndimage.binary_opening(m & (br > 0.55) & (r > 120), iterations=2)
    inner = ndimage.binary_erosion(m, iterations=6)
    H, cx = v["H"], v["centre"]
    rows = np.arange(m.shape[0])[:, None]
    cols = np.arange(m.shape[1])[None, :]

    # belly: the big cream oval below the scarf; the scarf end hangs over its upper left, so use the right half
    belly = biggest(cream & inner & (rows >= 580))[0]
    belly = ndimage.binary_fill_holes(ndimage.binary_closing(belly, iterations=4))
    belly_e = egg_superellipse(belly, cx=cx)

    # muzzle: cream patch around nose / mouth (nose and mouth lines are holes in it)
    face = cream & inner & (rows > 400) & (rows < 510) & (np.abs(cols - cx) < 0.11 * H)
    muzzle = biggest(face)[0]
    muzzle = ndimage.binary_fill_holes(ndimage.binary_closing(muzzle, iterations=5))
    muzzle_e = egg_superellipse(muzzle)

    # scarf: red (g ~ b, r well above) plus the light check between the red lines
    red = m & (r - g > 45) & (np.abs(g - b) < 30) & (r > 90)
    # rows: first row with red check, last row with red check right of the hanging end (image left)
    s0 = next(row for row in range(480, 620) if red[row].sum() >= 10)
    s1 = max(row for row in range(480, 620) if red[row, int(cx + 0.03 * H):].sum() >= 10)
    # outer width: the mask rows where the red check spans the whole outline (no head / shoulders beside it)
    hws = []
    for row in range(s0, s1 + 1):
        c = np.nonzero(red[row])[0]
        m0, m1 = runs(m[row])[0][0], runs(m[row])[-1][1]
        if len(c) > 20 and (c.min() - m0) + (m1 - c.max()) < 12:
            hws.append((m1 - m0 + 1) / 2)
    scarf_hw = float(np.median(hws))
    scarf_region = m & (rows >= s0) & (rows <= s1)
    light = scarf_region & ~red & (r > 190) & (br > 0.75)

    # silver bands on the arms: grey (b / r high, not bright rim light) well inside the outline
    grey = ndimage.binary_closing(ndimage.binary_erosion(m, iterations=5) & (br > 0.6) & (r < 200), iterations=2)
    bands = {}
    for side, sel in (("R", cols < cx - 0.145 * H), ("L", cols > cx + 0.145 * H)):   # R = image left
        reg = grey & sel & (rows > 540) & (rows < 760)
        comps = biggest(reg, 2)
        cents = []
        for c in comps:
            ys, xs = np.nonzero(c)
            cents.append((float(xs.mean()), float(ys.mean())))
        cents.sort(key=lambda p: abs(p[0] - cx))      # elbow first (nearer the body), then wrist
        bands[side] = cents
    band_px = np.zeros_like(m)
    for c in [c for side in ("R", "L") for c in biggest(grey & ((cols < cx - 0.145 * H) | (cols > cx + 0.145 * H))
                                                       & (rows > 540) & (rows < 760), 4)]:
        band_px |= c

    # arm tips: the arm pixel farthest from the body centre line, per side
    tips = {}
    for side, sel in (("R", cols < cx - 0.16 * H), ("L", cols > cx + 0.16 * H)):
        reg = biggest(m & sel & (rows > 540) & (rows < 780))[0]
        ys, xs = np.nonzero(reg)
        i = np.argmax(np.abs(xs - cx) + 0.3 * ys)
        tips[side] = (float(xs[i]), float(ys[i]))

    # toe creases: darkest columns low on each foot (the gaps between the toe lumps)
    lum = rgb.mean(-1)
    creases = {}
    for side, (c_lo, c_hi) in (("R", (cx - 0.16 * H, cx - 0.01 * H)), ("L", (cx + 0.01 * H, cx + 0.16 * H))):
        c_lo, c_hi = int(c_lo), int(c_hi)
        foot_cols = [c for c in range(c_lo, c_hi) if m[900:950, c].all()]
        f0, f1 = min(foot_cols), max(foot_cols)
        prof = ndimage.gaussian_filter1d(lum[920:952, f0:f1 + 1].mean(0), 2.0)
        base = ndimage.uniform_filter1d(prof, 21)
        depth = base - prof
        mins = [i for i in range(3, len(prof) - 3) if prof[i] == prof[i - 3:i + 4].min()]
        mins = sorted(mins, key=lambda i: -depth[i])[:3]
        creases[side] = {"cols": sorted(float(f0 + i) for i in mins), "depth": [round(float(depth[i]), 1) for i in sorted(mins)],
                         "foot_cols": (f0, f1)}

    return dict(belly=belly, belly_e=belly_e, muzzle=muzzle, muzzle_e=muzzle_e, red=red, light=light, scarf_rows=(s0, s1),
                scarf_hw=scarf_hw, band_px=band_px, bands=bands, tips=tips, creases=creases)


def pct_band(px, lo=70, hi=80):
    """Mean colour of the pixels whose brightness lies between the lo and hi percentiles."""
    lum = px.mean(1)
    a, b = np.percentile(lum, [lo, hi])
    return px[(lum >= a) & (lum <= b)].mean(0)


def colours(v, reg):
    rgb, m = v["rgb"], v["mask"]
    H, cx = v["H"], v["centre"]
    rows = np.arange(m.shape[0])[:, None]
    cols = np.arange(m.shape[1])[None, :]
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    inner = ndimage.binary_erosion(m, iterations=6)

    def disc(x, y, rad):
        c, rr = cx + x * H, v["bot"] - y * H
        return ((cols - c) ** 2 + (rows - rr) ** 2) <= (rad * H) ** 2

    fur = inner & (rows >= 285) & (rows <= 360) & (b / (r + 1) < 0.5)            # upper head, above the eyes
    ear = inner & (rows < 210) & (np.abs(cols - cx) > 0.06 * H)
    ear_inner = ear & (rows > 90) & (r - g > 55) & (g - b > 40) & (b > 55)         # the pink-orange inner panel
    ear_tip = ear & (rows < 70)
    nose = disc(0, 0.577, 0.010)
    blush = (disc(-0.128, 0.565, 0.02) | disc(0.128, 0.565, 0.02)) & inner
    muzzle = reg["muzzle"] & ~ndimage.binary_dilation(nose | disc(0, 0.535, 0.03), iterations=3) & (b / (r + 1) > 0.55)
    out = {
        "fur": np.median(rgb[fur], 0),
        "ear_inner": np.median(rgb[ear_inner], 0),
        "ear_tip": np.median(rgb[ear_tip], 0),
        "nose": pct_band(rgb[nose], 60, 80),          # lit side of the soft shapes (the median is shaded)
        "blush": pct_band(rgb[blush], 60, 80),
        "belly": pct_band(rgb[reg["belly"]]),
        "belly_median": np.median(rgb[reg["belly"]], 0),
        "muzzle": pct_band(rgb[muzzle]),
        "scarf_red": np.median(rgb[reg["red"]], 0),
        "scarf_light": np.median(rgb[reg["light"]], 0),
        "band": np.median(rgb[reg["band_px"]], 0),
    }
    return {k: [int(round(float(c))) for c in val] for k, val in out.items()}


def measure(views=None):
    views = views or load_views()
    f, s = views["front"], views["side"]
    fm, sm = f["mask"], s["mask"]
    cf, cs = f["centre"], s["centre"]

    def front_w(ranges):
        out = []
        for r0, r1 in ranges:
            for row in range(r0, r1 + 1):
                c0, c1 = run_at(fm[row], cf)
                out.append((float(row_y(f, row)), (c1 - c0 + 1) / 2 / f["H"]))
        return out

    meas = {"framing": {k: {"top": int(v["top"]), "bot": int(v["bot"]), "centre": float(v["centre"]), "H": v["H"],
                            "az": v["az"], "file": v["file"], "mask": "cutout alpha>=128" if v["cutout"] else "background diff"}
                        for k, v in views.items()}}
    for part in ("head", "body"):
        meas[part] = {
            "w": front_w(CLEAN[part + "_w"]),
            "zf": edge_samples(s, CLEAN[part + "_zf"], "hi", cs),
            "zb": edge_samples(s, CLEAN[part + "_zb"], "lo", cs),
            "clean_rows": {k: CLEAN[part + "_" + k] for k in ("w", "zf", "zb")},
        }
        meas[part]["centre_x"] = float(np.mean([col_u(f, sum(run_at(fm[row], cf)) / 2)
                                                for r0, r1 in CLEAN[part + "_w"] for row in range(r0, r1 + 1)]))
    # body underside between the legs (x = 0): first background row below the belly at the centre column
    c = int(round(cf))
    row = next(rw for rw in range(760, int(f["bot"])) if not fm[rw, c - 2:c + 3].any())
    meas["body"]["bottom_y_centre"] = float(row_y(f, row - 0.5))
    # muzzle reach in the side view
    mz = [run_at(sm[rw], cs)[1] + 0.5 for rw in range(415, 491)]
    meas["muzzle_side"] = {"front_z": float(col_u(s, max(mz))), "rows": [415, 490]}

    reg = measure_front_regions(f)
    meas["belly"] = egg_to_model(f, reg["belly_e"])
    meas["muzzle"] = egg_to_model(f, reg["muzzle_e"])
    s0, s1 = reg["scarf_rows"]
    meas["scarf"] = {"rows": [s0, s1], "outer_half_width": round(reg["scarf_hw"] / f["H"], 4),
                     "centre_y": round(float(row_y(f, (s0 + s1) / 2)), 4), "half_height": round((s1 - s0 + 1) / 2 / f["H"], 4)}

    legs = {}
    for side, lo, hi in (("R", 0, cf), ("L", cf, 1e9)):
        spans = [rr for row in range(830, 881) for rr in runs(fm[row]) if lo <= (rr[0] + rr[1]) / 2 < hi]
        cx = np.mean([(a + b_) / 2 for a, b_ in spans])
        hw = np.mean([(b_ - a + 1) / 2 for a, b_ in spans])
        legs[side] = {"x": round(float(col_u(f, cx)), 4), "r": round(float(hw / f["H"]), 4)}
    meas["legs"] = legs
    feet = {}
    for side, lo, hi in (("R", 0, cf), ("L", cf, 1e9)):
        spans = [rr for row in range(895, int(f["bot"]) + 1) for rr in runs(fm[row]) if lo <= (rr[0] + rr[1]) / 2 < hi]
        c0, c1 = min(a for a, _ in spans), max(b_ for _, b_ in spans)
        top = next(row for row in range(880, int(f["bot"])) if fm[row, int((c0 + c1) / 2)] and
                   max(b_ - a for a, b_ in runs(fm[row]) if lo <= (a + b_) / 2 < hi) > 0.098 * f["H"])
        feet[side] = {"x": [round(float(col_u(f, c0 - 0.5)), 4), round(float(col_u(f, c1 + 0.5)), 4)],
                      "y_top": round(float(row_y(f, top - 0.5)), 4)}
    zs = [rr for row in range(int(s["bot"] - 0.068 * s["H"]), int(s["bot"]) + 1) for rr in runs(sm[row])]
    meas["feet"] = {"front": feet, "side_z": [round(float(col_u(s, min(a for a, _ in zs) - 0.5)), 4),
                                              round(float(col_u(s, max(b_ for _, b_ in zs) + 0.5)), 4)]}
    meas["toe_creases"] = {side: {"x": [round(float(col_u(f, c)), 4) for c in d["cols"]], "depth": d["depth"]}
                           for side, d in reg["creases"].items()}

    mid = next(row for row in range(100, 400) if fm[row, int(cf) - 4:int(cf) + 5].any())
    side_l = next(row for row in range(100, 400) if fm[row, int(cf - 0.025 * f["H"]):int(cf - 0.02 * f["H"])].any())
    meas["tuft"] = {"middle_top_y": round(float(row_y(f, mid - 0.5)), 4), "side_top_y": round(float(row_y(f, side_l - 0.5)), 4)}

    arms = {}
    for side in ("R", "L"):
        e, w = reg["bands"][side]
        tip = reg["tips"][side]
        arms[side] = {"elbow_band": [round(float(col_u(f, e[0])), 4), round(float(row_y(f, e[1])), 4)],
                      "wrist_band": [round(float(col_u(f, w[0])), 4), round(float(row_y(f, w[1])), 4)],
                      "tip": [round(float(col_u(f, tip[0])), 4), round(float(row_y(f, tip[1])), 4)]}
    meas["arms"] = arms
    meas["colours"] = colours(f, reg)
    return meas


def main():
    meas = measure()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    (OUT_DIR / "measurements.json").write_text(json.dumps(meas, indent=1), encoding="utf-8")
    for k, v in meas["framing"].items():
        print(f"view {k:14s} top {v['top']} bot {v['bot']} centre {v['centre']} H {v['H']:.0f}  ({v['mask']})")
    for part in ("head", "body"):
        m = meas[part]
        print(f"{part}: front half-width max {max(w for _, w in m['w']):.4f}; side zf max {max(z for _, z in m['zf']):.4f}, "
              f"zb min {min(z for _, z in m['zb']):.4f}; centre x {m['centre_x']:+.4f}  ({len(m['w'])}/{len(m['zf'])}/{len(m['zb'])} rows)")
    print(f"body underside at x=0: y {meas['body']['bottom_y_centre']:.4f}; muzzle side reach z {meas['muzzle_side']['front_z']:.4f}")
    for k in ("belly", "muzzle", "scarf", "legs", "feet", "toe_creases", "tuft", "arms"):
        print(f"{k}: {json.dumps(meas[k])}")
    print("colours (sRGB):")
    for k, c in meas["colours"].items():
        print(f"  {k:13s} {c}")
    print(f"wrote {(OUT_DIR / 'measurements.json').relative_to(ROOT)}")


if __name__ == "__main__":
    main()
