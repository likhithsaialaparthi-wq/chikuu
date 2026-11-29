// /tv/: the TV app's Flutter web build (src/tv_web.mjs), from a temp-dir fixture.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { startApp } from './helpers.mjs';

const root = mkdtempSync(path.join(tmpdir(), 'chikuu-tvweb-'));
const web = path.join(root, 'web');
const SECRET = 'FAKE_SECRET_DO_NOT_SERVE';
const INDEX = '<!DOCTYPE html><html><head><base href="/tv/"></head><body>tv</body></html>';
let app;
let missing;

const files = {
  'index.html': INDEX,
  'main.dart.js': 'main();',
  'flutter_service_worker.js': 'sw();',
  'flutter_bootstrap.js': 'boot();',
  'canvaskit/canvaskit.wasm': Buffer.from([0, 0x61, 0x73, 0x6d, 1, 0, 0, 0]),
  'assets/assets/friends3d/akka.html': '<!DOCTYPE html><title>akka</title>',
  'assets/fonts/MaterialIcons-Regular.otf': Buffer.from('OTTO'),
  'assets/packages/cupertino_icons/assets/CupertinoIcons.ttf': Buffer.from([0, 1, 0, 0]),
  'assets/FontManifest.json': '[]',
  'icons/Icon-192.png': Buffer.from([0x89, 0x50, 0x4e, 0x47]),
  'assets/AssetManifest.bin': Buffer.from([1, 2, 3]),
  '.hidden': SECRET,
};

before(async () => {
  writeFileSync(path.join(root, '.env'), `CHIKUU_DEV_TOKEN=${SECRET}\n`);
  for (const [rel, body] of Object.entries(files)) {
    mkdirSync(path.dirname(path.join(web, rel)), { recursive: true });
    writeFileSync(path.join(web, rel), body);
  }
  app = await startApp({ overrides: { tvWebDir: web } });
  missing = await startApp({ overrides: { tvWebDir: path.join(root, 'not-built') } });
});
after(async () => {
  await app.close();
  await missing.close();
  rmSync(root, { recursive: true, force: true });
});

/** Raw GET with the path sent exactly as written (fetch would fold "..", this does not). */
function rawGet(port, p) {
  return new Promise((resolve, reject) => {
    http.get({ host: '127.0.0.1', port, path: p }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
    }).on('error', reject);
  });
}

test('/tv and /tv/ serve index.html, no token, no-cache; HEAD has no body', async () => {
  for (const p of ['/tv', '/tv/', '/tv/index.html']) {
    const r = await fetch(`${app.base}${p}`);
    assert.equal(r.status, 200, p);
    assert.equal(r.headers.get('content-type'), 'text/html; charset=utf-8');
    assert.equal(r.headers.get('cache-control'), 'no-cache');
    assert.equal(await r.text(), INDEX);
  }
  const h = await fetch(`${app.base}/tv/`, { method: 'HEAD' });
  assert.equal(h.status, 200);
  assert.equal(h.headers.get('content-length'), String(Buffer.byteLength(INDEX)));
  assert.equal(await h.text(), '');
});

test('nested assets get the right content types; entry scripts are no-cache', async () => {
  const want = {
    'main.dart.js': 'text/javascript; charset=utf-8',
    'flutter_service_worker.js': 'text/javascript; charset=utf-8',
    'canvaskit/canvaskit.wasm': 'application/wasm',
    'assets/assets/friends3d/akka.html': 'text/html; charset=utf-8',
    'assets/fonts/MaterialIcons-Regular.otf': 'font/otf',
    'assets/packages/cupertino_icons/assets/CupertinoIcons.ttf': 'font/ttf',
    'assets/FontManifest.json': 'application/json; charset=utf-8',
    'icons/Icon-192.png': 'image/png',
    'assets/AssetManifest.bin': 'application/octet-stream',
  };
  for (const [rel, type] of Object.entries(want)) {
    const r = await fetch(`${app.base}/tv/${rel}`);
    assert.equal(r.status, 200, rel);
    assert.equal(r.headers.get('content-type'), type, rel);
    assert.deepEqual(Buffer.from(await r.arrayBuffer()), Buffer.from(files[rel]), rel);
  }
  for (const rel of ['main.dart.js', 'flutter_service_worker.js']) {
    assert.equal((await fetch(`${app.base}/tv/${rel}`)).headers.get('cache-control'), 'no-cache', rel);
  }
});

test('ETag revalidation answers 304', async () => {
  const r = await fetch(`${app.base}/tv/main.dart.js`);
  const etag = r.headers.get('etag');
  assert.ok(etag);
  const again = await fetch(`${app.base}/tv/main.dart.js`, { headers: { 'if-none-match': etag } });
  assert.equal(again.status, 304);
});

test('traversal, dot-files, directories and missing files are refused', async () => {
  const paths = [
    '/tv/../.env', '/tv/..%2f.env', '/tv/%2e%2e/.env', '/tv/%2e%2e%2f.env', '/tv/..%5c.env', '/tv/assets/..%2f..%2f.env',
    '/tv/.hidden', '/tv/%2ehidden', '/tv/assets', '/tv/assets/', '/tv/nope.js',
    '/tv/C:%5cWindows%5cwin.ini', '/tv/index.html%00.png',
  ];
  for (const p of paths) {
    const r = await rawGet(app.port, p);
    assert.equal(r.status, 404, p);
    assert.ok(!r.body.includes(SECRET), p);
    assert.ok(!r.body.includes('assets'), `${p} must not list a directory`);
  }
  assert.equal((await fetch(`${app.base}/tv/index.html`, { method: 'POST' })).status, 404);
});

test('no build folder: /tv/ is a short 404 text', async () => {
  const r = await fetch(`${missing.base}/tv/`);
  assert.equal(r.status, 404);
  assert.equal(r.headers.get('content-type'), 'text/plain; charset=utf-8');
  assert.match(await r.text(), /not built/);
});
