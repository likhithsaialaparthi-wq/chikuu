// Chikuu Lab: talk to Surya and watch every hop of the voice pipeline.
// mic → /stt-proxy (Sarvam realtime) → match (simplified, lab only) or /plan (Claude) → Surya's line → /dev/tts → puppet.
// Mode D: mic → /stt-proxy → /dev/translate (→ English) → /dev/chat (Claude as Surya) → /dev/translate (→ te/hi) → /dev/tts.
// The dev token comes from /lab/config.js (loopback only) and is never shown in the log.
import { isAscii, matchHeard, normalise } from '/lab/match.js';

const TOKEN = window.CHIKUU_LAB?.token || '';
const $ = (id) => document.getElementById(id);
const now = () => performance.now();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const state = {
  lang: 'te-IN', mode: 'A', words: [], categories: [], lines: {}, word: null,
  speaking: false, turn: null, turnNo: 0, history: [],
  chat: [], // mode D conversation: child turns in English, Surya's turns as Claude wrote them: [{role, content}]
};
const short = () => state.lang.slice(0, 2);

// ---------------------------------------------------------------- log
const logEl = $('log');
let turnT0 = null;

function stamp() {
  const d = new Date();
  return `${d.toLocaleTimeString('en-GB')}.${String(d.getMilliseconds()).padStart(3, '0')}`;
}

/** hop: mic|stt|translit|match|claude|tts|speak|info|error|turn. details: object shown collapsed. */
function log(hop, text, details) {
  const li = document.createElement('li');
  li.className = hop;
  const t = document.createElement('span');
  t.className = 't';
  t.textContent = stamp();
  li.appendChild(t);
  if (turnT0 !== null && hop !== 'turn') {
    const d = document.createElement('span');
    d.className = 'd';
    d.textContent = `+${Math.round(now() - turnT0)} ms`;
    li.appendChild(d);
  }
  const body = document.createElement('span');
  body.textContent = text;
  li.appendChild(body);
  if (details !== undefined) {
    const det = document.createElement('details');
    const sum = document.createElement('summary');
    sum.textContent = 'JSON';
    const pre = document.createElement('pre');
    pre.textContent = JSON.stringify(details, null, 2);
    det.append(sum, pre);
    li.appendChild(det);
  }
  logEl.appendChild(li);
  logEl.scrollTop = logEl.scrollHeight;
  return body;
}

function logBand(m, target, heard) {
  const body = log('match', `🧩 match: target '${target}' vs heard '${heard}' → `, m);
  const b = document.createElement('span');
  b.className = `band-${m.band}`;
  b.textContent = m.band.toUpperCase();
  body.appendChild(b);
  if (m.band !== 'empty' && m.key) {
    log('match', `   best span '${m.span}' (key ${m.spanKey}) vs key '${m.key}': d=${m.d}, L=${m.L}, allowed=${m.allowed}`
      + ` (high d=0 · medium d≤${m.allowed} · close d≤${m.allowed + 1}) · ${m.spans} spans checked`);
  }
}

function startTurn(title) {
  state.turnNo += 1;
  turnT0 = now();
  log('turn', `Turn ${state.turnNo} · ${title} · ${state.lang}`);
  return { no: state.turnNo, t0: turnT0, title };
}

// ---------------------------------------------------------------- backend calls
async function api(pathname, { json, body, headers = {}, raw = false } = {}) {
  const res = await fetch(pathname, {
    method: 'POST',
    headers: { authorization: `Bearer ${TOKEN}`, ...(json ? { 'content-type': 'application/json' } : {}), ...headers },
    body: json ? JSON.stringify(json) : body,
  });
  if (!res.ok) {
    let msg = `${res.status}`;
    try {
      const j = await res.json();
      msg = `${res.status} ${j.error?.code}: ${j.error?.message}`;
    } catch { /* not JSON */ }
    throw new Error(msg);
  }
  return raw ? res.arrayBuffer() : res.json();
}

function wavSeconds(buf) {
  const v = new DataView(buf);
  let off = 12;
  let rate = 16000;
  let ch = 1;
  let bits = 16;
  while (off + 8 <= v.byteLength) {
    const id = String.fromCharCode(v.getUint8(off), v.getUint8(off + 1), v.getUint8(off + 2), v.getUint8(off + 3));
    let size = v.getUint32(off + 4, true);
    if (id === 'fmt ') { ch = v.getUint16(off + 10, true); rate = v.getUint32(off + 12, true); bits = v.getUint16(off + 22, true); }
    if (id === 'data') {
      if (off + 8 + size > v.byteLength || size === 0) size = v.byteLength - off - 8;
      return size / (rate * ch * (bits / 8));
    }
    off += 8 + size + (size % 2);
  }
  return null;
}

