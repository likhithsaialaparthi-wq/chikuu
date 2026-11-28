// Shell-textured fur for the Surya plush (three.js 0.160). No imports: THREE is passed in, so
// tools3d/make_viewer.py can inline this file into the self-contained page (it strips the `export`s).
//
// addFur(root, THREE, { quality, strandsPerUnit, furScale, alphaToCoverage }) -> { setQuality('high'|'low'|'off'), update(timeSeconds) }
//
// Each furry mesh gets one InstancedMesh beside it (same parent, so it follows the rig): instance i is
// shell i, pushed out along the normal by fur * h (h = shell height 0..1). Strands come from a tiling
// height texture made once, grouped into tufts by a second texture; a fragment is kept where its strand is
// taller than the shell (alpha test, or alpha-to-coverage when asked; no blending). The shell material is a clone of the part's own material, so map, colour, vertex
// colours, sheen and scene lighting all carry over.

const FUR_HIGH = 24, FUR_LOW = 8;           // shells per furry mesh; FUR_HIGH must be a multiple of FUR_LOW
const FUR_TILE = 64;                        // strands across one tile of the strand texture
const FUR_TEX = 256;                        // strand texture size (texels)
const FUR_CLUMPS = 9;                       // tufts across one tile: strands lean together into soft tufts

// Fallback fur lengths in model units (Surya is 1.0 tall), by the first "_"-separated word of the
// nearest named node: head_skin -> head, lidL_shell -> lidL, pawL -> (parent) armL, neck -> (parent) head.
export const FUR_BY_NAME = {
  head: 0.014, lidL: 0.014, lidR: 0.014, body: 0.016, earL: 0.008, earR: 0.008, armL: 0.013, armR: 0.013,
  legL: 0.013, legR: 0.013, footL: 0.012, footR: 0.012, foot: 0.012, feet: 0.012,
  tail: 0.024, tuft: 0.018, muzzle: 0.008,
};
export const NO_FUR = /eye|nose|mouth|smile|tongue|band|scarf|inner|blush/i;

// Fur length for one mesh: glTF extras first (mesh, then material), else the fallback table.
export function furLengthFor(mesh) {
  const mat = Array.isArray(mesh.material) ? mesh.material[0] : mesh.material;
  if (typeof mesh.userData?.fur === 'number') return Math.max(0, mesh.userData.fur);
  if (typeof mat?.userData?.fur === 'number') return Math.max(0, mat.userData.fur);
  const own = [mesh.name, mesh.userData?.name, mesh.geometry?.name, mat?.name];
  if (own.some((s) => s && NO_FUR.test(s))) return 0;
  for (let n = mesh; n; n = n.parent) {
    const key = (n.name || '').split('_')[0];
    if (Object.prototype.hasOwnProperty.call(FUR_BY_NAME, key)) return FUR_BY_NAME[key];
    if (n !== mesh && n.name && NO_FUR.test(n.name)) return 0;   // e.g. anything inside the mouth
  }
  return 0;
}

const smooth = (a, b, x) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };

// Per-vertex fur scale 0..1 for one furry mesh. P: its positions (xyz, anchor space). nbrs: the other meshes
// under the same anchor ({ p, n: positions and normals in anchor space, furry }). A vertex inside a
// neighbour gets no fur (so fur never pokes through the muzzle or a paw); near a non-furry part (eye, nose,
// mouth, ear lining, band, scarf) the fur fades to nothing so it never covers it.
export function furMask(P, nbrs, fur) {
  const clear = 0.002 + 0.4 * fur, reach = clear + 0.006 + 0.8 * fur;
  const out = new Float32Array(P.length / 3).fill(1);
  for (const nb of nbrs) {
    const q = nb.p, qn = nb.n, lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (let j = 0; j < q.length; j += 3) for (let a = 0; a < 3; a++) { lo[a] = Math.min(lo[a], q[j + a]); hi[a] = Math.max(hi[a], q[j + a]); }
    for (let i = 0, v = 0; i < P.length; i += 3, v++) {
      const x = P[i], y = P[i + 1], z = P[i + 2];
      if (x < lo[0] - reach || x > hi[0] + reach || y < lo[1] - reach || y > hi[1] + reach || z < lo[2] - reach || z > hi[2] + reach) continue;
      let best = Infinity, bj = 0;
      for (let j = 0; j < q.length; j += 3) {
        const dx = x - q[j], dy = y - q[j + 1], dz = z - q[j + 2], d2 = dx * dx + dy * dy + dz * dz;
        if (d2 < best) { best = d2; bj = j; }
      }
      const s = (x - q[bj]) * qn[bj] + (y - q[bj + 1]) * qn[bj + 1] + (z - q[bj + 2]) * qn[bj + 2];   // < 0: inside
      const k = nb.furry ? smooth(-0.5 * fur, 0.5 * fur, s) : (s <= 0 ? 0 : smooth(clear, reach, Math.sqrt(best)));
      if (k < out[v]) out[v] = k;
    }
  }
  return out;
}

