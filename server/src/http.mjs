// Small HTTP helpers. Every error leaves the server as {"error":{"code","message"}} (LLD §12).
import { log } from './log.mjs';

export class HttpError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export function sendJson(res, status, obj) {
  const body = Buffer.from(JSON.stringify(obj), 'utf8');
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'content-length': body.length });
  res.end(body);
}

export function sendError(res, err) {
  let e = err;
  if (!(e instanceof HttpError)) {
    log.error('internal_error', { message: String(err?.message ?? err).slice(0, 200) });
    e = new HttpError(500, 'internal', 'Something went wrong on the server');
  }
  if (res.headersSent) {
    res.destroy();
    return;
  }
  sendJson(res, e.status, { error: { code: e.code, message: e.message } });
}

export async function readBody(req, limitBytes) {
  const chunks = [];
  let total = 0;
  for await (const chunk of req) {
    total += chunk.length;
    if (total > limitBytes) throw new HttpError(413, 'bad_request', `Body is larger than ${limitBytes} bytes`);
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

export async function readJson(req, limitBytes = 64 * 1024) {
  const buf = await readBody(req, limitBytes);
  try {
    return JSON.parse(buf.toString('utf8'));
  } catch {
    throw new HttpError(400, 'bad_request', 'Body must be JSON');
  }
}

export function requireString(obj, field, { min = 1, max = 1000, oneOf } = {}) {
  const v = obj?.[field];
  if (typeof v !== 'string' || v.trim().length < min || v.length > max) {
    throw new HttpError(400, 'bad_request', `"${field}" must be text of ${min}–${max} characters`);
  }
  if (oneOf && !oneOf.includes(v)) {
    throw new HttpError(400, 'bad_request', `"${field}" must be one of: ${oneOf.join(', ')}`);
  }
  return v;
}
