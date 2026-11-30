// Test helpers: a fake Sarvam (HTTP + realtime WebSocket) and our app wired to it. No network, no keys.
import http from 'node:http';
import { WebSocketServer, WebSocket } from 'ws';
import { createApp } from '../src/app.mjs';
import { loadConfig } from '../src/config.mjs';

process.env.CHIKUU_LOG = 'silent';
export const TOKEN = 'test-token';
export const auth = { authorization: `Bearer ${TOKEN}` };

const listen = (server) => new Promise((r) => server.listen(0, '127.0.0.1', () => r(server.address().port)));
const closeServer = (server) => new Promise((r) => { server.closeAllConnections?.(); server.close(() => r()); });

// A tiny valid WAV (16 kHz mono 16-bit, 4 samples).
export function tinyWav() {
  const data = Buffer.alloc(8);
  const h = Buffer.alloc(44);
  h.write('RIFF', 0); h.writeUInt32LE(36 + data.length, 4); h.write('WAVE', 8); h.write('fmt ', 12);
  h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(1, 22); h.writeUInt32LE(16000, 24);
  h.writeUInt32LE(32000, 28); h.writeUInt16LE(2, 32); h.writeUInt16LE(16, 34); h.write('data', 36); h.writeUInt32LE(data.length, 40);
  return Buffer.concat([h, data]);
}

export async function startFakeSarvam() {
  const state = { http: [], ws: { url: null, headers: null, messages: [] }, ttsStatus: 200 };
  const server = http.createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    const body = Buffer.concat(chunks);
    state.http.push({ path: req.url, headers: req.headers, body });
    const reply = (status, obj) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(obj)); };
    if (req.headers['api-subscription-key'] !== 'test-key') return reply(403, { error: 'bad key' });
    if (req.url === '/text-to-speech') {
      const j = JSON.parse(body.toString('utf8'));
      if (j.text === 'QUOTA') return reply(402, { error: 'no credit' });
      const b64 = tinyWav().toString('base64');
      return reply(200, { request_id: 'r', audios: [b64.slice(0, 20), b64.slice(20)] });
    }
    if (req.url === '/speech-to-text') return reply(200, { request_id: 'r', transcript: 'ఏనుగు', language_code: 'te-IN' });
    if (req.url === '/transliterate') return reply(200, { request_id: 'r', transliterated_text: 'enugu' });
    if (req.url === '/translate') {
      const j = JSON.parse(body.toString('utf8'));
      if (j.input === 'QUOTA') return reply(402, { error: 'no credit' });
      return reply(200, { request_id: 'r', translated_text: `[${j.target_language_code}] ${j.input}`, source_language_code: j.source_language_code });
    }
    return reply(404, {});
  });
  const wss = new WebSocketServer({
    server,
    path: '/speech-to-text-realtime/ws',
    verifyClient: (info, cb) => {
      state.ws.url = info.req.url;
      state.ws.headers = info.req.headers;
      if (info.req.headers['api-subscription-key'] !== 'test-key') cb(false, 401, 'Unauthorized');
      else cb(true);
    },
  });
  wss.on('connection', (ws) => {
    ws.send(JSON.stringify({ event: 'session.begin', request_id: 'r1', config: {} }));
    ws.on('message', (d) => {
      const m = JSON.parse(d.toString('utf8'));
      state.ws.messages.push(m);
      if (m.event === 'audio_input') ws.send(JSON.stringify({ event: 'transcript.partial', utterance_idx: 0, text: 'ఏను' }));
      if (m.event === 'flush') ws.send(JSON.stringify({ event: 'transcript.final', utterance_idx: 0, text: 'ఏనుగు' }));
      if (m.event === 'end') {
        ws.send(JSON.stringify({ event: 'session.end', request_id: 'r1', audio_duration_s: 0.1 }));
        ws.close();
      }
    });
  });
  const port = await listen(server);
  return {
    state,
    port,
    close: async () => { for (const c of wss.clients) c.terminate(); wss.close(); await closeServer(server); },
  };
}

export async function startApp({ fake, anthropic = null, overrides = {} }) {
  const config = {
    ...loadConfig({}),
    // Tests listen on 127.0.0.1 and use the dev routes unless a test turns them off.
    host: '127.0.0.1',
    devRoutes: true,
    devToken: TOKEN,
    sarvamKey: 'test-key',
    sarvamBase: `http://127.0.0.1:${fake?.port ?? 1}`,
    sarvamWsUrl: `ws://127.0.0.1:${fake?.port ?? 1}/speech-to-text-realtime/ws`,
    ...overrides,
  };
  const server = createApp({ config, anthropic });
  const port = await listen(server);
  return { port, base: `http://127.0.0.1:${port}`, ws: `ws://127.0.0.1:${port}`, close: () => closeServer(server) };
}

/** Opens a proxy socket and collects messages; resolves when `until(msg)` is true or the socket closes. */
export function openProxy(url, headers = auth) {
  const ws = new WebSocket(url, { headers });
  const messages = [];
  const waiters = [];
  ws.on('message', (d) => {
    const m = JSON.parse(d.toString('utf8'));
    messages.push(m);
    for (const w of [...waiters]) if (w.pred(m)) { waiters.splice(waiters.indexOf(w), 1); w.resolve(m); }
  });
  const waitFor = (pred, ms = 3000) => new Promise((resolve, reject) => {
    const hit = messages.find(pred);
    if (hit) return resolve(hit);
    const w = { pred, resolve };
    waiters.push(w);
    setTimeout(() => reject(new Error(`timed out; got ${JSON.stringify(messages)}`)), ms);
  });
  const status = new Promise((resolve) => {
    ws.on('open', () => resolve(101));
    ws.on('unexpected-response', (_q, res) => resolve(res.statusCode));
    ws.on('error', () => resolve(-1));
  });
  return { ws, messages, waitFor, status };
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
