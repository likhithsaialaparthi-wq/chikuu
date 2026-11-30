// GET/HEAD / and /site/<file>: the public web demo page (server/site), and /friends/<name>.html: the 3D friend pages
// (apps/tv/assets/friends3d, or FRIENDS_DIR). Public like /library/: plain files, no child data, no keys.
import { readFile, stat } from 'node:fs/promises';
import path from 'node:path';
import { HttpError } from './http.mjs';
import { CONTENT_TYPES, safeJoin } from './static.mjs';

const TYPES = { ...CONTENT_TYPES, '.svg': 'image/svg+xml', '.ico': 'image/x-icon' };
// A friend page plays picture frames from its own folder (e.g. /friends/surya/000.webp).
const FRIEND = /^\/friends\/(surya|vennela|akka)(\.html|\/\d{3}\.webp)$/;

export const isSitePath = (pathname) => pathname === '/' || pathname.startsWith('/site/') || FRIEND.test(pathname);

/** Maps a URL path to { dir, rel } or null. */
function locate(pathname, { siteDir, friendsDir }) {
  if (pathname === '/') return { dir: siteDir, rel: 'index.html' };
  if (pathname.startsWith('/site/')) return { dir: siteDir, rel: pathname.slice('/site/'.length) };
  const m = FRIEND.exec(pathname);
  return m ? { dir: friendsDir, rel: m[1] + m[2] } : null;
}

export async function serveSite(req, res, url, dirs) {
  const where = locate(url.pathname, dirs);
  const file = where && safeJoin(path.resolve(where.dir), where.rel);
  const type = file && TYPES[path.extname(file).toLowerCase()];
  const info = type && (await stat(file).catch(() => null));
  if (!info?.isFile()) throw new HttpError(404, 'not_found', 'No such file');
  const body = req.method === 'HEAD' ? null : await readFile(file);
  res.writeHead(200, {
    'content-type': type,
    'content-length': body ? body.length : info.size,
    'cache-control': 'no-cache',
    'x-content-type-options': 'nosniff',
  });
  res.end(body ?? undefined);
}