// ---------------------------------------------------------------- puppet
const rigArt = '/art/surya/';
// Same rig as puppet/index.html (positions measured on the 1024×1024 master image).
const rig = {
  size: 1024,
  images: { master: rigArt + 'master.png', eyesclosed: rigArt + 'eyesclosed.png', cheer: rigArt + 'cheer.png' },
  wipe: [850, 850],
  eyes: [{ x: 443, y: 385, rx: 24, ry: 26 }, { x: 580, y: 386, rx: 26, ry: 28 }],
  cheeks: [{ x: 398, y: 442, r: 42 }, { x: 628, y: 442, r: 42 }],
  mouth: { x: 513, y: 461, w: 66, h: 30 },
  arms: {
    headCut: 560,
    feather: 2.5,
    polys: {
      L: [[352, 575], [400, 566], [420, 590], [412, 630], [392, 660], [368, 690], [362, 720], [355, 752], [325, 768], [296, 758], [287, 725], [298, 690], [322, 650], [336, 610]],
      R: [[672, 575], [624, 566], [604, 590], [612, 630], [632, 660], [656, 690], [662, 720], [669, 752], [699, 768], [728, 758], [737, 725], [726, 690], [702, 650], [688, 610]],
    },
    pivots: { L: [376, 595], R: [648, 595] },
  },
  earBand: { top: 36, bottom: 262 },
  feet: { x: 512, y: 952 },
  headTop: { x: 512, y: 240 },
  colors: { mouthInside: '#3b1410', tongue: '#e07b7b', lip: '#6b2c1c' },
};
const puppet = new ChikuuPuppet.Puppet($('view'), rig);
puppet.onevent = (type, data) => { if (type === 'emotion') $('status').textContent = `Surya: ${data}`; };

function emote(e) {
  try { puppet.setEmotion(e); } catch { /* unknown emotion */ }
}

function showKid(text) {
  $('kid').textContent = `🧒 ${text || '…'}`;
  $('kid').classList.add('show');
}

/** Surya says a line: Sarvam TTS → audio → puppet lip-sync. The mic is closed (button disabled) meanwhile. */
async function surya(text, { emotion, react, turn } = {}) {
  state.speaking = true;
  refreshTalk();
  try {
    const req = { text, lang: state.lang };
    log('tts', `🗣️ → Sarvam TTS: '${text}'`, req);
    const t0 = now();
    let buf;
    try {
      buf = await api('/dev/tts', { json: req, raw: true });
    } catch (e) {
      log('error', `Sarvam TTS failed: ${e.message} (Surya moves his mouth silently)`);
      if (emotion) emote(emotion);
      await puppet.say(text);
      return;
    }
    const secs = wavSeconds(buf);
    if (turn?.steps) turn.steps.tts = Math.round(now() - t0);
    log('tts', `Sarvam TTS → audio ${secs ? secs.toFixed(1) : '?'} s (${Math.round(now() - t0)} ms, ${buf.byteLength} bytes)`);
    const url = URL.createObjectURL(new Blob([buf], { type: 'audio/wav' }));
    const audio = new Audio(url);
    if (emotion) emote(emotion);
    if (react) puppet.react(react);
    $('caption').textContent = text;
    $('caption').classList.add('show');
    audio.addEventListener('playing', () => {
      log('speak', '🔊 Surya speaking');
      if (turn && turn.replyAt === undefined) {
        turn.replyAt = now();
        showLatency(turn);
      }
    }, { once: true });
    await puppet.say(text, { audio });
    URL.revokeObjectURL(url);
  } finally {
    $('caption').classList.remove('show');
    state.speaking = false;
    refreshTalk();
  }
}

// ---------------------------------------------------------------- content
// Built-in lines for a language whose content pack isn't written yet (chat mode only). Not native-reviewed.
const FALLBACK_LINES = {
  kn: { 'kn.nohear': 'ನನಗೆ ಕೇಳಿಸಲಿಲ್ಲ. ಇನ್ನೊಮ್ಮೆ ಹೇಳು?' },
};
const hasContent = () => Boolean(state.lines[short()]?.length) && state.words.every((w) => w[short()]);

function line(id, word) {
  const l = state.lines[short()]?.find((x) => x.id === id);
  if (!l) return FALLBACK_LINES[short()]?.[id] ?? null;
  return word ? l.text.replaceAll('{word}', word[short()].script) : l.text;
}