// Tiling strand texture: R = strand height (0 between strands), G = distance from the strand's centre
// (0 centre .. 1 edge, 1 between strands). One jittered strand per 4x4-texel cell, so the pile is dense.
let strandTex = null;
function makeStrandTexture(THREE) {
  if (strandTex) return strandTex;
  let seed = 0x5eed;
  const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const cell = FUR_TEX / FUR_TILE, strands = [];
  for (let cy = 0; cy < FUR_TILE; cy++) for (let cx = 0; cx < FUR_TILE; cx++) {
    strands.push({ x: (cx + 0.2 + 0.6 * rnd()) * cell, y: (cy + 0.2 + 0.6 * rnd()) * cell, r: cell * (0.34 + 0.14 * rnd()), h: 0.55 + 0.45 * Math.pow(rnd(), 0.6) });
  }
  const data = new Uint8Array(FUR_TEX * FUR_TEX * 4);
  for (let y = 0; y < FUR_TEX; y++) for (let x = 0; x < FUR_TEX; x++) {
    let g = 1, h = 0;
    const cx0 = Math.floor(x / cell), cy0 = Math.floor(y / cell);
    for (let oy = -1; oy <= 1; oy++) for (let ox = -1; ox <= 1; ox++) {
      const cx = (cx0 + ox + FUR_TILE) % FUR_TILE, cy = (cy0 + oy + FUR_TILE) % FUR_TILE, s = strands[cy * FUR_TILE + cx];
      let dx = x + 0.5 - s.x, dy = y + 0.5 - s.y;
      dx -= Math.round(dx / FUR_TEX) * FUR_TEX; dy -= Math.round(dy / FUR_TEX) * FUR_TEX;   // wrap around the tile
      const d = Math.hypot(dx, dy) / s.r;
      if (d < 1 && d < g) { g = d; h = s.h; }
    }
    const o = (y * FUR_TEX + x) * 4;
    data[o] = Math.round(h * 255); data[o + 1] = Math.round(g * 255); data[o + 2] = 0; data[o + 3] = 255;
  }
  strandTex = new THREE.DataTexture(data, FUR_TEX, FUR_TEX, THREE.RGBAFormat);
  strandTex.wrapS = strandTex.wrapT = THREE.RepeatWrapping;
  strandTex.magFilter = THREE.LinearFilter; strandTex.minFilter = THREE.LinearMipmapLinearFilter;
  strandTex.generateMipmaps = true; strandTex.anisotropy = 4; strandTex.needsUpdate = true;
  return strandTex;
}

// Tiling tuft texture (same tile as the strands): RG = vector from the texel to its tuft's centre, in tuft
// radii (0.5 = no offset), B = a shade per tuft for subtle colour variation. Tufts are jittered Voronoi cells.
let clumpTex = null;
function makeClumpTexture(THREE) {
  if (clumpTex) return clumpTex;
  let seed = 0xc1a5;
  const rnd = () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const cell = FUR_TEX / FUR_CLUMPS, tufts = [];
  for (let i = 0; i < FUR_CLUMPS * FUR_CLUMPS; i++) tufts.push({ x: (i % FUR_CLUMPS + 0.15 + 0.7 * rnd()) * cell, y: (Math.floor(i / FUR_CLUMPS) + 0.15 + 0.7 * rnd()) * cell, s: rnd() });
  const data = new Uint8Array(FUR_TEX * FUR_TEX * 4);
  for (let y = 0; y < FUR_TEX; y++) for (let x = 0; x < FUR_TEX; x++) {
    let best = Infinity, bx = 0, by = 0, bs = 0;
    const cx0 = Math.floor(x / cell), cy0 = Math.floor(y / cell);
    for (let oy = -1; oy <= 1; oy++) for (let ox = -1; ox <= 1; ox++) {
      const t = tufts[((cy0 + oy + FUR_CLUMPS) % FUR_CLUMPS) * FUR_CLUMPS + (cx0 + ox + FUR_CLUMPS) % FUR_CLUMPS];
      let dx = t.x - x - 0.5, dy = t.y - y - 0.5;
      dx -= Math.round(dx / FUR_TEX) * FUR_TEX; dy -= Math.round(dy / FUR_TEX) * FUR_TEX;
      if (dx * dx + dy * dy < best) { best = dx * dx + dy * dy; bx = dx; by = dy; bs = t.s; }
    }
    const o = (y * FUR_TEX + x) * 4, clamp = (v) => Math.max(0, Math.min(255, Math.round(v)));
    data[o] = clamp(128 + 127 * bx / cell); data[o + 1] = clamp(128 + 127 * by / cell); data[o + 2] = Math.round(bs * 255); data[o + 3] = 255;
  }
  clumpTex = new THREE.DataTexture(data, FUR_TEX, FUR_TEX, THREE.RGBAFormat);
  clumpTex.wrapS = clumpTex.wrapT = THREE.RepeatWrapping;
  clumpTex.magFilter = clumpTex.minFilter = THREE.NearestFilter; clumpTex.needsUpdate = true;
  return clumpTex;
}

