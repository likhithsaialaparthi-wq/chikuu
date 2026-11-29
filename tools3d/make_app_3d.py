"""Builds the in-app 3D friend pages: apps/phone/assets/friends3d/<id>.html.

Each page is the docs/<id>-3d.html viewer made fully offline for the Flutter WebView:
three.js 0.160.0 (MIT licence) is embedded through an import map of data: URLs, and the
Google Fonts link is dropped (system fonts are used instead).

  python tools3d/make_app_3d.py <three_dir> [vennela_page]

Plain GLB models (one textured mesh, e.g. the GPU-generated Akka in art/akka/3d/model/akka_gpu.glb)
get a minimal 360 viewer of their own: see GLB_MODELS below.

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
# The TV shows the same friends (same pages, copied after each build).
COPIES = [ROOT / "apps" / "tv" / "assets" / "friends3d"]
# In the app only the 360 view shows: no title, text or buttons, full screen on the stage's light
# background. The friend faces front and turns only when dragged; pinch to zoom.
APP_CSS = """<style id="app-360">
  html, body { margin:0 !important; padding:0 !important; height:100% !important; overflow:hidden !important;
               background:#fff8ee !important; }
  main { padding:0 !important; margin:0 !important; max-width:none !important; }
  main > h1, main > .sub, main > .controls, main > .note, #status { display:none !important; }
  #stage { position:fixed !important; inset:0 !important; width:100vw !important; height:100vh !important;
           max-height:none !important; aspect-ratio:auto !important; border:0 !important; border-radius:0 !important;
           background:#fff8ee !important; }
</style>"""

# The app's canvas cream (C.pBg in apps/phone/lib/app/theme.dart): the stage melts into the screen,
# so the friend stands on the app's own background with only a soft floor shadow.
STAGE = "fff8ee"

ADDONS = ["loaders/GLTFLoader.js", "controls/OrbitControls.js", "environments/RoomEnvironment.js", "utils/BufferGeometryUtils.js"]


# id -> (GLB file, alt text). Each gets a minimal turning viewer (no rig, no fur).
GLB_MODELS = {"akka": (ROOT / "art/akka/3d/model/akka_gpu.glb", "Elder sister")}

GLB_PAGE = """<title>{name} 3D</title>
<style>html,body{{margin:0;height:100%;overflow:hidden;background:#fff8ee}}#stage{{position:fixed;inset:0;touch-action:none}}
#stage canvas{{width:100%;height:100%;display:block}}</style>
<div id="stage" aria-label="{name}, turning in 3D"></div>
<script type="module">
import * as THREE from 'three';
import {{ GLTFLoader }} from 'three/addons/loaders/GLTFLoader.js';
import {{ OrbitControls }} from 'three/addons/controls/OrbitControls.js';
import {{ RoomEnvironment }} from 'three/addons/environments/RoomEnvironment.js';
const stage = document.getElementById('stage');
const renderer = new THREE.WebGLRenderer({{ antialias: true }});
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.ACESFilmicToneMapping;
stage.appendChild(renderer.domElement);
const scene = new THREE.Scene();
scene.background = new THREE.Color(0xfff8ee);
const pmrem = new THREE.PMREMGenerator(renderer);
scene.environment = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
const camera = new THREE.PerspectiveCamera(30, 1, 0.01, 100);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true; controls.enablePan = false; controls.autoRotate = false; // faces front; turns only when dragged
// soft round shadow under the feet
const shadow = new THREE.Mesh(new THREE.CircleGeometry(1, 48), new THREE.MeshBasicMaterial({{ color: 0x000000, transparent: true, opacity: 0.12 }}));
shadow.rotation.x = -Math.PI / 2; scene.add(shadow);
// The model sits in a holder so touch play can move the whole figure.
const holder = new THREE.Group(); scene.add(holder);
let act = null;                       // {{ kind, t0 }}
let sleepy = false, talkUntil = 0;
window.chikuuMood = (m) => {{
  sleepy = m === 'sleepy';
  if (m === 'calm' || m === 'neutral' || m === 'sleepy') {{ act = null; return; }}
  act = {{ kind: m, t0: performance.now() / 1000 }};
}};
window.chikuuSpin = () => {{ act = {{ kind: 'spin', t0: performance.now() / 1000 }}; }};
window.chikuuTalk = (sec) => {{ talkUntil = performance.now() / 1000 + sec; }};
function moves(now) {{
  let y = 0, rz = 0, ry = 0, rx = sleepy ? 0.18 : 0, sc = 1;
  if (act) {{
    const t = now - act.t0;
    if (act.kind === 'hello') {{ y = 0.05 * Math.abs(Math.sin(t * 9)) * Math.max(0, 1 - t / 1.6); rz = 0.06 * Math.sin(t * 9) * Math.max(0, 1 - t / 1.6); if (t > 1.6) act = null; }}
    else if (act.kind === 'surprised') {{ y = 0.22 * Math.max(0, Math.sin(Math.min(t / 0.5, 1) * Math.PI)); sc = 1 + 0.05 * Math.max(0, Math.sin(Math.min(t / 0.5, 1) * Math.PI)); if (t > 0.6) act = null; }}
    else if (act.kind === 'cheer') {{ rz = 0.12 * Math.sin(t * 16) * Math.max(0, 1 - t / 2.2); y = 0.03 * Math.abs(Math.sin(t * 16)); if (t > 2.2) act = null; }}
    else if (act.kind === 'spin') {{ const k = Math.min(t / 0.9, 1); ry = Math.PI * 2 * (1 - Math.pow(1 - k, 3)); if (t > 0.9) act = null; }}
  }}
  if (now < talkUntil) {{ sc *= 1 + 0.015 * Math.sin(now * 22); y += 0.01 * Math.abs(Math.sin(now * 11)); }}
  if (sleepy) y += 0.01 * Math.sin(now * 1.5);
  holder.position.y = y * (fitSize ? fitSize.y : 1); holder.rotation.set(rx, ry, rz); holder.scale.setScalar(sc);
}}
new GLTFLoader().load('data:model/gltf-binary;base64,{glb}', (gltf) => {{
  const model = gltf.scene; holder.add(model);
  const box = new THREE.Box3().setFromObject(model), size = box.getSize(new THREE.Vector3()), centre = box.getCenter(new THREE.Vector3());
  model.position.sub(centre); model.position.y += size.y / 2;              // stand on the floor
  shadow.scale.setScalar(Math.max(size.x, size.z) * 0.45);
  controls.target.set(0, size.y * 0.5, 0);
  fitSize = size; fit();
}});
// Fit the whole model (height and width, any turn) in the view; again on every resize.
let fitSize = null;
function fit() {{
  if (!fitSize) return;
  const t = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2));
  const wide = Math.max(fitSize.x, fitSize.z);               // widest it gets while turning
  const dist = Math.max(fitSize.y / (2 * t), wide / (2 * t * camera.aspect)) * 1.12;
  camera.position.set(0, fitSize.y * 0.55, dist); camera.near = dist / 100; camera.far = dist * 10; camera.updateProjectionMatrix();
  controls.minDistance = dist * 0.4; controls.maxDistance = dist * 2.5;
}}
function size() {{ const w = stage.clientWidth, h = stage.clientHeight; renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix(); fit(); }}
new ResizeObserver(size).observe(stage); size();
renderer.setAnimationLoop(() => {{ moves(performance.now() / 1000); controls.update(); renderer.render(scene, camera); }});
</script>"""


def build_glb(pid: str, glb: pathlib.Path, name: str, imap: str) -> None:
    page = GLB_PAGE.format(name=name, glb=base64.b64encode(glb.read_bytes()).decode())
    head = ('<!doctype html><html><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">'
            '<!-- Built by tools3d/make_app_3d.py; three.js 0.160.0 (c) three.js authors, MIT licence. -->'
            + imap + '</head><body>\n')
    dest = OUT / f"{pid}.html"
    dest.write_text(head + page + "\n" + play_script() + "\n</body></html>\n", encoding="utf-8", newline="\n")
    print(f"{dest.relative_to(ROOT)}: {dest.stat().st_size // 1024} KB")


PLAY_JS = (ROOT / "tools3d" / "friend_play.js").read_text(encoding="utf-8")


def play_script() -> str:
    assert "</script>" not in PLAY_JS
    return "<script>\n" + PLAY_JS + "\n</script>"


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
    # studio grey -> the app's cream, in the page CSS and in the three.js scene
    html, n = re.subn(r"scene\.background = new THREE\.Color\(0x[0-9a-fA-F]{6}\);",
                      f"scene.background = new THREE.Color(0x{STAGE});", html, count=1)
    assert n == 1, f"{page}: no scene background found"
    html = re.sub(r"--stage:#[0-9a-fA-F]{6}", f"--stage:#{STAGE}", html, count=1)
    assert "cdn.jsdelivr.net" not in html, f"{page}: still loads from the CDN"
    head = ('<!doctype html><html><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">'
            '<!-- Built by tools3d/make_app_3d.py; three.js 0.160.0 (c) three.js authors, MIT licence. -->'
            '</head><body>\n')
    OUT.mkdir(parents=True, exist_ok=True)
    dest = OUT / out_name
    dest.write_text(head + html + "\n" + APP_CSS + "\n" + play_script() + "\n</body></html>\n", encoding="utf-8", newline="\n")
    print(f"{dest.relative_to(ROOT)}: {dest.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    three = pathlib.Path(sys.argv[1])
    imap = import_map(three)
    build(ROOT / "docs/surya-3d.html", "surya.html", imap)
    venn = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "docs/vennela-3d.html"
    build(venn, "vennela.html", imap)
    for pid, (glb, name) in GLB_MODELS.items():
        if glb.exists():
            build_glb(pid, glb, name, imap)
    for dest in COPIES:
        dest.mkdir(parents=True, exist_ok=True)
        for f in OUT.glob("*.html"):
            (dest / f.name).write_bytes(f.read_bytes())
        print(f"copied to {dest.relative_to(ROOT)}")
