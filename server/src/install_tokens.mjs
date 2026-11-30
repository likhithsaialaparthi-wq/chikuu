// Live talk auth (talk.mjs): one token per phone install, and signatures on the lines the server said.
//
// Install token  = base64url(JSON {iid, exp}) "." base64url(HMAC-SHA256(CHIKUU_TALK_SECRET, "install." + payload))
//                  exp in Unix seconds, 30 days. Got from POST /talk/register with the shared app key.
// Reply signature = "<exp>." base64url(HMAC-SHA256(secret, lang|reply|exp)), exp = now + 10 min (Unix seconds).
//                  The exp is inside the sig so a friend turn in the history can be checked without a separate field.
// Revocation: install ids in CHIKUU_TALK_REVOKED (comma list) or in the file CHIKUU_TALK_REVOKED_FILE (one id per line,
// re-read when it changes).
import { createHmac, timingSafeEqual } from 'node:crypto';
import { readFileSync, statSync } from 'node:fs';
import { HttpError } from './http.mjs';
import { WS_PROTOCOL } from './auth.mjs';

export const TOKEN_DAYS = 30;
export const SIG_SECONDS = 10 * 60;
export const MIN_SECRET = 32;
export const INSTALL_ID = /^[A-Za-z0-9_-]{8,64}$/;

const b64u = (buf) => Buffer.from(buf).toString('base64url');
const mac = (secret, msg) => createHmac('sha256', secret).update(msg, 'utf8').digest();
const nowSec = (now) => Math.floor(now / 1000);

function sameMac(expected, givenB64) {
  const given = Buffer.from(String(givenB64), 'base64url');
  return given.length === expected.length && timingSafeEqual(given, expected);
}

/** Throws 501 unless the talk secret is set and long enough. */
export function requireSecret(config) {
  if (!config.talkSecret || config.talkSecret.length < MIN_SECRET) {
    throw new HttpError(501, 'not_configured', `CHIKUU_TALK_SECRET is not set (at least ${MIN_SECRET} characters)`);
  }
  return config.talkSecret;
}

export function issueInstallToken(secret, iid, now = Date.now()) {
  const exp = nowSec(now) + TOKEN_DAYS * 24 * 3600;
  const payload = b64u(JSON.stringify({ iid, exp }));
  return { token: `${payload}.${b64u(mac(secret, `install.${payload}`))}`, exp };
}

/** The install id of a valid, unexpired token, or null. */
export function readInstallToken(secret, token, now = Date.now()) {
  const m = /^([A-Za-z0-9_-]{1,200})\.([A-Za-z0-9_-]{43})$/.exec(String(token || ''));
  if (!m || !sameMac(mac(secret, `install.${m[1]}`), m[2])) return null;
  let p;
  try {
    p = JSON.parse(Buffer.from(m[1], 'base64url').toString('utf8'));
  } catch {
    return null;
  }
  if (!p || typeof p.iid !== 'string' || !INSTALL_ID.test(p.iid) || !Number.isInteger(p.exp)) return null;
  if (p.exp <= nowSec(now)) return null;
  return p.iid;
}

export function signReply(secret, lang, text, now = Date.now()) {
  const exp = nowSec(now) + SIG_SECONDS;
  return { sig: `${exp}.${b64u(mac(secret, `${lang}|${text}|${exp}`))}`, exp };
}

/**
 * True when sig is one this server made for exactly (lang, text). `exp` (when given) must match the one inside the sig.
 * graceSec lets an expired sig still count (history context); TTS passes 0.
 */
export function verifyReply(secret, { lang, text, sig, exp }, { graceSec = 0, now = Date.now() } = {}) {
  const m = /^(\d{1,12})\.([A-Za-z0-9_-]{43})$/.exec(String(sig ?? ''));
  if (!m) return false;
  const sigExp = Number(m[1]);
  if (exp !== undefined && exp !== sigExp) return false;
  if (sigExp + graceSec <= nowSec(now)) return false;
  return sameMac(mac(secret, `${lang}|${text}|${sigExp}`), m[2]);
}

const REVOCATION_RECHECK_MS = 30_000;

/** Revoked install ids: the env list plus the revocation file (its mtime is checked at most every 30 s; re-read when it changes). */
export class Revocations {
  constructor(config) {
    this.fixed = new Set(config.talkRevoked || []);
    this.file = config.talkRevokedFile || '';
    this.mtime = -1;
    this.checkedAt = -Infinity;
    this.fromFile = new Set();
  }