/** Modes A–C need the language's words and lines; without them only chat (D) is offered. */
function gateModes() {
  const ok = hasContent();
  document.querySelectorAll('.tabs button').forEach((b) => { b.disabled = !ok && b.dataset.mode !== 'D'; });
  if (!ok && state.mode !== 'D') {
    setMode('D');
    log('info', `${state.lang}: no words or lines in the content yet, so only D · Chat with Surya works for now.`);
  }
}

function renderWords() {
  const box = $('words');
  box.textContent = '';
  for (const w of state.words) {
    const b = document.createElement('button');
    b.dataset.id = w.id;
    b.innerHTML = '';
    const s = document.createElement('span');
    const lw = w[short()] || w.en;
    s.textContent = lw.script;
    const r = document.createElement('small');
    r.textContent = `${lw.roman} · ${w.id}`;
    b.append(s, r);
    b.classList.toggle('on', state.word?.id === w.id);
    b.onclick = () => pickWord(w);
    box.appendChild(b);
  }
}

function pickWord(w) {
  state.word = w;
  document.querySelectorAll('#words button').forEach((b) => b.classList.toggle('on', b.dataset.id === w.id));
  $('card').querySelector('.word').textContent = w[short()].script;
  $('card').querySelector('.roman').textContent = w[short()].roman;
  $('card').classList.add('show');
  refreshTalk();
}

function planCategories() {
  return state.categories.map((c) => ({ id: c.id, names: (c.names[short()] || c.names.en).slice(0, 20) }));
}

// ---------------------------------------------------------------- after the final text
async function evaluateAnswer(text, turn) {
  const w = state.word;
  if (!w) {
    log('error', 'Pick a word first (mode A).');
    return;
  }
  let heard = text;
  let fromScript = false;
  if (normalise(text) !== '' && !isAscii(text)) {
    const req = { input: text, from: state.lang, to: 'en-IN' };
    const t0 = now();
    try {
      heard = (await api('/dev/translit', { json: req })).text;
      fromScript = true;
      log('translit', `🔤 transliterate → roman: ${heard} (${Math.round(now() - t0)} ms)`, req);
    } catch (e) {
      log('error', `transliterate failed: ${e.message}`);
      heard = '';
    }
  }
  const keys = [...w[short()].keys, ...w.en.keys];
  const m = matchHeard(heard, keys, { fromScript });
  logBand({ ...m, keysChecked: keys }, w[short()].roman, heard);

  if (m.band === 'high' || m.band === 'medium') {
    const n = 1 + Math.floor(Math.random() * 4);
    await surya(line(`${short()}.cheer.${n}`), { emotion: 'excited', react: 'hop', turn });
    emote('happy');
  } else if (m.band === 'empty') {
    await surya(line(`${short()}.nohear`), { emotion: 'listening', turn });
  } else {
    await surya(line(`${short()}.rar.retry`, w), { emotion: 'oh', turn });
    emote('listening');
  }
}

// Lab-only confirmation sentence (not a reviewed content line).
function planConfirm(res) {
  const labels = res.categoryIds.map((id) => state.categories.find((c) => c.id === id)?.label?.[short()] || id).join(', ');
  if (short() === 'hi') return `ठीक है! आज ${labels}${res.minutes ? `, ${res.minutes} मिनट` : ''}!`;
  return `సరే! ఈ రోజు ${labels}${res.minutes ? `, ${res.minutes} నిమిషాలు` : ''}!`;
}

async function runPlan(text, turn) {
  if (normalise(text) === '') {
    log('info', 'Nothing heard: no plan request sent.');
    await surya(line(`${short()}.nohear`), { emotion: 'listening', turn });
    return;
  }
  const req = { lang: state.lang, transcript: text, categories: planCategories() };
  log('claude', '🤖 → Claude /plan request', req);
  emote('thinking');
  const t0 = now();
  let res;
  try {
    res = await api('/plan', { json: req });
  } catch (e) {
    log('error', `Claude /plan failed: ${e.message}`);
    await surya(line(`${short()}.nohear`), { emotion: 'oh', turn });
    return;
  }
  const rt = ((now() - t0) / 1000).toFixed(2);
  log('claude', `Claude → ${JSON.stringify({ categoryIds: res.categoryIds, minutes: res.minutes, confident: res.confident })}`
    + ` (${rt} s round trip, Claude ${res.latencyMs ?? '?'} ms; model: server's CHIKUU_PLAN_MODEL, default claude-haiku-5-5)`, res);
  if (res.confident && res.categoryIds.length) {
    await surya(planConfirm(res), { emotion: 'happy', react: 'nod', turn });
  } else {
    log('info', `Not confident${res.fallback ? ` (${res.fallback})` : ''}: the phone would show category buttons.`);
    await surya(line(`${short()}.nohear`), { emotion: 'oh', turn });
  }
}

