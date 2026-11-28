// Local development auth: one shared bearer token from .env (CHIKUU_DEV_TOKEN).
// On Supabase (LLD §12) this becomes a check of the anonymous sign-in JWT; the header stays the same.
import { createHash, timingSafeEqual } from 'node:crypto';
import { HttpError } from './http.mjs';

const digest = (s) => createHash('sha256').update(String(s), 'utf8').digest();

/** Throws HttpError(401) unless the request has "Authorization: Bearer <dev token>". Returns a caller id. */
export function checkAuth(req, config) {
  const header = req.headers['authorization'] || '';
  const m = /^Bearer\s+(\S+)$/i.exec(header);
  if (!m) throw new HttpError(401, 'auth', 'Missing "Authorization: Bearer <token>" header');
  if (!config.devToken || !timingSafeEqual(digest(m[1]), digest(config.devToken))) {
    throw new HttpError(401, 'auth', 'Token is not valid');
  }
  return 'dev';
}

export const WS_PROTOCOL = 'chikuu';
const BEARER_PROTOCOL = /^bearer\.(\S+)$/i;

/**
 * Auth for WebSocket upgrades. Browsers can't set headers on a WebSocket, so besides the Authorization header
 * the token may come as a subprotocol "bearer.<token>" offered together with "chikuu" (the server then selects
 * "chikuu", never the bearer entry). Never from the URL.
 */
export function checkWsAuth(req, config) {
  if (req.headers['authorization']) return checkAuth(req, config);
  const offered = String(req.headers['sec-websocket-protocol'] || '').split(',').map((s) => s.trim()).filter(Boolean);
  const bearer = offered.map((s) => BEARER_PROTOCOL.exec(s)).find(Boolean);
  if (!bearer || !offered.includes(WS_PROTOCOL)) {
    throw new HttpError(401, 'auth', 'Missing token: send "Authorization: Bearer <token>" or subprotocols "chikuu, bearer.<token>"');
  }
  if (!config.devToken || !timingSafeEqual(digest(bearer[1]), digest(config.devToken))) {
    throw new HttpError(401, 'auth', 'Token is not valid');
  }
  return 'dev';
}

/** Best-effort, in-memory, per caller (LLD §12). */
export class RateLimiter {
  constructor(perMinute) {
    this.perMinute = perMinute;
    this.windows = new Map();
  }

  hit(callerId, now = Date.now()) {
    const w = this.windows.get(callerId);
    if (!w || now - w.start >= 60_000) {
      this.windows.set(callerId, { start: now, count: 1 });
      return;
    }
    w.count += 1;
    if (w.count > this.perMinute) {
      throw new HttpError(429, 'rate_limit', `More than ${this.perMinute} calls in a minute; slow down`);
    }
  }
}
