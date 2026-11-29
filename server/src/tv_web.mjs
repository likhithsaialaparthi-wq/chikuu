// GET/HEAD /tv/<path>: the TV app's Flutter web build (apps/tv/build/web, or TV_WEB_DIR), opened in the TV browser.
// Public like /library/. Plain files only: no directory listing, no dot-files, nothing outside the folder.
// Everything is "no-cache" with an ETag: Flutter file names carry no content hash, so a long cache would mix two
// builds after a deploy; a revalidation is one small 304.
import { stat, readFile } from 'node:fs/promises';
import path from 'node:path';
import { HttpError } from './http.mjs';
import { CONTENT_TYPES, safeJoin } from './static.mjs';

const TYPES = {
  ...CONTENT_TYPES,
  '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff2': 'font/woff2',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.mp3': 'audio/mpeg',
  '.txt': 'text/plain; charset=utf-8',
};
// Flutter also ships AssetManifest.bin, shaders/*.frag and NOTICES (no extension).
const OTHER = 'application/octet-stream';

export const isTvPath = (pathname) => pathname === '/tv' || pathname.startsWith('/tv/');

export async function serveTvWeb(req, res, url, dir) {
  const root = path.resolve(dir);
  if (!(await stat(root).catch(() => null))?.isDirectory()) {
    const body = Buffer.from('The TV web app is not built on this server.\n', 'utf8');
    res.writeHead(404, { 'content-type': 'text/plain; charset=utf-8', 'content-length': body.length });
    res.end(req.method === 'HEAD' ? undefined : body);
    return;
  }
  const rel = url.pathname === '/tv' || url.pathname === '/tv/' ? 'index.html' : url.pathname.slice('/tv/'.length);
  const file = safeJoin(root, rel);
  const info = file && (await stat(file).catch(() => null));
  if (!info?.isFile()) throw new HttpError(404, 'not_found', 'No such file');
  const etag = `"${info.size.toString(16)}-${Math.floor(info.mtimeMs).toString(16)}"`;
  const headers = {
    'content-type': TYPES[path.extname(file).toLowerCase()] || OTHER,
    'cache-control': 'no-cache',
    'x-content-type-options': 'nosniff',
    etag,
  };
  const inm = req.headers['if-none-match'];
  if (inm && inm.split(',').map((s) => s.trim().replace(/^W\//, '')).includes(etag)) {
    res.writeHead(304, headers);
    res.end();
    return;
  }
  const body = req.method === 'HEAD' ? null : await readFile(file);
  res.writeHead(200, { ...headers, 'content-length': body ? body.length : info.size });
  res.end(body ?? undefined);
}
