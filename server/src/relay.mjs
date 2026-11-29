// Phone <-> TV relay, protocol v1. The TV app runs in the Samsung TV browser and cannot listen for sockets, so both
// sides dial in here and the server pipes Chikuu packets between them. No token: a phone gets in with the TV's code.
//
//   TV     GET /relay?role=tv&id=<tvId>          tvId: 8-32 chars [A-Za-z0-9_-]
//          <- {"relay":"code","code":"1234"}      4 digits, unique among connected TVs, kept while this socket lives
//   Phone  GET /relay?role=phone&code=<4 digits>  first time
//          GET /relay?role=phone&id=<tvId>        reconnect to a known TV
//          <- {"relay":"joined","id","code"}      and the TV gets {"relay":"phone-joined"}
//          <- {"relay":"error","reason"}          no-tv (close 4404) | bad-request (4400) | slow-down (4429)
//
// Every other text frame (a Chikuu packet {"v":1,"t","id","body"}) is piped verbatim to the other side and never
// parsed. Frames sent before the other side exists are dropped. Binary frames close with 1003, frames over 16 KB
// with 1009. One phone per TV: a new phone gets the TV, the old one gets {"relay":"replaced"} and close 4409. A new
// TV socket with the same id does the same to the old TV socket and keeps its code; that TV's phone gets tv-left.
// Phone closes -> TV gets {"relay":"phone-left"}. TV closes -> phone gets {"relay":"tv-left"}, then close 1000.
// Limits per client IP: 10 failed phone joins per 10 minutes, 20 TV connections per minute (then slow-down).
import { createHash, randomInt } from 'node:crypto';
import { WebSocketServer, WebSocket } from 'ws';
import { log } from './log.mjs';

export const MAX_FRAME = 16 * 1024;
export const CLOSE_REPLACED = 4409;
const CLOSE_FOR = { 'bad-request': 4400, 'no-tv': 4404, 'slow-down': 4429 };
const TV_ID = /^[A-Za-z0-9_-]{8,32}$/;
const CODE = /^\d{4}$/;

/** Counts events per key (client IP) over a sliding window. */
class Window {
  constructor(limit, ms, now) {
    Object.assign(this, { limit, ms, now, hits: new Map() });
  }

  recent(key) {
    const since = this.now() - this.ms;
    const list = (this.hits.get(key) || []).filter((t) => t > since);
    if (list.length) this.hits.set(key, list);
    else this.hits.delete(key);
    return list;
  }

  full(key) {
    return this.recent(key).length >= this.limit;
  }

  add(key) {
    const list = this.recent(key);
    list.push(this.now());
    this.hits.set(key, list);
  }

  sweep() {
    for (const key of [...this.hits.keys()]) this.recent(key);
  }
}

/** First x-forwarded-for hop (set by the reverse proxy), else the socket address. */
export function clientIp(req) {
  const fwd = req.headers['x-forwarded-for'];
  const first = typeof fwd === 'string' ? fwd.split(',')[0].trim() : '';
  return first || req.socket?.remoteAddress || '';
}

// Logs carry a short hash of the TV id, never the code or frame contents.
const tag = (id) => createHash('sha256').update(id).digest('hex').slice(0, 8);

const sendControl = (ws, obj) => {
  if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(obj));
};

const pipe = (to, data) => {
  if (to && to.readyState === WebSocket.OPEN) to.send(data, { binary: false });
};

