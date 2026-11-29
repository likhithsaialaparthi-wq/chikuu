"""Builds the in-app 3D friend pages: apps/phone/assets/friends3d/<id>.html.

Each page is the docs/<id>-3d.html viewer made fully offline for the Flutter WebView:
three.js 0.160.0 (MIT licence) is embedded through an import map of data: URLs, and the
Google Fonts link is dropped (system fonts are used instead).

  python tools3d/make_app_3d.py <three_dir> [vennela_page]

<three_dir> holds three@0.160.0 files at build/three.module.js and examples/jsm/... (download once
from https://cdn.jsdelivr.net/npm/three@0.160.0/). The Vennela page defaults to docs/vennela-3d.html,
or pass a path (e.g. a copy from the vennela-3d branch).
"""
import base64
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
OUT = ROOT / "apps" / "phone" / "assets" / "friends3d"
ADDONS = ["loaders/GLTFLoader.js", "controls/OrbitControls.js", "environments/RoomEnvironment.js", "utils/BufferGeometryUtils.js"]


def data_url(src: str) -> str:
    return "data:text/javascript;base64," + base64.b64encode(src.encode("utf-8")).decode()


def import_map(three: pathlib.Path) -> str:
    entries = {"three": data_url((three / "build/three.module.js").read_text(encoding="utf-8"))}
    for a in ADDONS:
        src = (three / "examples/jsm" / a).read_text(encoding="utf-8")
        # data: modules cannot resolve relative imports: point them at the import map instead
        src = src.replace("'../utils/BufferGeometryUtils.js'", "'three/addons/utils/BufferGeometryUtils.js'")
        assert not re.search(r"from '\.\.?/", src), f"{a} still has a relative import"
        entries[f"three/addons/{a}"] = data_url(src)
    body = ",\n".join(f'    "{k}": "{v}"' for k, v in entries.items())
    return '<script type="importmap">\n{\n  "imports": {\n' + body + "\n  }\n}\n</script>"


def build(page: pathlib.Path, out_name: str, imap: str) -> None:
    html = page.read_text(encoding="utf-8")
    html, n = re.subn(r'<script type="importmap">.*?</script>', lambda _: imap, html, count=1, flags=re.S)
    assert n == 1, f"{page}: no import map found"
    html = re.sub(r'<link[^>]+fonts\.googleapis\.com[^>]*>\s*', "", html)
    assert "cdn.jsdelivr.net" not in html, f"{page}: still loads from the CDN"
    head = ('<!doctype html><html><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">'
            '<!-- Built by tools3d/make_app_3d.py; three.js 0.160.0 (c) three.js authors, MIT licence. -->'
            '</head><body>\n')
    OUT.mkdir(parents=True, exist_ok=True)
    dest = OUT / out_name
    dest.write_text(head + html + "\n</body></html>\n", encoding="utf-8", newline="\n")
    print(f"{dest.relative_to(ROOT)}: {dest.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    three = pathlib.Path(sys.argv[1])
    imap = import_map(three)
    build(ROOT / "docs/surya-3d.html", "surya.html", imap)
    venn = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "docs/vennela-3d.html"
    build(venn, "vennela.html", imap)
