// / and /site/: the public web demo page, and /friends/<name>.html: the 3D friend pages (src/site.mjs).
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { startApp } from './helpers.mjs';

const root = mkdtempSync(path.join(tmpdir(), 'chikuu-site-'));
const site = path.join(root, 'site');
const friends = path.join(root, 'friends');
const SECRET = 'FAKE_SECRET_DO_NOT_SERVE';
let app;
let real;

before(async () => {
  mkdirSync(path.join(site, 'img'), { recursive: true });
  mkdirSync(friends, { recursive: true });
  writeFileSync(path.join(site, 'index.html'), '<!doctype html><title>Chikuu</title>');
  writeFileSync(path.join(site, 'app.js'), 'init();');
  writeFileSync(path.join(site, 'img', 'surya.webp'), Buffer.from('RIFF'));
  writeFileSync(path.join(site, '.env'), SECRET);
  writeFileSync(path.join(root, 'secret.html'), SECRET);
  writeFileSync(path.join(friends, 'surya.html'), '<!doctype html><title>Surya</title>');
  app = await startApp({ overrides: { siteDir: site, friendsDir: friends, devRoutes: false } });
  real = await startApp({ overrides: { devRoutes: false } });   // the real server/site and friends3d folders
});
after(async () => {
  await app.close();
  await real.close();
  rmSync(root, { recursive: true, force: true });
});

function rawGet(port, p) {
  return new Promise((resolve, reject) => {
    http.get({ host: '127.0.0.1', port, path: p }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, body: Buffer.concat(chunks).toString('utf8') }));
    }).on('error', reject);
  });
}

test('/ serves the demo page with no token, even with dev routes off', async () => {
  const r = await fetch(`${app.base}/`);
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('content-type'), 'text/html; charset=utf-8');
  assert.match(await r.text(), /<title>Chikuu<\/title>/);
  const js = await fetch(`${app.base}/site/app.js`);
  assert.equal(js.status, 200);
  assert.equal(js.headers.get('content-type'), 'text/javascript; charset=utf-8');
  const img = await fetch(`${app.base}/site/img/surya.webp`, { method: 'HEAD' });
  assert.equal(img.status, 200);
  assert.equal(await img.text(), '');
});

test('/friends/<name>.html serves only the known friend pages', async () => {
  const r = await fetch(`${app.base}/friends/surya.html`);
  assert.equal(r.status, 200);
  assert.match(await r.text(), /Surya/);
  assert.equal((await fetch(`${app.base}/friends/vennela.html`)).status, 404);   // not in the fixture folder
  assert.equal((await fetch(`${app.base}/friends/secret.html`)).status, 404);
});

test('no dot-files, no traversal, no unknown file types', async () => {
  for (const p of ['/site/.env', '/site/../secret.html', '/site/%2e%2e/secret.html', '/site/..%2fsecret.html',
    '/site/', '/site/img', '/friends/../secret.html']) {
    const r = await rawGet(app.port, p);
    assert.equal(r.status, 404, p);
    assert.ok(!r.body.includes(SECRET), p);
  }
});

test('the real page, its script and the 3D friends are in the repo', async () => {
  const page = await (await fetch(`${real.base}/`)).text();
  assert.match(page, /\/site\/app\.js/);
  for (const p of ['/site/app.js', '/site/style.css', '/site/img/surya.webp', '/site/img/vennela.webp',
    '/friends/surya.html', '/friends/vennela.html', '/friends/surya/000.webp', '/friends/vennela/000.webp']) {
    assert.equal((await fetch(`${real.base}${p}`, { method: 'HEAD' })).status, 200, p);
  }
});

test('/friends/<name>/<nnn>.webp: a friend page loads its picture frames, and nothing else in that folder', async () => {
  mkdirSync(path.join(friends, 'surya'), { recursive: true });
  writeFileSync(path.join(friends, 'surya', '007.webp'), Buffer.from('RIFF'));
  writeFileSync(path.join(friends, 'surya', 'notes.txt'), SECRET);
  const r = await fetch(`${app.base}/friends/surya/007.webp`);
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('content-type'), 'image/webp');
  for (const p of ['/friends/surya/notes.txt', '/friends/surya/7.webp', '/friends/secret/000.webp', '/friends/surya/../secret.html']) {
    const x = await rawGet(app.port, p);
    assert.equal(x.status, 404, p);
    assert.ok(!x.body.includes(SECRET), p);
  }
});
