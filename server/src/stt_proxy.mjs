// stt-proxy (LLD §6.3, §12): one WebSocket per child turn.
//
// Phone → server
//   binary frame              raw PCM, 16-bit little-endian, 16 kHz, mono (~100 ms per frame)
//   {"type":"start"}          button down (hold-to-talk)
//   {"type":"finish"}         button up: end of speech, give me the final transcript now
//   {"type":"cancel"}         stop, no final needed
//   {"type":"ping"}
// Server → phone
//   {"type":"ready"}                              Sarvam session is open
//   {"type":"speech_start"} / {"type":"speech_end"}   (hands-free VAD only)
//   {"type":"partial","text","utterance"}
//   {"type":"final","text","utterance","latencyMs"}  latencyMs = finish → final, measured here
//   {"type":"error","kind","fatal","message"}     kind: noNetwork|auth|quota|rateLimit|server|aborted|badRequest
//   {"type":"session_end","audioSeconds"}
//   {"type":"pong"}
//
// Query: lang (te-IN|hi-IN|en-IN, required), mode (default codemix), endpointing (manual|vad, default manual),
//        keyterms (JSON array of hint words, max 50), silence_ms (vad only, default 1200).
// Auth: "Authorization: Bearer <token>" header, or (browsers) subprotocols ["chikuu", "bearer.<token>"]; the server
// selects "chikuu". Never in the URL.
import http from 'node:http';
import { randomUUID } from 'node:crypto';
import { WebSocketServer, WebSocket } from 'ws';
import { checkWsAuth, WS_PROTOCOL } from './auth.mjs';
import { HttpError } from './http.mjs';
import { LANGS, STT_MODES } from './config.mjs';
import { realtimeUrl, speechKindForStatus } from './sarvam.mjs';
import { log } from './log.mjs';

export function parseProxyParams(url) {
  const q = url.searchParams;
  const lang = q.get('lang') || '';
  if (!LANGS.includes(lang)) throw new HttpError(400, 'bad_request', `lang must be one of ${LANGS.join(', ')}`);
  const mode = q.get('mode') || 'codemix';
  if (!STT_MODES.includes(mode)) throw new HttpError(400, 'bad_request', `mode must be one of ${STT_MODES.join(', ')}`);
  const endpointing = q.get('endpointing') || 'manual';
  if (!['manual', 'vad'].includes(endpointing)) throw new HttpError(400, 'bad_request', 'endpointing must be manual or vad');
  let keyterms = [];
  if (q.get('keyterms')) {
    try {
      keyterms = JSON.parse(q.get('keyterms'));
    } catch {
      throw new HttpError(400, 'bad_request', 'keyterms must be a JSON array of words');
    }
    const ok = Array.isArray(keyterms) && keyterms.length <= 50
      && keyterms.every((k) => typeof k === 'string' && k.length > 0 && k.length <= 64);
    if (!ok) throw new HttpError(400, 'bad_request', 'keyterms: up to 50 words, each 1–64 characters');
  }
  const silenceMs = Number.parseInt(q.get('silence_ms') || '1200', 10);
  if (!(silenceMs >= 300 && silenceMs <= 5000)) throw new HttpError(400, 'bad_request', 'silence_ms must be 300–5000');
  return { lang, mode, endpointing, keyterms, silenceMs, streamType: 'fast' };
}

function rejectUpgrade(socket, err) {
  const status = err instanceof HttpError ? err.status : 500;
  const body = JSON.stringify({ error: { code: err.code || 'internal', message: err.message || 'error' } });
  socket.write(
    `HTTP/1.1 ${status} ${http.STATUS_CODES[status] || 'Error'}\r\n`
    + 'Content-Type: application/json\r\n'
    + `Content-Length: ${Buffer.byteLength(body)}\r\n`
    + 'Connection: close\r\n\r\n'
    + body,
  );
  socket.destroy();
}

// authorize: returns the caller id (default: the dev token); meter: daily talking minutes per install (talk.mjs).
export function attachSttProxy(server, { config, limiter, authorize = (req) => checkWsAuth(req, config), meter = null }) {
  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: 64 * 1024,
    // Only ever echo "chikuu": the default would echo the first offered protocol, which may be the bearer token.
    handleProtocols: (protocols) => (protocols.has(WS_PROTOCOL) ? WS_PROTOCOL : false),
  });
  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url, 'http://local');
    if (url.pathname !== '/stt-proxy') {
      rejectUpgrade(socket, new HttpError(404, 'not_found', 'No such WebSocket path'));
      return;
    }
    let params;
    let caller;
    try {
      caller = authorize(req);
      limiter.hit(caller);
      meter?.check(caller);
      params = parseProxyParams(url);
      if (!config.sarvamKey) throw new HttpError(501, 'not_configured', 'SARVAM_API_KEY is not set in .env');
    } catch (e) {
      rejectUpgrade(socket, e);
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => runTurn(ws, params, config, meter ? { meter, caller } : null));
  });
  return wss;
}