// Mode D: one translate hop (child's language ↔ English), logged like the transliteration hop.
async function translateHop(input, from, to, turn, step) {
  const req = { input, from, to };
  const t0 = now();
  const res = await api('/dev/translate', { json: req });
  turn.steps[step] = Math.round(now() - t0);
  log('translit', `🌐 translate ${from} → ${to}: "${input}" → "${res.text}" (${turn.steps[step]} ms, Sarvam ${res.ms ?? '?'} ms)`, { ...req, ...res });
  return res.text;
}

async function runChat(text, turn) {
  turn.steps = {};
  if (normalise(text) === '') {
    log('info', 'Nothing heard: nothing sent to Claude.');
    await surya(line(`${short()}.nohear`), { emotion: 'listening', turn });
    return;
  }
  const lang = state.lang;
  let step = `translate ${lang} → en-IN`;
  try {
    const english = await translateHop(text, lang, 'en-IN', turn, 'in');

    step = 'Claude /dev/chat';
    const direct = $('replyDirect').checked && lang !== 'en-IN';
    const req = { text: english.slice(0, 500), original: text.slice(0, 500), history: state.chat, lang, reply: direct ? 'native' : 'en' };
    log('claude', `🤖 → Claude /dev/chat: "${req.original}" + English "${req.text}" (${state.chat.length} earlier messages,`
      + ` reply in ${direct ? lang : 'English'})`, req);
    emote('thinking');
    const t0 = now();
    const res = await api('/dev/chat', { json: req });
    turn.steps.claude = Math.round(now() - t0);
    log('claude', `Claude (${res.model}) → "${res.reply}" (${turn.steps.claude} ms round trip, Claude ${res.ms ?? '?'} ms)`, res);

    let reply = res.reply;
    if (direct) {
      log('info', "Claude answered in the child's language: translate back skipped.");
    } else {
      step = `translate en-IN → ${lang}`;
      reply = await translateHop(res.reply, 'en-IN', lang, turn, 'out');
    }

    state.chat.push({ role: 'user', content: req.text }, { role: 'assistant', content: res.reply });
    step = 'speak';
    await surya(reply, { emotion: 'happy', turn });
  } catch (e) {
    log('error', `chat failed at "${step}": ${e.message}`);
    if (step === 'speak') return; // Surya already started; nothing to retry
    await surya(line(`${short()}.nohear`), { emotion: 'oh', turn });
  }
}

async function afterFinal(text, turn, kind) {
  showKid(text);
  try {
    if (kind === 'B') await runPlan(text, turn);
    else if (kind === 'D') await runChat(text, turn);
    else await evaluateAnswer(text, turn);
  } catch (e) {
    log('error', `pipeline error: ${e.message}`);
  } finally {
    turn.done = true;
    state.history.unshift(turn);
    state.history.length = Math.min(state.history.length, 5);
    showLatency(turn);
    setTimeout(() => $('kid').classList.remove('show'), 1500);
  }
}

function showLatency(turn) {
  const rows = [turn, ...state.history.filter((t) => t !== turn)].slice(0, 5).map((t) => {
    const parts = [`#${t.no} ${t.title}`];
    if (t.releaseAt !== undefined && t.finalAt !== undefined) {
      parts.push(`release → final <b>${Math.round(t.finalAt - t.releaseAt)} ms</b>${t.serverMs != null ? ` (server ${t.serverMs} ms)` : ''}`);
    }
    if (t.steps) {
      const names = { in: 'translate in', claude: 'Claude', out: 'translate out', tts: 'TTS' };
      const s = Object.entries(names).filter(([k]) => t.steps[k] !== undefined).map(([k, n]) => `${n} ${t.steps[k]} ms`);
      if (s.length) parts.push(s.join(' · '));
    }
    if (t.finalAt !== undefined && t.replyAt !== undefined) {
      parts.push(`${t.typed ? 'typed' : 'final'} → reply audio <b>${((t.replyAt - t.finalAt) / 1000).toFixed(2)} s</b>`);
    }
    if (t.steps && t.releaseAt !== undefined && t.replyAt !== undefined) {
      parts.push(`release → Surya speaks <b>${((t.replyAt - t.releaseAt) / 1000).toFixed(2)} s</b>`);
    }
    return parts.join(' · ');
  });
  $('latency').innerHTML = rows.join('<br>');
}