// A normal map that decodes to all zeros (a black image) tilts every normal into the surface and turns the
// plush dark brown; drop it so the part shades as smooth. Images we may not read are left alone.
export function dropBlankNormalMaps(root) {
  const seen = new Map();
  root.traverse((o) => {
    if (!o.isMesh) return;
    for (const m of Array.isArray(o.material) ? o.material : [o.material]) {
      const img = m?.normalMap?.image;
      if (!img || typeof document === 'undefined') continue;
      if (!seen.has(img)) {
        let blank = false;
        try {
          const c = document.createElement('canvas'); c.width = c.height = 16;
          const g = c.getContext('2d', { willReadFrequently: true }); g.drawImage(img, 0, 0, 16, 16);
          const d = g.getImageData(0, 0, 16, 16).data; let sum = 0;
          for (let i = 0; i < d.length; i += 4) sum += d[i] + d[i + 1] + d[i + 2];
          blank = sum / (d.length / 4 * 3) < 8;
        } catch { blank = false; }                               // cross-origin image: cannot tell
        seen.set(img, blank);
      }
      if (seen.get(img)) { m.normalMap = null; m.needsUpdate = true; }
    }
  });
}

// Average model units per UV unit along u and v (area-weighted), so strands are the same size on every part.
function uvScale(THREE, geo) {
  const P = geo.attributes.position, U = geo.attributes.uv, I = geo.index;
  const a = new THREE.Vector3(), b = new THREE.Vector3(), c = new THREE.Vector3(), e1 = new THREE.Vector3(), e2 = new THREE.Vector3();
  let su = 0, sv = 0, area = 0;
  const n = I ? I.count : P.count;
  for (let t = 0; t < n; t += 3) {
    const i0 = I ? I.getX(t) : t, i1 = I ? I.getX(t + 1) : t + 1, i2 = I ? I.getX(t + 2) : t + 2;
    a.fromBufferAttribute(P, i0); b.fromBufferAttribute(P, i1); c.fromBufferAttribute(P, i2);
    e1.subVectors(b, a); e2.subVectors(c, a);
    const du1 = U.getX(i1) - U.getX(i0), dv1 = U.getY(i1) - U.getY(i0), du2 = U.getX(i2) - U.getX(i0), dv2 = U.getY(i2) - U.getY(i0);
    const det = du1 * dv2 - du2 * dv1;
    if (Math.abs(det) < 1e-12) continue;
    const A = e1.clone().cross(e2).length() / 2;
    su += A * e1.clone().multiplyScalar(dv2).addScaledVector(e2, -dv1).divideScalar(det).length();
    sv += A * e2.clone().multiplyScalar(du1).addScaledVector(e1, -du2).divideScalar(det).length();
    area += A;
  }
  return area > 0 ? [su / area, sv / area] : null;
}