export function createRelay({ pingMs = 20_000, now = Date.now } = {}) {
  const failedJoins = new Window(10, 10 * 60_000, now);
  const tvConnects = new Window(20, 60_000, now);
  const byId = new Map(); // tvId -> session { id, code, tv, phone }
  const byCode = new Map(); // code -> the same session
  const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_FRAME });

  function refuse(ws, role, reason) {
    log.info('relay', { ev: 'refused', role, reason });
    sendControl(ws, { relay: 'error', reason });
    ws.close(CLOSE_FOR[reason], reason);
  }

  function freeCode() {
    for (let i = 0; i < 50; i++) {
      const code = String(randomInt(10_000)).padStart(4, '0');
      if (!byCode.has(code)) return code;
    }
    for (let n = 0; n < 10_000; n++) {
      const code = String(n).padStart(4, '0');
      if (!byCode.has(code)) return code;
    }
    return null;
  }

  /** Removes a TV session; its phone gets tv-left and is closed. */
  function endSession(s) {
    byId.delete(s.id);
    byCode.delete(s.code);
    const phone = s.phone;
    s.phone = null;
    if (phone) {
      sendControl(phone, { relay: 'tv-left' });
      phone.close(1000, 'tv-left');
    }
  }

  function onTv(ws, ip, id) {
    if (tvConnects.full(ip)) return refuse(ws, 'tv', 'slow-down');
    tvConnects.add(ip);
    if (!TV_ID.test(id)) return refuse(ws, 'tv', 'bad-request');
    const old = byId.get(id);
    if (old) {
      endSession(old);
      sendControl(old.tv, { relay: 'replaced' });
      old.tv.close(CLOSE_REPLACED, 'replaced');
    }
    const code = old ? old.code : freeCode();
    if (!code) return refuse(ws, 'tv', 'slow-down');
    const s = { id, code, tv: ws, phone: null };
    byId.set(id, s);
    byCode.set(code, s);
    sendControl(ws, { relay: 'code', code });
    log.info('relay', { ev: 'connect', role: 'tv', tv: tag(id), replaced: Boolean(old) });

    ws.on('message', (data, isBinary) => {
      if (isBinary) return ws.close(1003, 'text frames only');
      if (byId.get(id) === s) pipe(s.phone, data);
    });
    ws.on('close', () => {
      if (byId.get(id) !== s) return; // already replaced by a newer TV socket
      endSession(s);
      log.info('relay', { ev: 'leave', role: 'tv', tv: tag(id) });
    });
  }

  function onPhone(ws, ip, q) {
    if (failedJoins.full(ip)) return refuse(ws, 'phone', 'slow-down');
    const code = q.get('code');
    const id = q.get('id');
    const valid = (code === null) !== (id === null) && (code === null || CODE.test(code)) && (id === null || TV_ID.test(id));
    const s = valid ? (code !== null ? byCode.get(code) : byId.get(id)) : null;
    if (!s) {
      failedJoins.add(ip);
      return refuse(ws, 'phone', valid ? 'no-tv' : 'bad-request');
    }
    const old = s.phone;
    s.phone = ws;
    if (old) {
      sendControl(old, { relay: 'replaced' });
      old.close(CLOSE_REPLACED, 'replaced');
    }
    sendControl(ws, { relay: 'joined', id: s.id, code: s.code });
    sendControl(s.tv, { relay: 'phone-joined' });
    log.info('relay', { ev: 'join', role: 'phone', tv: tag(s.id), by: code !== null ? 'code' : 'id', replaced: Boolean(old) });

    ws.on('message', (data, isBinary) => {
      if (isBinary) return ws.close(1003, 'text frames only');
      if (s.phone === ws) pipe(s.tv, data);
    });
    ws.on('close', () => {
      if (s.phone !== ws) return; // replaced, or the TV already left
      s.phone = null;
      sendControl(s.tv, { relay: 'phone-left' });
      log.info('relay', { ev: 'leave', role: 'phone', tv: tag(s.id) });
    });
  }

  // ws-level ping every pingMs; a socket that did not answer the previous ping is dropped.
  const timer = setInterval(() => {
    for (const ws of wss.clients) {
      if (!ws.isAlive) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      ws.ping();
    }
    failedJoins.sweep();
    tvConnects.sweep();
  }, pingMs);
  timer.unref();

  return {
    handleUpgrade(req, socket, head) {
      wss.handleUpgrade(req, socket, head, (ws) => {
        ws.isAlive = true;
        ws.on('pong', () => { ws.isAlive = true; });
        ws.on('error', () => {}); // oversize / bad frames: ws closes the socket itself (1009 / 1007)
        const q = new URL(req.url, 'http://local').searchParams;
        const ip = clientIp(req);
        const role = q.get('role');
        if (role === 'tv') onTv(ws, ip, q.get('id') ?? '');
        else if (role === 'phone') onPhone(ws, ip, q);
        else refuse(ws, 'unknown', 'bad-request');
      });
    },
    close() {
      clearInterval(timer);
      for (const ws of wss.clients) ws.terminate();
      wss.close();
    },
  };
}