// ---------------------------------------------------------------- mic → /stt-proxy
// AudioWorklet: averages input samples down to 16 kHz mono, Int16, 1600-sample (100 ms) frames, plus a level.
const WORKLET = `
class ChikuuDown extends AudioWorkletProcessor {
  constructor() {
    super();
    this.ratio = sampleRate / 16000; this.pos = 0; this.acc = 0; this.cnt = 0;
    this.out = new Int16Array(1600); this.n = 0; this.sq = 0;
    this.port.onmessage = (e) => {
      if (e.data === 'flush') {
        if (this.n) this.port.postMessage({ pcm: this.out.slice(0, this.n).buffer, rms: Math.sqrt(this.sq / this.n) });
        this.n = 0; this.sq = 0;
        this.port.postMessage({ flushed: true });
      }
    };
  }
  process(inputs) {
    const ch = inputs[0] && inputs[0][0];
    if (!ch) return true;
    for (let i = 0; i < ch.length; i++) {
      this.acc += ch[i]; this.cnt++; this.pos += 1;
      if (this.pos >= this.ratio) {
        this.pos -= this.ratio;
        const s = Math.max(-1, Math.min(1, this.acc / this.cnt));
        this.acc = 0; this.cnt = 0;
        this.out[this.n++] = s < 0 ? s * 0x8000 : s * 0x7fff;
        this.sq += s * s;
        if (this.n === 1600) {
          this.port.postMessage({ pcm: this.out.slice().buffer, rms: Math.sqrt(this.sq / 1600) });
          this.n = 0; this.sq = 0;
        }
      }
    }
    return true;
  }
}
registerProcessor('chikuu-down', ChikuuDown);
`;
let micCtx = null;

async function micContext() {
  if (!micCtx) {
    micCtx = new AudioContext();
    const url = URL.createObjectURL(new Blob([WORKLET], { type: 'text/javascript' }));
    await micCtx.audioWorklet.addModule(url);
    URL.revokeObjectURL(url);
  }
  await micCtx.resume();
  return micCtx;
}

function keytermsFor(kind) {
  if (kind === 'D') return []; // free conversation: no word hints
  const all = kind === 'B'
    ? state.categories.flatMap((c) => c.names[short()] || [])
    : [...(state.word?.[short()].aliases || []), ...(state.word?.en.aliases || [])];
  return [...new Set(all)].filter((k) => k.length <= 64).slice(0, 50);
}

async function pressTalk() {
  if (state.turn || state.speaking || talkBtn.disabled) return;
  const kind = state.mode === 'B' || state.mode === 'D' ? state.mode : 'A';
  const turn = startTurn(turnTitle(kind, 'mic'));
  turn.kind = kind;
  turn.frames = 0;
  turn.samples = 0;
  turn.queue = [];
  state.turn = turn;
  talkBtn.classList.add('live');
  emote('listening');

  const q = new URLSearchParams({ lang: state.lang, mode: 'codemix', endpointing: 'manual' });
  const keyterms = keytermsFor(kind);
  if (keyterms.length) q.set('keyterms', JSON.stringify(keyterms));
  const wsUrl = `${location.origin.replace(/^http/, 'ws')}/stt-proxy?${q}`;
  log('mic', '🎤 → open WebSocket /stt-proxy (subprotocols: chikuu, bearer.•••)', {
    lang: state.lang, mode: 'codemix', endpointing: 'manual', keyterms,
  });
  const ws = new WebSocket(wsUrl, ['chikuu', `bearer.${TOKEN}`]);
  ws.binaryType = 'arraybuffer';
  turn.ws = ws;
  const send = (data) => {
    if (ws.readyState === WebSocket.OPEN) ws.send(data);
    else if (ws.readyState === WebSocket.CONNECTING) turn.queue.push(data);
  };
  turn.send = send;
  ws.onopen = () => {
    log('mic', `socket open (${Math.round(now() - turn.t0)} ms) → {type:"start"}${turn.queue.length ? ` + ${turn.queue.length} queued frames` : ''}`);
    ws.send(JSON.stringify({ type: 'start' }));
    for (const d of turn.queue) ws.send(d);
    turn.queue = [];
  };
  ws.onmessage = (ev) => onProxyMessage(turn, JSON.parse(ev.data));
  ws.onerror = () => { if (!turn.final?.cancelled) log('error', 'WebSocket error (is the backend running? token ok?)'); };
  ws.onclose = (ev) => {
    if (!turn.final) {
      log('error', `socket closed before a final (code ${ev.code}${ev.reason ? `, ${ev.reason}` : ''})`);
      endMicTurn(turn);
    }
  };

  turn.mic = startMic(turn).catch((e) => {
    turn.micFailed = true;
    micBlocked = /denied|not ?allowed|permission/i.test(`${e.name} ${e.message}`);
    const help = micBlocked
      ? 'Microphone is blocked for this page. Click the 🔒 / ⓘ icon left of the address bar → Microphone → Allow, then reload the page.'
      : e.name === 'NotFoundError' ? 'No microphone found. Plug one in (or check Windows Settings → Privacy → Microphone), then reload.'
      : `Microphone could not start: ${e.message}`;
    log('error', `microphone: ${e.name}: ${e.message} → turn cancelled. ${help}`);
    $('talkHint').textContent = `⚠ ${help}`;
    turn.send(JSON.stringify({ type: 'cancel' }));
    try { turn.ws.close(1000); } catch { /* closed */ }
    turn.final = { cancelled: true }; // stops onclose / release from treating it as a failed transcription
    endMicTurn(turn);
    emote('neutral');
  });
}
var micBlocked = false; // eslint-disable-line no-var -- hoisted: refreshTalk may run before this line

