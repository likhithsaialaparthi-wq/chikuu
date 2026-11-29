// GET/HEAD /library/<path>: the static content library built by studio/library_build.py (content/LIBRARY-API.md).
// Plain files only, so the same folder can later sit on S3 behind a CDN with the same headers.
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { HttpError } from './http.mjs';

const TYPES = {
  '.json': 'application/json; charset=utf-8',
  '.webp': 'image/webp',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
};
export const MANIFEST_CACHE = 'public, max-age=60, must-revalidate';
export const IMMUTABLE_CACHE = 'public, max-age=31536000, immutable';
// Picture ids are stable but the art behind them can be replaced (placeholder -> final), so revalidate daily.
export const IMAGE_CACHE = 'public, max-age=86400';
// Pack names carry the first 12 hex digits of their sha256, so their bytes never change.
const HASHED = /^packs\/[a-z0-9-]+-[0-9a-f]{12}\.json$/;

export async function serveLibrary(req, res, url, dir) {
  const rel = decodeURIComponent(url.pathname.slice('/library/'.length));
  const type = TYPES[path.extname(rel).toLowerCase()];
  const full = path.resolve(dir, rel);
  if (!type || !rel || rel.includes('\\') || !full.startsWith(path.resolve(dir) + path.sep)) {
    throw new HttpError(404, 'not_found', 'No such library file');
  }
  let body;
  try {
    body = await readFile(full);
  } catch {
    throw new HttpError(404, 'not_found', 'No such library file');
  }
  const etag = `"${createHash('sha256').update(body).digest('hex')}"`;
  const headers = {
    'content-type': type,
    etag,
    'cache-control': HASHED.test(rel) ? IMMUTABLE_CACHE : rel.startsWith('images/') ? IMAGE_CACHE : MANIFEST_CACHE,
    'access-control-allow-origin': '*',
  };
  const inm = req.headers['if-none-match'];
  if (inm && inm.split(',').map((s) => s.trim().replace(/^W\//, '')).includes(etag)) {
    res.writeHead(304, headers);
    return res.end();
  }
  res.writeHead(200, { ...headers, 'content-length': body.length });
  res.end(req.method === 'HEAD' ? undefined : body);
}
