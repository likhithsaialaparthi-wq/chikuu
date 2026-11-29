// Dev-only static files for Chikuu Lab (server/lab) and the read-only repo folders it uses (puppet, art, content).
// Served only when dev routes are on, and only to clients on this laptop (loopback). No token needed for these
// GETs; /lab/config.js hands the page the dev token, so it has extra guards against other web pages and DNS
// rebinding (Host must be a loopback name, Sec-Fetch-Site must not be cross-site).
import { readFile, stat } from 'node:fs/promises';
import path from 'node:path';
import { HttpError } from './http.mjs';

export const CONTENT_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.wav': 'audio/wav',
  '.glb': 'model/gltf-binary',
};

const LOOPBACK = new Set(['127.0.0.1', '::1', '::ffff:127.0.0.1']);

export function isLoopbackAddress(addr) {
  return LOOPBACK.has(String(addr || ''));
}

/** Host header is localhost / 127.0.0.1 / [::1], with or without a port (stops DNS-rebinding pages). */
export function isLoopbackHost(host) {
  const m = /^(\[::1\]|localhost|127\.0\.0\.1)(:\d{1,5})?$/i.exec(String(host || ''));
  return Boolean(m);
}

/** URL prefix → folder. serverDir is the server/ folder; the repo root is its parent. */
export function staticRoots(serverDir) {
  const repo = path.resolve(serverDir, '..');
  return [
    { prefix: '/lab/', dir: path.join(serverDir, 'lab') },
    { prefix: '/puppet/', dir: path.join(repo, 'puppet') },
    { prefix: '/art/', dir: path.join(repo, 'art') },
    { prefix: '/content/', dir: path.join(repo, 'content') },
  ];
}

export function isStaticPath(pathname) {
  return pathname === '/lab' || /^\/(lab|puppet|art|content)\//.test(pathname);
}

/**
 * Joins a still URL-encoded relative path onto dir (absolute), or returns null when it is unsafe: traversal (also
 * encoded), empty segments, dot-files, drive letters / stream names (":"), NUL.
 */
export function safeJoin(dir, encodedRel) {
  let rel;
  try {
    rel = decodeURIComponent(encodedRel);
  } catch {
    return null;
  }
  const parts = rel.split(/[\\/]+/);
  if (rel.includes('\0') || parts.some((s) => s === '' || s.startsWith('.') || s.includes(':'))) return null;
  const file = path.resolve(dir, ...parts);
  return file.startsWith(dir + path.sep) ? file : null;
}

/**
 * Resolves a URL path to a file inside one of the roots, or throws 404. Rejects traversal (also encoded),
 * dot-files, drive letters / stream names (":") and unknown file types.
 */
export function resolveStatic(pathname, roots) {
  const notFound = () => new HttpError(404, 'not_found', 'No such file');
  const p = pathname === '/lab' || pathname === '/lab/' ? '/lab/index.html' : pathname;
  const root = roots.find((r) => p.startsWith(r.prefix));
  if (!root) throw notFound();
  const file = safeJoin(root.dir, p.slice(root.prefix.length));
  if (!file) throw notFound();
  const type = CONTENT_TYPES[path.extname(file).toLowerCase()];
  if (!type) throw notFound();
  return { file, type };
}

export async function serveStatic(req, res, url, { config, roots }) {
  if (!isLoopbackAddress(req.socket?.remoteAddress)) {
    throw new HttpError(403, 'forbidden', 'Chikuu Lab is only served to this laptop');
  }
  if (url.pathname === '/lab/config.js') {
    const site = req.headers['sec-fetch-site'];
    if (!isLoopbackHost(req.headers.host) || (site && site !== 'same-origin' && site !== 'none')) {
      throw new HttpError(403, 'forbidden', 'config.js is only for the lab page itself');
    }
    const body = Buffer.from(`window.CHIKUU_LAB = ${JSON.stringify({ token: config.devToken })};\n`, 'utf8');
    res.writeHead(200, {
      'content-type': CONTENT_TYPES['.js'],
      'content-length': body.length,
      'cache-control': 'no-store',
    });
    res.end(body);
    return;
  }
  const { file, type } = resolveStatic(url.pathname, roots);
  let body;
  try {
    if (!(await stat(file)).isFile()) throw new Error('not a file');
    body = await readFile(file);
  } catch {
    throw new HttpError(404, 'not_found', 'No such file');
  }
  res.writeHead(200, { 'content-type': type, 'content-length': body.length, 'cache-control': 'no-cache' });
  res.end(body);
}