// The microphone is asked for once and then kept open, so every later press starts instantly. (Opening it per press
// cost ~10 s the first time while Chrome showed its permission prompt, and a quick release then sent 0 frames.)
// Audio still only goes to Sarvam while the button is held.
let micStream = null;
let micPending = null;
async function ensureMic() {
  if (micStream && micStream.getAudioTracks().some((t) => t.readyState === 'live')) return micStream;
  micPending ??= navigator.mediaDevices.getUserMedia({
    audio: { channelCount: 1, echoCancellation: true, noiseSuppression: true, autoGainControl: true },
  }).finally(() => { micPending = null; });
  micStream = await micPending;
  return micStream;
}
// Ask for the microphone at the first click on the page (a mode tab, a word…), before the first hold-to-talk.
document.addEventListener('pointerdown', (e) => {
  if (micStream || e.target.closest?.('#talk')) return;
  ensureMic().then(() => log('mic', '🎤 microphone allowed and ready')).catch(() => { /* explained on the first press */ });
}, { capture: true });

async function startMic(turn) {
  const hadMic = Boolean(micStream);
  const stream = await ensureMic();
  const ctx = await micContext();
  if (!hadMic && now() - turn.t0 > 1500) {
    // The permission prompt (or a slow device) ate the press: the child was not being recorded meanwhile.
    turn.micJustAllowed = true;
    log('mic', `🎤 microphone switched on (${Math.round(now() - turn.t0)} ms, permission prompt). This press is skipped: hold the button again and speak.`);
    $('talkHint').textContent = '✅ Microphone is on now. Hold the button again and speak.';
    return;
  }
  const src = ctx.createMediaStreamSource(stream);
  const node = new AudioWorkletNode(ctx, 'chikuu-down');
  src.connect(node);
  node.connect(ctx.destination); // outputs silence; keeps the worklet pulled
  turn.stopMic = () => {
    src.disconnect();
    node.disconnect();
    puppet.setLevel(0);
  };
  turn.node = node;
  log('mic', `🎤 mic open: ${ctx.sampleRate} Hz → 16 kHz mono PCM16, 100 ms frames (${Math.round(now() - turn.t0)} ms after press)`);
  let live = null;
  node.port.onmessage = (e) => {
    if (e.data.flushed) { turn.onFlushed?.(); return; }
    turn.frames += 1;
    turn.samples += e.data.pcm.byteLength / 2;
    turn.send(e.data.pcm);
    puppet.setLevel(Math.min(1, e.data.rms * 8));
    const msg = `🎤 mic → Sarvam: ${turn.frames} frames (${(turn.samples / 16000).toFixed(1)} s audio)`;
    if (!live) live = log('mic', msg);
    else live.textContent = msg;
  };
  if (turn.released) turn.stopMic(); // released while the mic was still opening
}

