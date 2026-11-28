"""Compares the 3D viewer's front view with the Gemini front picture art/surya/3d/surya_1_front.png.

Regenerates docs/surya-3d.html (make_viewer.py), screenshots it in compare mode (#compare: still front view,
framed so the model fills the picture's bbox, on the picture's grey) with headless Edge, then prints
silhouette IoU and per-region colour differences, and writes reference | render | difference to
art/surya/3d/renders/compare_front.png.

  python tools3d/compare_front.py                     # build + screenshot + compare
  python tools3d/compare_front.py --hash "compare&furScale=1.35" --no-build
"""
import argparse
import pathlib
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[1]
REF = ROOT / "art/surya/3d/surya_1_front.png"
CUT = ROOT / "art/surya/3d/surya_1_front_cutout.png"
PAGE = ROOT / "docs/surya-3d.html"
OUT = ROOT / "art/surya/3d/renders/compare_front.png"
SCRATCH = ROOT / "tools3d/.scratch"            # gitignored: Edge profile and raw screenshots
EDGE = "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe"

# Regions on the 1024 px picture, (x0, y0, x1, y1); colours are compared on the pixels inside both silhouettes.
REGIONS = {
    "head fur": [(440, 275, 580, 335), (352, 330, 392, 420), (628, 330, 668, 420)],
    "body fur": [(378, 650, 408, 770), (614, 650, 644, 770), (450, 832, 470, 852)],
    "belly": [(450, 630, 580, 760)],
    "muzzle": [(452, 442, 478, 482), (542, 442, 568, 482)],
    "ears": [(377, 110, 396, 220), (628, 110, 647, 220)],
    "ear tips": [(380, 48, 430, 72), (592, 48, 642, 72)],
    "legs": [(420, 815, 480, 880), (545, 815, 605, 880)],
}
FUR_REGIONS = ("head fur", "body fur")


def lab(rgb):
    """sRGB 0..255 (..., 3) -> CIE L*a*b* (D65)."""
    c = rgb.astype(np.float64) / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    xyz = c @ np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]]).T
    xyz /= np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > (6 / 29) ** 3, np.cbrt(xyz), xyz / (3 * (6 / 29) ** 2) + 4 / 29)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def box_blur(a, r):
    """Mean over a (2r+1)^2 window, edges clamped (a: 2D float)."""
    p = np.pad(a, r, mode="edge").cumsum(0).cumsum(1)
    p = np.pad(p, ((1, 0), (1, 0)))
    k = 2 * r + 1
    return (p[k:, k:] - p[:-k, k:] - p[k:, :-k] + p[:-k, :-k]) / (k * k)


