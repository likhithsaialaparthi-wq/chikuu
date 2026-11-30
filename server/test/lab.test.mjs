// Chikuu Lab (dev only): static files for loopback clients, /lab/config.js guards, WebSocket subprotocol auth.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { WebSocket } from 'ws';
import { startFakeSarvam, startApp, TOKEN } from './helpers.mjs';
import { createApp } from '../src/app.mjs';
import { loadConfig } from '../src/config.mjs';
import { isLoopbackAddress, isLoopbackHost, resolveStatic, staticRoots } from '../src/static.mjs';

const serverDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
let fake;
let app;

before(async () => {
  fake = await startFakeSarvam();
  app = await startApp({ fake });
});
after(async () => {
  await app.close();
  await fake.close();
});

/** Raw GET: node's http client sends the path exactly as written (fetch would normalise ".."). */
function rawGet(port, pathname, headers = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: pathname, headers }, (res) => {
      const chunks = [];
      res.on('data', (c) => chunks.push(c));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString('utf8') }));
    });
    req.on('error', reject);
    req.end();
  });
}

/** Calls the app's request handler with a fake request from another machine (remote address not loopback). */
async function remoteGet(pathname, { overrides = {} } = {}) {
  // Dev routes on (they are off by default), as for a lab served from this laptop.
  const config = { ...loadConfig({}), host: '127.0.0.1', devRoutes: true, devToken: TOKEN, ...overrides };
  const server = createApp({ config });
  const handler = server.listeners('request')[0];
  const res = {
    statusCode: 0, headersSent: false, body: '',
    writeHead(status) { this.statusCode = status; this.headersSent = true; },
    end(b) { this.body = b ? b.toString('utf8') : ''; },
    destroy() {},
  };
  await handler({ method: 'GET', url: pathname, headers: { host: '192.168.1.35:8787' }, socket: { remoteAddress: '192.168.1.50' } }, res);
  return res;
}

test('lab: serves the page, the puppet engine and Surya art with the right content types', async () => {
  for (const [p, type] of [['/lab', 'text/html'], ['/lab/', 'text/html'], ['/lab/lab.js', 'text/javascript'],
    ['/lab/lab.css', 'text/css'], ['/puppet/puppet.js', 'text/javascript'], ['/art/surya/master.png', 'image/png'],
    ['/content/words.json', 'application/json']]) {
    const r = await rawGet(app.port, p);
    assert.equal(r.status, 200, p);
    assert.ok(r.headers['content-type'].startsWith(type), `${p}: ${r.headers['content-type']}`);
  }
  const page = await rawGet(app.port, '/lab/');
  assert.match(page.body, /Chikuu Lab/);
  assert.match(page.body, /<button data-mode="D">D · Chat with Surya<\/button>/);
  assert.match(page.body, /data-panel="D"[\s\S]*id="chatTyped"[\s\S]*id="chatSend"[\s\S]*id="newChat"/);
});

test('lab: path traversal (plain, encoded, backslash, drive letter) and dot-files are refused', async () => {
  for (const p of ['/art/../.env', '/art/../server/.env', '/art/..%2f..%2fserver%2f.env', '/content/..%5c..%5cserver%5c.env',
    '/puppet/%2e%2e/server/.env', '/lab/..%2fsrc%2fconfig.mjs', '/art/C:%2fWindows%2fwin.ini', '/lab/.env',
    '/content/nope.txt', '/art/surya']) {
    const r = await rawGet(app.port, p);
    assert.ok(r.status === 404 || r.status === 403, `${p} → ${r.status}`);
    assert.doesNotMatch(r.body, /SARVAM|CHIKUU_DEV_TOKEN|ANTHROPIC/, p);
  }
  const roots = staticRoots(serverDir);
  assert.throws(() => resolveStatic('/art/..%2f..%2fserver%2f.env', roots), /No such file/);
  assert.throws(() => resolveStatic('/content/a%00.json', roots), /No such file/);
  assert.equal(resolveStatic('/lab', roots).file, path.join(serverDir, 'lab', 'index.html'));
});