async function releaseTalk() {
  const turn = state.turn;
  if (!turn || turn.released || turn.typed) return;
  turn.released = true;
  talkBtn.classList.remove('live');
  await turn.mic;
  if (turn.micFailed) return; // already cancelled and explained
  if (turn.node && !turn.micFailed) {
    await new Promise((r) => { turn.onFlushed = r; turn.node.port.postMessage('flush'); setTimeout(r, 300); });
    turn.stopMic();
  }
  const seconds = turn.samples / 16000;
  if (turn.micJustAllowed || seconds < 0.4) {
    // Nothing worth transcribing: cancel instead of sending Sarvam empty audio (it answers "Transcription failed").
    if (!turn.micJustAllowed) {
      log('mic', `🎤 released after only ${seconds.toFixed(1)} s of audio → cancelled, nothing sent. Keep holding the button while you speak.`);
      $('talkHint').textContent = 'Keep holding the button while you speak, then let go.';
    }
    turn.send(JSON.stringify({ type: 'cancel' }));
    turn.final = { cancelled: true };
    try { turn.ws.close(1000); } catch { /* closed */ }
    endMicTurn(turn);
    emote('neutral');
    return;
  }
  $('talkHint').textContent = '';
  turn.releaseAt = now();
  log('mic', `🎤 released: ${turn.frames} frames (${(turn.samples / 16000).toFixed(1)} s audio) → {type:"finish"}`);
  turn.send(JSON.stringify({ type: 'finish' }));
  emote('thinking');
  turn.timer = setTimeout(() => {
    if (!turn.final) {
      log('error', 'no final from Sarvam within 10 s after release');
      try { turn.ws.close(1000); } catch { /* closed */ }
      endMicTurn(turn);
    }
  }, 10_000);
}

function endMicTurn(turn) {
  clearTimeout(turn.timer);
  if (turn.stopMic && !turn.released) turn.stopMic();
  talkBtn.classList.remove('live');
  if (state.turn === turn) state.turn = null;
  refreshTalk();
}

function onProxyMessage(turn, m) {
  switch (m.type) {
    case 'ready':
      log('stt', `Sarvam → ready (${Math.round(now() - turn.t0)} ms after press)`);
      break;
    case 'partial':
      log('stt', `Sarvam → partial: ${m.text}`);
      break;
    case 'final': {
      if (turn.final) break;
      turn.final = m;
      turn.finalAt = now();
      turn.serverMs = m.latencyMs;
      const client = turn.releaseAt !== undefined ? Math.round(turn.finalAt - turn.releaseAt) : null;
      log('stt', `Sarvam → final: "${m.text}" (${client ?? '?'} ms after release; server measured ${m.latencyMs ?? '?'} ms)`, m);
      try { turn.ws.close(1000); } catch { /* closed */ }
      endMicTurn(turn);
      state.turn = turn; // keep the button disabled until the reply is done
      afterFinal(m.text || '', turn, turn.kind).finally(() => {
        if (state.turn === turn) state.turn = null;
        refreshTalk();
      });
      break;
    }
    case 'error':
      log('error', `Sarvam → error ${m.kind}${m.fatal ? ' (fatal)' : ''}: ${m.message}`, m);
      break;
    case 'session_end':
      log('stt', `Sarvam → session_end (${m.audioSeconds ?? '?'} s audio)`);
      break;
    default:
      log('info', `proxy → ${m.type}`, m);
  }
}

function turnTitle(kind, how) {
  if (kind === 'B') return `parent plan (${how})`;
  if (kind === 'D') return `chat (${how})`;
  return `repeat '${state.word[short()].roman}' (${how})`;
}

// ---------------------------------------------------------------- Mode C / D (typed)
async function typed(kind) {
  const text = $(kind === 'D' ? 'chatTyped' : 'typed').value.trim();
  if (state.turn || state.speaking) return;
  if (kind === 'A' && !state.word) {
    log('error', 'Pick a word first (switch to mode A to choose one).');
    return;
  }
  const turn = startTurn(turnTitle(kind, 'typed'));
  turn.typed = true;
  turn.finalAt = now();
  state.turn = turn;
  refreshTalk();
  log('stt', `⌨️ typed instead of the mic: "${text}"`);
  try {
    await afterFinal(text, turn, kind);
  } finally {
    state.turn = null;
    refreshTalk();
  }
}

// ---------------------------------------------------------------- controls
const talkBtn = $('talk');

function refreshTalk() {
  const needsWord = state.mode === 'A' && !state.word;
  const busy = state.speaking || (state.turn && (state.turn.released || state.turn.typed));
  talkBtn.disabled = state.mode === 'C' || needsWord || Boolean(busy);
  talkBtn.hidden = state.mode === 'C';
  if (!micBlocked) {
    $('talkHint').textContent = state.mode === 'C' ? ''
      : needsWord ? '👆 Pick a word above first; then the button turns on.'
      : busy ? (state.speaking ? 'Surya is speaking…' : 'Working…') : '';
  }
  $('ask').disabled = !state.word || state.speaking || Boolean(state.turn);
  $('typedAnswer').disabled = state.speaking || Boolean(state.turn);
  $('typedPlan').disabled = state.speaking || Boolean(state.turn);
  $('chatSend').disabled = state.speaking || Boolean(state.turn);
  $('newChat').disabled = state.speaking || Boolean(state.turn);
}

