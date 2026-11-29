import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { startApp } from './helpers.mjs';
import { MANIFEST_CACHE, IMMUTABLE_CACHE, IMAGE_CACHE } from '../src/library.mjs';

const dir = mkdtempSync(path.join(tmpdir(), 'chikuu-library-'));
const manifest = JSON.stringify({ format: 1, topics: [{ id: 'vocab-fruits', title: { te: 'పండ్లు' } }] });
const pack = '{"id":"vocab-fruits"}\n';
const packName = `vocab-fruits-${createHash('sha256').update(pack).digest('hex').slice(0, 12)}.json`;
let app;

before(async () => {
  mkdirSync(path.join(dir, 'packs'));
  mkdirSync(path.join(dir, 'images', 'graphic'), { recursive: true });
  writeFileSync(path.join(dir, 'manifest.json'), manifest);
  writeFileSync(path.join(dir, 'packs', packName), pack);
  writeFileSync(path.join(dir, 'images', 'graphic', 'apple.webp'), Buffer.from('RIFFxxxxWEBP'));
  writeFileSync(path.join(dir, 'secret.txt'), 'no');
  app = await startApp({ overrides: { libraryDir: dir } });
});
after(async () => {
  await app.close();
  rmSync(dir, { recursive: true, force: true });
});

test('manifest: no token needed, JSON, short cache, ETag and 304', async () => {
  const r = await fetch(`${app.base}/library/manifest.json`);
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('content-type'), 'application/json; charset=utf-8');
  assert.equal(r.headers.get('cache-control'), MANIFEST_CACHE);
  assert.equal((await r.json()).topics[0].title.te, 'పండ్లు');
  const etag = r.headers.get('etag');
  assert.equal(etag, `"${createHash('sha256').update(manifest).digest('hex')}"`);
  const again = await fetch(`${app.base}/library/manifest.json`, { headers: { 'if-none-match': etag } });
  assert.equal(again.status, 304);
  assert.equal(await again.text(), '');
});

test('hashed pack is immutable; picture revalidates daily; HEAD has no body', async () => {
  const p = await fetch(`${app.base}/library/packs/${packName}`);
  assert.equal(p.status, 200);
  assert.equal(p.headers.get('cache-control'), IMMUTABLE_CACHE);
  assert.equal(await p.text(), pack);
  const img = await fetch(`${app.base}/library/images/graphic/apple.webp`);
  assert.equal(img.headers.get('content-type'), 'image/webp');
  assert.equal(img.headers.get('cache-control'), IMAGE_CACHE);
  const h = await fetch(`${app.base}/library/manifest.json`, { method: 'HEAD' });
  assert.equal(h.status, 200);
  assert.equal(h.headers.get('content-length'), String(Buffer.byteLength(manifest)));
  assert.equal(await h.text(), '');
});

test('missing files, unknown types and paths outside the folder are 404', async () => {
  for (const p of ['images/real/apple.webp', 'secret.txt', '..%2Fpackage.json', 'packs/..%5C..%5Cx.json', '']) {
    const r = await fetch(`${app.base}/library/${p}`);
    assert.equal(r.status, 404, p);
    assert.equal((await r.json()).error.code, 'not_found');
  }
  // encoded dots: whether the client folds them or not, nothing outside the folder is served
  assert.notEqual((await fetch(`${app.base}/library/%2e%2e/%2e%2e/server/package.json`)).status, 200);
  assert.equal((await fetch(`${app.base}/library/manifest.json`, { method: 'POST' })).status, 404); // read-only
});