def screenshot(hash_, out):
    SCRATCH.mkdir(parents=True, exist_ok=True)
    out.unlink(missing_ok=True)
    log = SCRATCH / "edge.log"                   # Edge on Windows prints no console to stderr; it logs here
    log.unlink(missing_ok=True)
    url = PAGE.resolve().as_uri() + "#" + hash_
    cmd = [EDGE, "--headless=new", "--disable-gpu-sandbox", "--use-angle=swiftshader", "--enable-unsafe-swiftshader",
           f"--user-data-dir={SCRATCH / 'edge-profile'}", "--window-size=1024,1024", "--hide-scrollbars",
           "--virtual-time-budget=15000", "--enable-logging", f"--log-file={log}", "--v=0", f"--screenshot={out}", url]
    r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)
    text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    console = [m.group(1) for m in re.finditer(r'CONSOLE[:(]\d+\)?\] "(.*?)", source', text)]
    if not out.exists():
        sys.exit(f"Edge wrote no screenshot (exit {r.returncode}):\n{r.stderr[-2000:]}")
    return console


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--hash", default="compare", help="URL hash for the page (default: compare)")
    ap.add_argument("--no-build", action="store_true", help="skip make_viewer.py")
    ap.add_argument("--out", type=pathlib.Path, default=OUT)
    args = ap.parse_args()
    if not args.no_build:
        subprocess.run([sys.executable, str(ROOT / "tools3d/make_viewer.py")], check=True)
    shot = SCRATCH / "compare_shot.png"
    console = screenshot(args.hash, shot)
    errors = [c for c in console if c.startswith("PAGE_ERROR")]
    ready = "COMPARE_READY" in console

    ref = np.asarray(Image.open(REF).convert("RGB")).astype(np.int32)
    ren = np.asarray(Image.open(shot).convert("RGB")).astype(np.int32)
    if ren.shape != ref.shape:
        sys.exit(f"screenshot is {ren.shape[1]}x{ren.shape[0]}, the picture {ref.shape[1]}x{ref.shape[0]}")
    ref_fg = np.asarray(Image.open(CUT).convert("RGBA"))[..., 3] > 128
    bg = np.median(ref[~ref_fg], axis=0)
    dist = np.abs(ren - bg).max(-1)
    chroma = ren.max(-1) - ren.min(-1)
    rows = np.arange(ren.shape[0])[:, None]
    foot = np.nonzero(ref_fg.any(1))[0].max()
    # the render's own fg: away from the grey, but not the neutral contact shadow on the floor
    ren_fg = (dist > 18) & ~((chroma < 12) & (rows > foot - 60))
    iou = (ref_fg & ren_fg).sum() / (ref_fg | ren_fg).sum()

    def bbox(m):
        ys, xs = np.nonzero(m)
        return f"x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}" if len(ys) else "empty"

    L_ref, L_ren = lab(ref), lab(ren)
    info = [c for c in console if c.startswith("COMPARE_") and c != "COMPARE_READY"]
    print(f"page ready: {ready}; console errors: {len(errors)}; {'; '.join(info)}")
    for e in errors:
        print("  ", e[:300])
    print(f"silhouette IoU {iou:.3f}  (picture {bbox(ref_fg)}; render {bbox(ren_fg)})")
    # grain: spread of lightness around its 5x5 local mean, in fur regions (fine dots read high)
    grain_ref = np.abs(L_ref[..., 0] - box_blur(L_ref[..., 0], 2))
    grain_ren = np.abs(L_ren[..., 0] - box_blur(L_ren[..., 0], 2))
    print(f"{'region':<10} {'dE76':>6} {'dRGB':>6}   {'picture L a b':>17}   {'render L a b':>17}   grain pic/ren")
    both = ref_fg & ren_fg
    results = {}
    for name, boxes in REGIONS.items():
        m = np.zeros_like(both)
        for x0, y0, x1, y1 in boxes:
            m[y0:y1, x0:x1] = True
        m &= both
        if m.sum() < 20:
            print(f"{name:<10}  (no overlap)")
            continue
        a, b = L_ref[m].mean(0), L_ren[m].mean(0)
        de = float(np.linalg.norm(a - b))
        drgb = float(np.linalg.norm(ref[m].mean(0) - ren[m].mean(0)))
        results[name] = de
        print(f"{name:<10} {de:6.1f} {drgb:6.1f}   {a[0]:5.1f} {a[1]:5.1f} {a[2]:5.1f}   {b[0]:5.1f} {b[1]:5.1f} {b[2]:5.1f}"
              f"   {grain_ref[m].mean():4.2f}/{grain_ren[m].mean():4.2f}")
    fur = [results[k] for k in FUR_REGIONS if k in results]
    if fur:
        print(f"fur regions mean dE76 {np.mean(fur):.1f}")

    # reference | render | difference (|dE| x4, white = same)
    de_map = np.linalg.norm(L_ref - L_ren, axis=-1)
    diff = np.clip(255 - de_map * 4, 0, 255).astype(np.uint8)
    diff_img = Image.fromarray(np.stack([diff] * 3, -1))
    ref_img = Image.fromarray(ref.astype(np.uint8))
    d = ImageDraw.Draw(ref_img)
    for name, boxes in REGIONS.items():
        for x0, y0, x1, y1 in boxes:
            d.rectangle((x0, y0, x1, y1), outline=(40, 90, 220))
    W = ref.shape[1]
    sheet = Image.new("RGB", (W * 3, ref.shape[0]), (255, 255, 255))
    sheet.paste(ref_img, (0, 0)); sheet.paste(Image.fromarray(ren.astype(np.uint8)), (W, 0)); sheet.paste(diff_img, (2 * W, 0))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(args.out, optimize=True)
    print("wrote", args.out)
    if errors or not ready:
        sys.exit(1)


if __name__ == "__main__":
    main()