function setMode(mode) {
  state.mode = mode;
  document.querySelectorAll('.tabs button').forEach((b) => b.classList.toggle('on', b.dataset.mode === mode));
  document.querySelectorAll('.panel').forEach((p) => { p.hidden = p.dataset.panel !== mode; });
  $('card').classList.toggle('show', (mode === 'A' || mode === 'C') && Boolean(state.word));
  refreshTalk();
}

function wire() {
  document.querySelectorAll('.tabs button').forEach((b) => { b.onclick = () => setMode(b.dataset.mode); });
  $('lang').onchange = () => {
    state.lang = $('lang').value;
    renderWords();
    log('info', `language → ${state.lang}`);
    gateModes();
    if (state.word && hasContent()) pickWord(state.word);
  };
  $('ask').onclick = async () => {
    const w = state.word;
    if (!w || state.speaking) return;
    const turn = startTurn(`Surya asks for '${w[short()].roman}'`);
    await surya(line(`${short()}.rar.prompt`, w), { emotion: 'point', turn });
    emote('listening');
    log('info', 'Your turn: hold the button (or Space) and say the word.');
  };
  $('typedAnswer').onclick = () => typed('A');
  $('typedPlan').onclick = () => typed('B');
  $('chatSend').onclick = () => typed('D');
  $('newChat').onclick = () => {
    state.chat = [];
    log('info', '💬 new chat: Surya forgot the conversation');
  };
  $('clear').onclick = () => { logEl.textContent = ''; };

  talkBtn.addEventListener('pointerdown', (e) => {
    if (talkBtn.disabled) return;
    talkBtn.setPointerCapture(e.pointerId);
    pressTalk();
  });
  for (const ev of ['pointerup', 'pointercancel', 'lostpointercapture']) talkBtn.addEventListener(ev, () => releaseTalk());
  const typing = (el) => el && (el.tagName === 'TEXTAREA' || el.tagName === 'INPUT' || el.tagName === 'SELECT');
  window.addEventListener('keydown', (e) => {
    if (e.code !== 'Space' || typing(document.activeElement)) return;
    e.preventDefault();
    if (!e.repeat) pressTalk();
  });
  window.addEventListener('keyup', (e) => {
    if (e.code !== 'Space' || typing(document.activeElement)) return;
    e.preventDefault();
    releaseTalk();
  });
}

// ---------------------------------------------------------------- start
async function main() {
  wire();
  if (!TOKEN) log('error', 'No dev token: /lab/config.js must be loaded from this laptop (http://localhost:8787/lab).');
  try {
    const h = await (await fetch('/health')).json();
    $('health').textContent = `backend ${h.version} · Sarvam ${h.sarvam ? 'ok' : 'MISSING'} · Claude ${h.claude ? 'ok' : 'missing'}`;
    $('health').classList.toggle('bad', !h.sarvam || !h.claude);
    log('info', `backend /health: Sarvam key ${h.sarvam ? 'set' : 'MISSING'}, Claude key ${h.claude ? 'set' : 'not set'}, dev routes ${h.devRoutes ? 'on' : 'off'}`);
  } catch {
    $('health').textContent = 'backend unreachable';
    $('health').classList.add('bad');
  }
  const [words, cats, te, hi] = await Promise.all(['/content/words.json', '/content/categories.json',
    '/content/te/lines.json', '/content/hi/lines.json'].map((u) => fetch(u).then((r) => r.json())));
  // Kannada lines are optional until the content pack has them.
  const kn = await fetch('/content/kn/lines.json').then((r) => (r.ok ? r.json() : { lines: [] })).catch(() => ({ lines: [] }));
  state.words = words;
  state.categories = cats.categories;
  state.lines = { te: te.lines, hi: hi.lines, kn: kn.lines };
  log('info', `content: ${words.length} words, ${state.categories.length} categories, ${te.lines.length}+${hi.lines.length}+${kn.lines.length} lines (te+hi+kn)`);
  renderWords();
  try {
    await puppet.load();
    puppet.start();
    $('status').textContent = 'Surya: neutral';
  } catch (e) {
    $('status').textContent = `Surya didn't load: ${e.message}`;
  }
  setMode('A');
}

main();
window.chikuuLab = { state, puppet, log };