const FUR_VERT_HEAD = /* glsl */`
attribute float furShell;
attribute float furMask;
attribute vec2 furUv;
uniform float furLen;
uniform float furTime;
uniform vec2 furDensity;
varying float vFurH;
varying float vFurK;
varying vec2 vFurUv;
`;
const FUR_VERT_BODY = /* glsl */`
#include <begin_vertex>
vFurH = furShell; vFurK = furMask; vFurUv = furUv * furDensity;
{
  vec3 fn = normalize(objectNormal);
  float fl = furLen * furMask;
  // world down and a world sideways breeze, taken into this mesh's local space
  vec3 down = normalize((vec4(0.0, -1.0, 0.0, 0.0) * modelMatrix).xyz);
  vec3 side = normalize((vec4(1.0, 0.0, 0.35, 0.0) * modelMatrix).xyz);
  down -= fn * min(dot(down, fn), 0.0);                       // droop along the surface, never into it
  float sway = 0.5 * sin(furTime * 1.7 + dot(position, vec3(23.0, 17.0, 29.0))) + 0.5 * sin(furTime * 0.9 + position.y * 11.0);
  transformed += fn * fl * furShell + (down * 0.25 + side * (0.06 * sway)) * fl * furShell * furShell;
}
`;
const FUR_FRAG_HEAD = /* glsl */`
uniform sampler2D furTex;
uniform sampler2D furClump;
uniform float furA2C;
varying float vFurH;
varying float vFurK;
varying vec2 vFurUv;
float furA, furShade;
`;
// Coverage of this shell fragment, 0..1: strands lean into their tuft's centre as they rise (sampled where the
// strand under this point is rooted), tufts are dome-shaped, and each strand tapers to a soft tip. With MSAA
// the coverage goes out as alpha-to-coverage (soft, no 1-px dots); without it, a plain cut at 0.5.
const FUR_FRAG_MAIN = /* glsl */`void main() {
  {
    vec4 cl = texture2D(furClump, vFurUv);
    vec2 toC = (cl.rg - 0.502) * (2.0 / ${FUR_CLUMPS}.0);           // to the tuft centre, in tiles
    float lean = 0.55 * vFurH;
    vec4 fs = texture2D(furTex, vFurUv - toC * lean / (1.0 - lean));
    float tuft = 1.0 - 0.9 * dot(toC, toC) * ${FUR_CLUMPS * FUR_CLUMPS}.0;   // tufts: taller in the middle
    float strandH = fs.r * tuft;
    float edge = 1.0 - 0.8 * (vFurH / max(strandH, 0.001));
    furA = smoothstep(vFurH - 0.06, vFurH + 0.02, strandH) * (1.0 - smoothstep(edge - 0.3, edge + 0.05, fs.g))
         * smoothstep(0.2, 0.4, vFurK);
    furShade = cl.b;
    if (furA < (furA2C > 0.5 ? 0.04 : 0.5)) discard;
  }
`;
const FUR_FRAG_COLOUR = /* glsl */`
#include <color_fragment>
// roots only a little darker, tips a little lighter, tufts +-4%: the hue stays (darker roots read brown, 28 Nov)
diffuseColor.rgb *= mix(0.9, 1.0, vFurH) * (1.0 + 0.08 * smoothstep(0.6, 1.0, vFurH)) * (0.96 + 0.08 * furShade);
`;
// Grazing view (the silhouette): outer shells thin out, so the outline is a soft fuzz rather than a hard edge.
const FUR_FRAG_OUT = /* glsl */`
{
  float rim = 1.0 - abs(dot(normal, normalize(vViewPosition)));
  float a = furA * mix(1.0, 1.0 - 0.7 * vFurH, smoothstep(0.55, 0.95, rim));
  gl_FragColor = vec4(outgoingLight, furA2C > 0.5 ? a : 1.0);
}
`;
function furCompile(shader) {
  Object.assign(shader.uniforms, this.userData.furUniforms);
  shader.vertexShader = FUR_VERT_HEAD + shader.vertexShader.replace('#include <begin_vertex>', FUR_VERT_BODY);
  shader.fragmentShader = FUR_FRAG_HEAD + shader.fragmentShader
    .replace('void main() {', FUR_FRAG_MAIN)
    .replace('#include <color_fragment>', FUR_FRAG_COLOUR)
    .replace('#include <opaque_fragment>', FUR_FRAG_OUT);
}
const furCacheKey = () => 'chikuu-fur-2';

// Matrix from a node to `anchor`, with collapsed scales (the closed mouth is scaled to 0.001) read as 1,
// so parts hidden at rest are measured fully open.
function toAnchor(THREE, node, anchor) {
  const m = new THREE.Matrix4(), l = new THREE.Matrix4(), s = new THREE.Vector3();
  for (let n = node; n && n !== anchor; n = n.parent) {
    s.set(n.scale.x < 0.05 ? 1 : n.scale.x, n.scale.y < 0.05 ? 1 : n.scale.y, n.scale.z < 0.05 ? 1 : n.scale.z);
    m.premultiply(l.compose(n.position, n.quaternion, s));
  }
  return m;
}
function anchorSpace(THREE, mesh, anchor) {
  const m = toAnchor(THREE, mesh, anchor), nm = new THREE.Matrix3().getNormalMatrix(m);
  const pa = mesh.geometry.attributes.position, na = mesh.geometry.attributes.normal;
  const p = new Float32Array(pa.count * 3), n = new Float32Array(pa.count * 3), v = new THREE.Vector3();
  for (let i = 0; i < pa.count; i++) {
    v.fromBufferAttribute(pa, i).applyMatrix4(m); p.set([v.x, v.y, v.z], i * 3);
    v.fromBufferAttribute(na, i).applyMatrix3(nm).normalize(); n.set([v.x, v.y, v.z], i * 3);
  }
  return { p, n };
}