test('lab: loopback guard', () => {
  for (const a of ['127.0.0.1', '::1', '::ffff:127.0.0.1']) assert.ok(isLoopbackAddress(a), a);
  for (const a of ['192.168.1.50', '::ffff:192.168.1.50', '10.0.0.2', '', undefined]) assert.ok(!isLoopbackAddress(a), String(a));
  for (const h of ['localhost', 'localhost:8787', '127.0.0.1:8787', '[::1]:8787', 'LOCALHOST:1']) assert.ok(isLoopbackHost(h), h);
  for (const h of ['evil.example:8787', '192.168.1.35:8787', 'localhost.evil.example', '', undefined]) assert.ok(!isLoopbackHost(h), String(h));
});

test('lab: other machines get 403 for the page, the art and config.js', async () => {
  for (const p of ['/lab/', '/puppet/puppet.js', '/art/surya/master.png', '/lab/config.js']) {
    const r = await remoteGet(p);
    assert.equal(r.statusCode, 403, p);
    assert.ok(!r.body.includes(TOKEN), p);
  }
});

test('lab: config.js gives the page the token on loopback only, never to other sites', async () => {
  const ok = await rawGet(app.port, '/lab/config.js', { 'sec-fetch-site': 'same-origin' });
  assert.equal(ok.status, 200);
  assert.ok(ok.headers['content-type'].startsWith('text/javascript'));
  assert.equal(ok.headers['cache-control'], 'no-store');
  assert.equal(ok.body.trim(), `window.CHIKUU_LAB = {"token":"${TOKEN}"};`);
  // a <script src> on another site, and a DNS-rebinding host name
  for (const headers of [{ 'sec-fetch-site': 'cross-site' }, { 'sec-fetch-site': 'same-site' }, { host: 'evil.example:8787' }]) {
    const r = await rawGet(app.port, '/lab/config.js', headers);
    assert.equal(r.status, 403, JSON.stringify(headers));
    assert.ok(!r.body.includes(TOKEN));
  }
});

test('lab: nothing is served when dev routes are off', async () => {
  const prod = await startApp({ fake, overrides: { devRoutes: false } });
  try {
    for (const p of ['/lab/', '/lab/config.js', '/puppet/puppet.js', '/art/surya/master.png']) {
      const r = await rawGet(prod.port, p);
      assert.equal(r.status, 404, p);
      assert.ok(!r.body.includes(TOKEN));
    }
  } finally {
    await prod.close();
  }
});

/** Opens /stt-proxy with subprotocols (the browser way) and reports the handshake result. */
function openWithProtocols(url, protocols) {
  const ws = new WebSocket(url, protocols);
  return new Promise((resolve) => {
    const messages = [];
    ws.on('message', (d) => {
      messages.push(JSON.parse(d.toString('utf8')));
      if (messages.some((m) => m.type === 'ready')) resolve({ status: 101, protocol: ws.protocol, messages, ws });
    });
    ws.on('unexpected-response', (_q, res) => resolve({ status: res.statusCode, ws }));
    ws.on('error', () => resolve({ status: -1, ws }));
  });
}

test('stt-proxy: browser auth via subprotocols "chikuu, bearer.<token>" is accepted and only "chikuu" is echoed', async () => {
  const r = await openWithProtocols(`${app.ws}/stt-proxy?lang=te-IN`, ['chikuu', `bearer.${TOKEN}`]);
  assert.equal(r.status, 101);
  assert.equal(r.protocol, 'chikuu');
  r.ws.close();
  // order doesn't matter, and the bearer entry is still never echoed
  const r2 = await openWithProtocols(`${app.ws}/stt-proxy?lang=te-IN`, [`bearer.${TOKEN}`, 'chikuu']);
  assert.equal(r2.status, 101);
  assert.equal(r2.protocol, 'chikuu');
  r2.ws.close();
});

test('stt-proxy: wrong subprotocol token, bearer without "chikuu", or a token in the URL are refused (401)', async () => {
  const cases = [
    [`${app.ws}/stt-proxy?lang=te-IN`, ['chikuu', 'bearer.wrong-token']],
    [`${app.ws}/stt-proxy?lang=te-IN`, [`bearer.${TOKEN}`]],
    [`${app.ws}/stt-proxy?lang=te-IN`, ['chikuu']],
    [`${app.ws}/stt-proxy?lang=te-IN&token=${TOKEN}`, []],
    [`${app.ws}/stt-proxy?lang=te-IN&access_token=${TOKEN}`, ['chikuu']],
  ];
  for (const [url, protocols] of cases) {
    const r = await openWithProtocols(url, protocols);
    assert.equal(r.status, 401, `${url} ${JSON.stringify(protocols).replace(TOKEN, 'TOKEN')}`);
  }
});