  has(iid, now = Date.now()) {
    if (this.fixed.has(iid)) return true;
    if (!this.file) return false;
    if (now - this.checkedAt < REVOCATION_RECHECK_MS) return this.fromFile.has(iid);
    this.checkedAt = now;
    try {
      const m = statSync(this.file).mtimeMs;
      if (m !== this.mtime) {
        this.fromFile = new Set(readFileSync(this.file, 'utf8').split(/[\s,]+/).filter(Boolean));
        this.mtime = m;
      }
    } catch {
      this.fromFile = new Set();
      this.mtime = -1;
    }
    return this.fromFile.has(iid);
  }
}

/** Fixed-window counter: at most `limit` hits per key per window. Best effort, in memory. */
export class WindowLimiter {
  constructor(limit, windowMs, maxKeys = 10_000) {
    this.limit = limit;
    this.windowMs = windowMs;
    this.maxKeys = maxKeys;
    this.windows = new Map();
  }

  hit(key, now = Date.now()) {
    const w = this.windows.get(key);
    if (!w || now - w.start >= this.windowMs) {
      this.windows.delete(key);   // re-inserted last, so Map order is oldest-started first
      if (this.windows.size >= this.maxKeys) this.evict(now);
      this.windows.set(key, { start: now, count: 1 });
      return true;
    }
    w.count += 1;
    return w.count <= this.limit;
  }

  /** Makes room: drops expired windows, then the oldest ones if still full. */
  evict(now) {
    for (const [k, w] of this.windows) if (now - w.start >= this.windowMs) this.windows.delete(k);
    for (const k of this.windows.keys()) {
      if (this.windows.size < this.maxKeys) break;
      this.windows.delete(k);
    }
  }
}

const IST_MS = 5.5 * 3600 * 1000;
const PCM_BYTES_PER_SEC = 16000 * 2;   // stt-proxy audio: 16 kHz, 16-bit, mono

/** Speech minutes per install per day (India date), counted from the audio bytes the stt-proxy forwards. */
export class DailyMeter {
  constructor(minutes) {
    this.capBytes = Math.max(0, minutes) * 60 * PCM_BYTES_PER_SEC;
    this.days = new Map();
    this.today = '';
  }

  entry(caller, now) {
    const day = new Date(now + IST_MS).toISOString().slice(0, 10);
    if (day !== this.today) {   // a new day: yesterday's counts are no longer needed
      this.today = day;
      for (const [k, v] of this.days) if (v.day !== day) this.days.delete(k);
    }
    let e = this.days.get(caller);
    if (!e || e.day !== day) {
      e = { day, bytes: 0 };
      this.days.set(caller, e);
    }
    return e;
  }

  /** Throws 429 when the caller has used today's minutes. Dev callers are not metered. */
  check(caller, now = Date.now()) {
    if (!caller.startsWith('install:')) return;
    if (this.entry(caller, now).bytes >= this.capBytes) {
      throw new HttpError(429, 'quota', 'Talking time for today is used up');
    }
  }

  /** Adds audio; false once the cap is passed. */
  add(caller, bytes, now = Date.now()) {
    if (!caller.startsWith('install:')) return true;
    const e = this.entry(caller, now);
    e.bytes += bytes;
    return e.bytes <= this.capBytes;
  }
}

/** "install:<iid>" for a valid install token that is not revoked; throws 401 otherwise. */
export function checkInstall(token, config, revocations) {
  const secret = requireSecret(config);
  const iid = readInstallToken(secret, token);
  if (!iid || revocations.has(iid)) throw new HttpError(401, 'auth', 'Install token is not valid');
  return `install:${iid}`;
}

export function bearerOf(req) {
  const m = /^Bearer\s+(\S+)$/i.exec(req.headers['authorization'] || '');
  if (!m) throw new HttpError(401, 'auth', 'Missing "Authorization: Bearer <token>" header');
  return m[1];
}

const BEARER_PROTOCOL = /^bearer\.(\S+)$/i;

/** The token a WebSocket upgrade carries (header, or subprotocols "chikuu, bearer.<token>"), or null. */
export function wsTokenOf(req) {
  const m = /^Bearer\s+(\S+)$/i.exec(req.headers['authorization'] || '');
  if (m) return m[1];
  const offered = String(req.headers['sec-websocket-protocol'] || '').split(',').map((s) => s.trim()).filter(Boolean);
  const bearer = offered.map((s) => BEARER_PROTOCOL.exec(s)).find(Boolean);
  return bearer && offered.includes(WS_PROTOCOL) ? bearer[1] : null;
}