export function addFur(root, THREE, opts = {}) {
  const strandsPerUnit = opts.strandsPerUnit || 250;          // strands per model unit along the surface
  const time = { value: 0 }, tex = { value: makeStrandTexture(THREE) }, clump = { value: makeClumpTexture(THREE) };
  // alpha-to-coverage soft tips: opt-in. Under SwiftShader (headless Edge) it dithers per pixel into grain
  // (compare_front.py grain 7-8 vs 1.6 without), and it needs an antialias: true renderer.
  const a2c = opts.alphaToCoverage === true;
  dropBlankNormalMaps(root);
  const meshes = [];
  const furScale = opts.furScale || 1;                         // preview longer or shorter fur on any model
  root.traverse((o) => { if (o.isMesh && !o.isInstancedMesh && o.visible) meshes.push({ o, fur: furLengthFor(o) * furScale }); });
  const furry = meshes.filter((m) => m.fur > 0 && m.o.geometry.attributes.uv && m.o.geometry.attributes.normal && !Array.isArray(m.o.material));
  const furryParents = new Set(furry.map((m) => m.o.parent));
  const anchorOf = (o) => { let a = o.parent; while (a && !furryParents.has(a)) a = a.parent; return a; };
  // shell heights: the first FUR_LOW instances are the Low set (every other shell), all FUR_HIGH make High
  const step = FUR_HIGH / FUR_LOW, order = [];
  for (let i = 1; i <= FUR_HIGH; i++) if (i % step === 0) order.push(i / FUR_HIGH);
  for (let i = 1; i <= FUR_HIGH; i++) if (i % step !== 0) order.push(i / FUR_HIGH);
  const shells = [], identity = new THREE.Matrix4();
  for (const { o, fur } of furry) {
    const scale = uvScale(THREE, o.geometry);
    if (!scale) continue;
    const anchor = o.parent;
    const nbrs = meshes.filter((m) => m.o !== o && anchorOf(m.o) === anchor).map((m) => ({ ...anchorSpace(THREE, m.o, anchor), furry: m.fur > 0 }));
    const src = o.geometry, geo = new THREE.BufferGeometry();
    geo.setIndex(src.index);
    for (const k in src.attributes) geo.setAttribute(k, src.attributes[k]);   // same buffers as the part
    geo.setAttribute('furUv', src.attributes.uv);
    geo.setAttribute('furMask', new THREE.BufferAttribute(furMask(anchorSpace(THREE, o, anchor).p, nbrs, fur), 1));
    geo.setAttribute('furShell', new THREE.InstancedBufferAttribute(new Float32Array(order), 1));
    geo.boundingSphere = src.boundingSphere; geo.boundingBox = src.boundingBox;
    const mat = o.material.clone();
    mat.color = o.material.color;                              // share the colour object: tints follow the part
    Object.assign(mat, { side: THREE.FrontSide, transparent: false, depthWrite: true, alphaTest: 0 });
    mat.alphaToCoverage = a2c;
    mat.userData = { furUniforms: { furLen: { value: fur }, furTime: time, furTex: tex, furClump: clump, furA2C: { value: a2c ? 1 : 0 },
      furDensity: { value: new THREE.Vector2(scale[0], scale[1]).multiplyScalar(strandsPerUnit / FUR_TILE) } } };
    mat.onBeforeCompile = furCompile; mat.customProgramCacheKey = furCacheKey;
    const shell = new THREE.InstancedMesh(geo, mat, FUR_HIGH);
    for (let i = 0; i < FUR_HIGH; i++) shell.setMatrixAt(i, identity);
    shell.name = `${o.name}_fur`;
    shell.position.copy(o.position); shell.quaternion.copy(o.quaternion); shell.scale.copy(o.scale);
    shell.frustumCulled = false; shell.castShadow = shell.receiveShadow = false;
    anchor.add(shell);
    shells.push(shell);
  }
  function setQuality(q) {
    if (!['high', 'low', 'off'].includes(q)) throw new Error(`Unknown fur quality ${q}`);
    for (const s of shells) { s.visible = q !== 'off'; s.count = q === 'low' ? FUR_LOW : FUR_HIGH; }
  }
  setQuality(opts.quality || 'high');
  return { setQuality, update(t) { time.value = t; } };
}
