"""Cut the green screen out of the Surya art into TV/phone assets.

Usage (from chikuu/):  python apps/tv/tools/cutout.py
Reads art/surya/*.png (never changes them), writes apps/tv/assets/surya/*.png
and apps/phone/assets/surya.png at 640 px with a transparent background.
"""
from pathlib import Path
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
SRC = ROOT / 'art' / 'surya'
OUT = ROOT / 'apps' / 'tv' / 'assets' / 'surya'
SIZE = 640


def cut(path: Path) -> Image.Image:
    a = np.asarray(Image.open(path).convert('RGB')).astype(np.float32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    spill = g - np.maximum(r, b)  # how much greener than the other channels
    alpha = np.clip(1.0 - (spill - 25.0) / 45.0, 0.0, 1.0)  # >70 fully clear, <25 solid
    # despill: pull green down to the max of red/blue on the edge pixels
    g2 = np.where(spill > 0, np.maximum(r, b) + np.minimum(spill, 0) , g)
    out = np.dstack([r, np.where(alpha < 1, g2, g), b, alpha * 255]).astype(np.uint8)
    im = Image.fromarray(out, 'RGBA')
    bbox = im.getchannel('A').point(lambda v: 255 if v > 16 else 0).getbbox()
    if bbox:
        im = im.crop(bbox)
    im.thumbnail((SIZE, SIZE), Image.LANCZOS)
    return im


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    names = {'master': 'idle', 'cheer': 'cheer', 'eyesclosed': 'eyesclosed', 'wave': 'wave', 'nomouth': 'nomouth'}
    for src, dst in names.items():
        p = SRC / f'{src}.png'
        if p.exists():
            im = cut(p)
            im.save(OUT / f'{dst}.png', optimize=True)
            print(dst, im.size)
    phone = ROOT / 'apps' / 'phone' / 'assets'
    phone.mkdir(parents=True, exist_ok=True)
    cut(SRC / 'master.png').resize((256, 256 * 1), Image.LANCZOS) if False else None
    im = cut(SRC / 'master.png')
    im.thumbnail((320, 320), Image.LANCZOS)
    im.save(phone / 'surya.png', optimize=True)


if __name__ == '__main__':
    main()
