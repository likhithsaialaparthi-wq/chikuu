"""Builds the phone app's launcher icon from tools/icon_source.webp.

Android 8+ uses an adaptive icon: a 108dp foreground layer of which the launcher shows
the middle 72dp (masked to the phone's icon shape). The visible part is the artwork inside
the frame (VISIBLE box below); the rest of the layer is padding in the background blue.
Older Android versions get square ic_launcher.png files with rounded corners.

Run from apps/phone:  python tools/make_icon.py
"""
from pathlib import Path

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
RES = HERE.parent / "android" / "app" / "src" / "main" / "res"
SRC = HERE / "icon_source.webp"
VISIBLE = (140, 140, 884, 884)  # the part of the source the launcher shows
BG = (0, 62, 122)  # the blue inside the frame, used for padding and the background layer
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def main() -> None:
    src = Image.open(SRC).convert("RGB")
    l, t, r, b = VISIBLE
    vis = r - l
    full = vis * 108 // 72  # the whole 108dp layer at source scale
    pad = (full - vis) // 2
    layer = Image.new("RGB", (full, full), BG)
    # paste a generous area of the source so the padding shows real artwork where it exists
    sx0, sy0 = max(0, l - pad), max(0, t - pad)
    sx1, sy1 = min(src.width, r + pad), min(src.height, b + pad)
    layer.paste(src.crop((sx0, sy0, sx1, sy1)), (pad - (l - sx0), pad - (t - sy0)))

    legacy = src.crop(VISIBLE)
    mask = Image.new("L", legacy.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, vis - 1, vis - 1], vis // 5, fill=255)

    for name, k in DENSITIES.items():
        d = RES / f"mipmap-{name}"
        d.mkdir(parents=True, exist_ok=True)
        layer.resize((round(108 * k),) * 2, Image.LANCZOS).save(d / "ic_launcher_foreground.png")
        icon = Image.new("RGBA", legacy.size, (0, 0, 0, 0))
        icon.paste(legacy, (0, 0), mask)
        icon.resize((round(48 * k),) * 2, Image.LANCZOS).save(d / "ic_launcher.png")

    any_dpi = RES / "mipmap-anydpi-v26"
    any_dpi.mkdir(exist_ok=True)
    (any_dpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    (RES / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
        f'    <color name="ic_launcher_background">#{BG[0]:02X}{BG[1]:02X}{BG[2]:02X}</color>\n'
        "</resources>\n",
        encoding="utf-8",
    )

    # previews of what launchers show: circle and rounded square
    prev = Image.new("RGB", (2 * 300 + 60, 320), (245, 243, 238))
    view = layer.crop((pad, pad, pad + vis, pad + vis)).resize((260, 260), Image.LANCZOS)
    for i, shape in enumerate(("circle", "squircle")):
        m = Image.new("L", (260, 260), 0)
        dr = ImageDraw.Draw(m)
        if shape == "circle":
            dr.ellipse([0, 0, 259, 259], fill=255)
        else:
            dr.rounded_rectangle([0, 0, 259, 259], 70, fill=255)
        prev.paste(view, (30 + i * 320, 30), m)
    prev.save(HERE / "icon_preview.png")


if __name__ == "__main__":
    main()
