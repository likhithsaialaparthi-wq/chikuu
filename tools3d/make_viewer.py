"""Builds docs/surya-3d.html: one self-contained page (GLB embedded as base64) showing the 3D Surya.
Published as a claude.ai Artifact. Run: python tools3d/make_viewer.py"""
import base64
import json
import pathlib
import re
import struct

ROOT = pathlib.Path(__file__).resolve().parents[1]
# the picture-textured model (tools3d/blender/bake_views.py) when it is there and newer than the plain build
PRIM, BAKED = ROOT / "art/surya/3d/model/surya_prim.glb", ROOT / "art/surya/3d/model/surya_baked.glb"
SRC = BAKED if BAKED.exists() and (not PRIM.exists() or BAKED.stat().st_mtime >= PRIM.stat().st_mtime) else PRIM
print("model:", SRC.name)
glb = SRC.read_bytes()
b64 = base64.b64encode(glb).decode()
# triangle count for the note, from the GLB's JSON chunk
gltf = json.loads(glb[20:20 + struct.unpack("<I", glb[12:16])[0]])
tris = sum(gltf["accessors"][pr["indices"]]["count"] // 3 for m in gltf["meshes"] for pr in m["primitives"])
# puppet/fur.js inlined: the page must have no relative imports, so drop its `export` keywords
fur = (ROOT / "puppet/fur.js").read_text(encoding="utf-8")
fur = re.sub(r"^export (?=(function|const|let|class) )", "", fur, flags=re.M)
assert not re.search(r"^\s*(import|export)\b", fur, flags=re.M), "fur.js must stay import/export free"
html = r'''<title>Surya 3D</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Baloo+2:wght@600;700&family=Inter:wght@400;500&display=swap">
<style>
/* Layout: one stage card with the turning toy, a control strip beneath; warm toy-shop palette */
:root { --bg:#fbf4e8; --card:#fffaf2; --fg:#3a2714; --muted:#86684a; --accent:#d9661f; --line:#efdcc0; --stage:#dbdbdb;
        --display:"Baloo 2", "Trebuchet MS", system-ui, sans-serif; --body:Inter, system-ui, sans-serif; }
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) { --bg:#1d1711; --card:#2a2118; --fg:#f6e9d6; --muted:#c3a885; --accent:#f08a43; --line:#3e3124; color-scheme:dark } }
:root[data-theme="dark"] { --bg:#1d1711; --card:#2a2118; --fg:#f6e9d6; --muted:#c3a885; --accent:#f08a43; --line:#3e3124; color-scheme:dark }
body { background:var(--bg); color:var(--fg); font-family:var(--body); padding-left:max(16px, env(safe-area-inset-left, 0px)); padding-right:max(16px, env(safe-area-inset-right, 0px)); padding-block:16px; }
main { max-width:980px; margin:0 auto; display:flex; flex-direction:column; gap:14px; }
h1 { font-family:var(--display); font-size:1.9rem; margin:0; line-height:1.1; text-wrap:balance; }
.sub { color:var(--muted); margin:0; max-width:65ch; line-height:1.5; }
#stage { position:relative; width:100%; max-width:100%; aspect-ratio:4/3; max-height:72vh; border-radius:20px; overflow:hidden; border:1px solid var(--line);
         background:var(--stage); touch-action:none; }   /* light studio grey in both themes, like the Gemini art */
#stage canvas { width:100%; height:100%; display:block; }
#status { position:absolute; left:12px; top:10px; font-size:12px; color:var(--muted); background:color-mix(in srgb, var(--card) 80%, transparent); padding:4px 8px; border-radius:8px; }
.controls { display:flex; flex-wrap:wrap; gap:8px; }
.group { display:flex; flex-wrap:wrap; gap:6px; align-items:center; }
.group span { font-size:11px; text-transform:uppercase; letter-spacing:.06em; color:var(--muted); margin-right:2px; }
button { font:inherit; font-size:14px; padding:8px 12px; border-radius:999px; border:1px solid var(--line); background:var(--card); color:var(--fg); cursor:pointer; }
button:hover { border-color:var(--accent); }
button:focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
button.on { background:var(--accent); border-color:var(--accent); color:#fff; }
.note { font-size:13px; color:var(--muted); margin:0; line-height:1.5; max-width:70ch; }
@media (prefers-reduced-motion: reduce) { * { transition:none !important; } }
/* #compare: the stage alone, filling the window on the reference picture's grey (tools3d/compare_front.py) */
.compare body { margin:0; padding:0; background:#dbdbdb; }
.compare main { max-width:none; display:block; }
.compare main > :not(#stage), .compare #status { display:none; }
.compare #stage { position:fixed; left:0; top:0; width:1024px; height:1024px; max-height:none; aspect-ratio:auto; border:0; border-radius:0; background:#dbdbdb; }
</style>
<main>
  <h1>Surya in 3D</h1>
  <p class="sub">The plush bunny friend from Chikuu, built from smooth shapes fitted to the Gemini art. Drag to turn him, pinch or scroll to zoom.</p>
  <div id="stage"><div id="status">Loading Surya…</div></div>
  <div class="controls">
    <div class="group"><span>Look</span><button id="b-turn" class="on">Turning</button><button data-view="0">Front</button><button data-view="90">Side</button><button data-view="180">Back</button></div>
    <div class="group"><span>Mood</span><button data-mood="neutral" class="on">Calm</button><button data-mood="hello">Hello</button><button data-mood="cheer">Cheer</button><button data-mood="surprised">Surprised</button><button data-mood="sleepy">Sleepy</button></div>
    <div class="group"><span>Face</span><button id="b-talk">Talk</button><button id="b-blink">Blink</button></div>
    <div class="group"><span>Fur</span><button id="b-fur-on">On</button><button id="b-fur-off">Off</button><button data-furq="high">High</button><button data-furq="low">Low</button></div>
  </div>
  <p class="note">__TRIS__ triangles, __MB__ MB. Head, ears, arms, legs, tail, eyelids and mouth are separate jointed parts that the app moves. The fur is drawn as stacked layers over the furry parts: 24 on High, 8 on Low, so each furry triangle is drawn 24 or 8 more times. Low is chosen automatically on touch screens and devices with 4 or fewer cores; it has not yet been timed on a real phone or TV box, so switch Fur off if it stutters.</p>
</main>
<script type="importmap">{ "imports": { "three": "https://cdn.jsdelivr.net/npm/three@0.160.0/build/three.module.js", "three/addons/": "https://cdn.jsdelivr.net/npm/three@0.160.0/examples/jsm/" } }</script>
<script type="module">
import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
const B64 = "__GLB__";
// ---- puppet/fur.js, inlined by tools3d/make_viewer.py ----
__FUR__
// ---- end of fur.js ----
const D = Math.PI / 180;
// URL options, in the hash or the query: #compare (still front view framed like the reference picture),
// furScale=1.35 (multiply every fur length)
const OPT = new URLSearchParams(location.hash.slice(1) + '&' + location.search.slice(1));
const CMP = OPT.has('compare'), FUR_SCALE = Number(OPT.get('furScale')) || 1;
const VIEW = OPT.get('view');   // view=90: still picture from that angle (degrees), for seam checks
const LIGHT = { env: 0.55, hemi: 0.7, key: 0.7 };   // light levels; tuned with tools3d/compare_front.py (light=env,hemi,key overrides)
if (OPT.get('light')) OPT.get('light').split(',').map(Number).forEach((v, i) => { LIGHT[['env', 'hemi', 'key'][i]] = v; });
if (CMP) {
  document.documentElement.classList.add('compare');
  const err = (m) => { console.log('PAGE_ERROR: ' + m); document.title = 'ERROR'; };
  const ce = console.error.bind(console);
  console.error = (...a) => { err(a.map(String).join(' ')); ce(...a); };
  addEventListener('error', (e) => err(e.message));
  addEventListener('unhandledrejection', (e) => err(String(e.reason)));
}
const stage = document.getElementById('stage'), status = document.getElementById('status');
const renderer = new THREE.WebGLRenderer({ antialias: true });   // MSAA: the fur's soft strand tips use alpha-to-coverage
renderer.setPixelRatio(CMP ? 1 : Math.min(devicePixelRatio, 2));
renderer.outputColorSpace = THREE.SRGBColorSpace;
renderer.toneMapping = THREE.NoToneMapping;   // ACES darkened and browned the mustard yellow
stage.appendChild(renderer.domElement);
const scene = new THREE.Scene();
// Soft, bright, low-contrast studio light like the Gemini art: a room environment, a white sky/grey floor
// fill and a broad frontal key; the stage is the art's light grey
scene.background = new THREE.Color(0xdbdbdb);
scene.environment = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), 0.04).texture;
scene.add(new THREE.HemisphereLight(0xffffff, 0xcfc8bd, LIGHT.hemi));
const key = new THREE.DirectionalLight(0xffffff, LIGHT.key); key.position.set(0.4, 1.2, 2.5); scene.add(key);
const camera = new THREE.PerspectiveCamera(28, 4 / 3, 0.01, 50);
camera.position.set(0, 0.55, 2.7);
const controls = new OrbitControls(camera, renderer.domElement);
controls.target.set(0, 0.5, 0); controls.enableDamping = true; controls.autoRotate = true; controls.autoRotateSpeed = 1.6;
controls.minDistance = 1.0; controls.maxDistance = 5;
const shadowTex = (() => {   // soft contact shadow: a radial fade
  const c = document.createElement('canvas'); c.width = c.height = 128;
  const g = c.getContext('2d'), r = g.createRadialGradient(64, 64, 0, 64, 64, 64);
  r.addColorStop(0, 'rgba(0,0,0,1)'); r.addColorStop(0.45, 'rgba(0,0,0,0.6)'); r.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = r; g.fillRect(0, 0, 128, 128); return new THREE.CanvasTexture(c);
})();
const shadow = new THREE.Mesh(new THREE.CircleGeometry(0.3, 48), new THREE.MeshBasicMaterial({ color: 0x5c5650, map: shadowTex, transparent: true, opacity: 0.45, depthWrite: false }));
shadow.rotation.x = -Math.PI / 2; shadow.scale.set(1, 0.5, 1); scene.add(shadow);
function size() { const w = CMP ? 1024 : stage.clientWidth, h = CMP ? 1024 : stage.clientHeight; renderer.setSize(w, h, false); camera.aspect = w / h; camera.updateProjectionMatrix(); }
new ResizeObserver(size).observe(stage); size();

const rig = {};
const fs = { on: true, q: (navigator.hardwareConcurrency <= 4 || matchMedia('(pointer: coarse)').matches) ? 'low' : 'high' };
let fur = null;
function showFur() {
  if (fur) fur.setQuality(fs.on ? fs.q : 'off');
  document.getElementById('b-fur-on').classList.toggle('on', fs.on); document.getElementById('b-fur-off').classList.toggle('on', !fs.on);
  document.querySelectorAll('[data-furq]').forEach((x) => x.classList.toggle('on', fs.on && x.dataset.furq === fs.q));
}
document.getElementById('b-fur-on').onclick = () => { fs.on = true; showFur(); };
document.getElementById('b-fur-off').onclick = () => { fs.on = false; showFur(); };
document.querySelectorAll('[data-furq]').forEach((b) => b.onclick = () => { fs.on = true; fs.q = b.dataset.furq; showFur(); });
showFur();
const bytes = Uint8Array.from(atob(B64), (c) => c.charCodeAt(0));
new GLTFLoader().parse(bytes.buffer, '', (gltf) => {
  scene.add(gltf.scene); rig.root = gltf.scene;
  for (const n of ['body','head','earL','earR','armL','armR','legL','legR','tail','lidL','lidR','mouth']) rig[n] = gltf.scene.getObjectByName(n);
  let baked = false;   // unlit parts carry the picture's fur in their texture (bake_views.py); the rest is untouched
  gltf.scene.traverse((o) => { if (o.isMesh) { o.material.envMapIntensity = LIGHT.env; if (o.material.isMeshBasicMaterial) { baked = true; if (o.material.map) o.material.map.anisotropy = 8; } } });
  // baked: fur all over, 1.7x longer, finer and denser, tips curling and fading out (soft plush, not spikes), every shell the picture's colour (no dark roots, no tuft mottling), thinned
  // a little where it faces the camera so the picture's own strands show through
  const halo = OPT.has('halo') ? Number(OPT.get('halo')) : 0.35;
  fur = addFur(gltf.scene, THREE, { furScale: FUR_SCALE, strandsPerUnit: Number(OPT.get('spu')) || undefined, baked: { furScale: FUR_SCALE * (Number(OPT.get('bfs')) || 1.7), halo, root: 1, tip: 0, shade: 0, strandsPerUnit: Number(OPT.get('bspu')) || 560,
    curl: OPT.has('curl') ? Number(OPT.get('curl')) : 3.0, soft: OPT.has('soft') ? Number(OPT.get('soft')) : 0.7, droop: 0.7 } }); showFur();
  status.textContent = 'Drag to turn';
  if (CMP) frameCompare();
  if (CMP && VIEW) { const a = Number(VIEW) * D, d = camera.position.z, cy = camera.position.y; camera.position.set(-Math.sin(a) * d, cy, Math.cos(a) * d); camera.lookAt(0, cy, 0); }
}, (e) => { status.textContent = 'Could not load the model'; console.error(e); });

// moods: degrees for joints; lids 0 open .. 1 closed; mouth 0..1
const BASE = { aL: 0, aR: 0, wave: 0, tilt: 0, nod: 0, ear: 0, earDroop: 0, lids: 0, mouth: 0, hop: 0, bob: 0.006 };
const MOODS = {
  neutral: {},
  hello: { aL: 85, wave: 18, tilt: 5, ear: 6 },
  cheer: { aL: 95, aR: 95, hop: 1, ear: 10, mouth: 0.6 },
  surprised: { aL: 40, aR: 40, nod: -6, ear: -6, mouth: 0.55 },
  sleepy: { nod: 18, tilt: 9, earDroop: 34, ear: 14, lids: 0.95, bob: 0.003 },
};
let target = { ...BASE }; const p = { ...BASE };
let talkUntil = 0, blinkT = -1, nextBlink = 2;
document.querySelectorAll('[data-mood]').forEach((b) => b.onclick = () => {
  target = { ...BASE, ...MOODS[b.dataset.mood] };
  document.querySelectorAll('[data-mood]').forEach((x) => x.classList.toggle('on', x === b));
});
const turnBtn = document.getElementById('b-turn');
turnBtn.onclick = () => { controls.autoRotate = !controls.autoRotate; turnBtn.classList.toggle('on', controls.autoRotate); };
document.querySelectorAll('[data-view]').forEach((b) => b.onclick = () => {
  const a = Number(b.dataset.view) * D; camera.position.set(-Math.sin(a) * 2.7, 0.55, Math.cos(a) * 2.7);
  controls.target.set(0, 0.5, 0); controls.autoRotate = false; turnBtn.classList.remove('on');
});
document.getElementById('b-talk').onclick = () => { talkUntil = performance.now() / 1000 + 2.4; };
document.getElementById('b-blink').onclick = () => { blinkT = 0; };

// #compare: front view, model height mapped to 919 px of a 1024 px window with the feet on row 959, like
// art/surya/3d/surya_1_front.png. Solved on the projected vertices of the bare model (fur shells left out).
function frameCompare() {
  fs.on = true; fs.q = 'high'; showFur();
  controls.enabled = false; controls.autoRotate = false;
  const gl = renderer.getContext(); console.log('COMPARE_MSAA_SAMPLES ' + gl.getParameter(gl.SAMPLES));
  const H = renderer.domElement.height, TOP = 39, BOT = 959, CX = 512;
  camera.fov = 20; camera.updateProjectionMatrix();
  rig.root.updateMatrixWorld(true);
  const pts = [], v = new THREE.Vector3();
  rig.root.traverse((o) => {
    if (!o.isMesh || o.isInstancedMesh) return;
    for (let n = o; n; n = n.parent) if (n.scale.y < 0.05) return;   // the closed mouth
    const pa = o.geometry.attributes.position;
    for (let i = 0; i < pa.count; i++) pts.push(v.fromBufferAttribute(pa, i).applyMatrix4(o.matrixWorld).clone());
  });
  let d = 3.2, cy = 0.5, cx = 0;
  for (let it = 0; it < 8; it++) {
    camera.position.set(cx, cy, d); camera.lookAt(cx, cy, 0); camera.updateMatrixWorld();
    let y0 = Infinity, y1 = -Infinity, x0 = Infinity, x1 = -Infinity;
    for (const q of pts) { v.copy(q).project(camera); y0 = Math.min(y0, v.y); y1 = Math.max(y1, v.y); x0 = Math.min(x0, v.x); x1 = Math.max(x1, v.x); }
    const top = (1 - y1) / 2 * H, bot = (1 - y0) / 2 * H, mid = (x0 + x1) / 4 * H + H / 2;
    const perPx = 2 * d * Math.tan(camera.fov * D / 2) / H;
    d *= (bot - top) / (BOT - TOP);
    cy -= ((bot + top) / 2 - (BOT + TOP) / 2) * perPx; cx += (mid - CX) * perPx;
  }
}
let frames = 0;
let last = performance.now() / 1000;
renderer.setAnimationLoop(() => {
  const now = CMP ? 0 : performance.now() / 1000, dt = Math.min(0.05, now - last); last = now;   // #compare: time stands still
  for (const k in BASE) p[k] += (target[k] - p[k]) * (1 - Math.exp(-7 * dt));
  if (fur) fur.update(now);
  if (rig.root) {
    const bob = Math.sin(now * Math.PI) * p.bob;
    const hop = p.hop > 0.05 ? Math.abs(Math.sin(now * Math.PI * 1.6)) * 0.045 * p.hop : 0;
    rig.root.position.y = Math.max(0, bob) + hop;
    shadow.scale.set(1 - hop * 3, 0.5 * (1 - hop * 3), 1);
    const sw = Math.sin(now * 2 * Math.PI * 0.5) * 3, wv = Math.sin(now * 2 * Math.PI * 2.2) * p.wave;
    if (rig.armL) rig.armL.rotation.z = (p.aL + sw + wv) * D;
    if (rig.armR) rig.armR.rotation.z = -(p.aR + sw) * D;
    if (rig.head) rig.head.rotation.set(p.nod * D, 0, p.tilt * D);
    const es = Math.sin(now * 2 * Math.PI * 0.55) * 5;
    if (rig.earL) rig.earL.rotation.set(-p.earDroop * D, 0, -(p.ear + es) * D);
    if (rig.earR) rig.earR.rotation.set(-p.earDroop * D, 0, (p.ear + es) * D);
    if (blinkT < 0 && now > nextBlink) blinkT = 0;
    let blink = 0;
    if (blinkT >= 0) { blinkT += dt; const u = blinkT / 0.16; blink = u < 0.5 ? u * 2 : Math.max(0, 2 - u * 2); if (u >= 1) { blinkT = -1; nextBlink = now + 2 + Math.random() * 4; } }
    const lid = Math.max(p.lids, blink);
    if (rig.lidL) rig.lidL.rotation.x = 75 * D * lid;
    if (rig.lidR) rig.lidR.rotation.x = 75 * D * lid;
    let m = p.mouth;
    if (now < talkUntil) m = Math.max(m, 0.15 + 0.75 * Math.abs(Math.sin(now * 13)) * (0.6 + 0.4 * Math.sin(now * 5)));
    if (rig.mouth) rig.mouth.scale.y = Math.max(0.001, m);
  }
  if (!CMP) controls.update();
  renderer.render(scene, camera);
  if (CMP && rig.root && ++frames === 5) { window.__ready = true; console.log('COMPARE_READY'); }
});
</script>
'''
html = html.replace("__TRIS__", f"{tris:,}").replace("__MB__", f"{len(glb) / 1e6:.1f}").replace("__FUR__", fur).replace("__GLB__", b64)
out = ROOT / "docs/surya-3d.html"
open(out, "w", encoding="utf-8").write(html)
print(out, len(html) // 1024, "KB")