function runTurn(client, p, config, quota = null) {
  const id = randomUUID().slice(0, 8);
  const t0 = Date.now();
  const stats = { audioBytes: 0, partials: 0, finals: 0, firstPartialMs: null, finalLatencyMs: null };
  let closed = false;
  let started = false;
  let endSent = false;
  let sessionOpen = false;
  let finishAt = null;
  const pending = [];

  const upstream = new WebSocket(realtimeUrl(config, p), {
    headers: { 'API-SUBSCRIPTION-KEY': config.sarvamKey },
    handshakeTimeout: 5000,
  });

  const sendDown = (obj) => {
    if (client.readyState === WebSocket.OPEN) client.send(JSON.stringify(obj));
  };
  const sendUp = (obj) => {
    const s = JSON.stringify(obj);
    if (upstream.readyState === WebSocket.OPEN) upstream.send(s);
    else if (upstream.readyState === WebSocket.CONNECTING && pending.length < 300) pending.push(s);
  };
  const sendEnd = () => {
    if (endSent) return;
    endSent = true;
    sendUp({ event: 'end' });
  };
  const startSpeech = () => {
    if (p.endpointing === 'manual' && !started) {
      started = true;
      sendUp({ event: 'speech_start' });
    }
  };

  function shutdown(code, reason) {
    if (closed) return;
    closed = true;
    clearTimeout(lifetime);
    try {
      if (upstream.readyState === WebSocket.OPEN) {
        sendEnd();
        upstream.close(1000);
      } else {
        upstream.terminate();
      }
    } catch { /* ignore */ }
    try {
      if (client.readyState === WebSocket.OPEN) client.close(code, reason);
    } catch { /* ignore */ }
    log.info('stt_turn', {
      id, lang: p.lang, mode: p.mode, endpointing: p.endpointing, hints: p.keyterms.length,
      ms: Date.now() - t0, ...stats, reason,
    });
  }

  const lifetime = setTimeout(() => {
    sendDown({ type: 'error', kind: 'aborted', fatal: true, message: `Turn longer than ${config.maxTurnSec} s` });
    shutdown(1000, 'max_duration');
  }, config.maxTurnSec * 1000);

  upstream.on('open', () => {
    for (const s of pending) upstream.send(s);
    pending.length = 0;
  });

  upstream.on('unexpected-response', (_req, res) => {
    const kind = speechKindForStatus(res.statusCode);
    sendDown({ type: 'error', kind, fatal: true, message: `Sarvam refused the connection (${res.statusCode})` });
    shutdown(1011, 'upstream_refused');
  });

  upstream.on('error', () => {
    if (closed) return;
    sendDown({ type: 'error', kind: sessionOpen ? 'server' : 'noNetwork', fatal: true, message: 'Lost the connection to Sarvam' });
    shutdown(1011, 'upstream_error');
  });

  upstream.on('close', () => {
    if (!closed) shutdown(1000, 'upstream_closed');
  });

  upstream.on('message', (data) => {
    let m;
    try {
      m = JSON.parse(data.toString('utf8'));
    } catch {
      return;
    }
    switch (m.event) {
      case 'session.begin':
        sessionOpen = true;
        sendDown({ type: 'ready' });
        break;
      case 'vad.speech_start':
        sendDown({ type: 'speech_start' });
        break;
      case 'vad.speech_end':
        sendDown({ type: 'speech_end' });
        break;
      case 'transcript.partial':
        stats.partials += 1;
        if (stats.firstPartialMs === null) stats.firstPartialMs = Date.now() - t0;
        sendDown({ type: 'partial', text: m.text ?? '', utterance: m.utterance_idx ?? 0 });
        break;
      case 'transcript.final': {
        stats.finals += 1;
        const latencyMs = finishAt ? Date.now() - finishAt : null;
        if (latencyMs !== null && stats.finalLatencyMs === null) stats.finalLatencyMs = latencyMs;
        sendDown({ type: 'final', text: m.text ?? '', utterance: m.utterance_idx ?? 0, latencyMs });
        break;
      }
      case 'error':
        sendDown({
          type: 'error',
          kind: speechKindForStatus(m.status_code),
          fatal: Boolean(m.is_fatal),
          message: String(m.message ?? 'Sarvam reported an error').slice(0, 200),
        });
        if (m.is_fatal) shutdown(1011, 'upstream_fatal');
        break;
      case 'session.end':
        sendDown({ type: 'session_end', audioSeconds: m.audio_duration_s ?? null });
        shutdown(1000, 'session_end');
        break;
      default:
        break; // pong, config.updated
    }
  });

  client.on('message', (data, isBinary) => {
    if (closed) return;
    if (isBinary) {
      const buf = Buffer.isBuffer(data) ? data : Buffer.from(data);
      if (buf.length === 0 || buf.length % 2 !== 0) return; // PCM16 frames are always an even number of bytes
      stats.audioBytes += buf.length;
      if (quota && !quota.meter.add(quota.caller, buf.length)) {
        sendDown({ type: 'error', kind: 'quota', fatal: true, message: 'Talking time for today is used up' });
        shutdown(1000, 'daily_cap');
        return;
      }
      startSpeech();
      sendUp({ event: 'audio_input', audio: buf.toString('base64') });
      return;
    }
    let m;
    try {
      m = JSON.parse(data.toString('utf8'));
    } catch {
      sendDown({ type: 'error', kind: 'badRequest', fatal: false, message: 'Text frames must be JSON' });
      return;
    }
    switch (m?.type) {
      case 'start':
        startSpeech();
        break;
      case 'finish':
        if (finishAt === null) finishAt = Date.now();
        if (p.endpointing === 'manual') {
          startSpeech();
          sendUp({ event: 'speech_end' });
          sendUp({ event: 'flush' });
        } else {
          sendEnd();
        }
        break;
      case 'cancel':
        shutdown(1000, 'cancelled');
        break;
      case 'ping':
        sendDown({ type: 'pong' });
        break;
      default:
        sendDown({ type: 'error', kind: 'badRequest', fatal: false, message: 'Unknown message type' });
    }
  });

  client.on('close', () => shutdown(1000, 'client_closed'));
  client.on('error', () => shutdown(1011, 'client_error'));
}
