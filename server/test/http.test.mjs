import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import Anthropic from '@anthropic-ai/sdk';
import { startFakeSarvam, startApp, auth, tinyWav } from './helpers.mjs';
import { PLAN_SCHEMA } from '../src/plan.mjs';

const CATS = [{ id: 'fruits', names: ['fruits', 'పండ్లు'] }, { id: 'animals', names: ['animals'] }];
let fake;
let app;
let lastParams = null;
let nextReply = null;
const fakeClaude = {
  messages: {
    create: async (params) => {
      lastParams = params;
      if (nextReply instanceof Error) throw nextReply;
      return nextReply;
    },
  },
};
const claudeText = (obj, stop = 'end_turn') => ({
  stop_reason: stop, content: [{ type: 'text', text: JSON.stringify(obj) }], usage: { input_tokens: 10, output_tokens: 5 },
});
const post = (path, body, headers = {}) => fetch(app.base + path, {
  method: 'POST',
  headers: { ...auth, 'content-type': 'application/json', ...headers },
  body: typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body),
});

before(async () => {
  fake = await startFakeSarvam();
  app = await startApp({ fake, anthropic: fakeClaude });
});
after(async () => {
  await app.close();
  await fake.close();
});

test('health needs no token and reports what is configured', async () => {
  const r = await fetch(`${app.base}/health`);
  assert.equal(r.status, 200);
  const j = await r.json();
  assert.equal(j.ok, true);
  assert.equal(j.sarvam, true);
  assert.equal(j.claude, true);
});

test('every other route needs the token; errors use {error:{code,message}}', async () => {
  const r = await fetch(`${app.base}/plan`, { method: 'POST', body: '{}' });
  assert.equal(r.status, 401);
  const j = await r.json();
  assert.equal(j.error.code, 'auth');
  assert.equal(typeof j.error.message, 'string');
  assert.equal((await fetch(`${app.base}/nope`, { headers: auth })).status, 404);
});

test('rate limit: the call after the limit gets 429 rate_limit', async () => {
  const small = await startApp({ fake, overrides: { rateLimitPerMin: 2 } });
  try {
    const call = () => fetch(`${small.base}/voice-token`, { method: 'POST', headers: auth });
    assert.equal((await call()).status, 501);
    assert.equal((await call()).status, 501);
    const third = await call();
    assert.equal(third.status, 429);
    assert.equal((await third.json()).error.code, 'rate_limit');
  } finally {
    await small.close();
  }
});

test('plan: calls Claude Haiku with thinking off, low effort, fixed schema; drops unknown/duplicate ids', async () => {
  nextReply = claudeText({ categoryIds: ['fruits', 'bogus', 'fruits'], minutes: 10, confident: true });
  const r = await post('/plan', { lang: 'en-IN', transcript: 'aaj fruits 10 minute', categories: CATS });
  assert.equal(r.status, 200);
  const j = await r.json();
  assert.deepEqual(j.categoryIds, ['fruits']);
  assert.equal(j.minutes, 10);
  assert.equal(j.confident, true);
  assert.equal(lastParams.model, 'claude-haiku-5-5');
  assert.deepEqual(lastParams.thinking, { type: 'disabled' });
  assert.equal(lastParams.output_config.effort, 'low');
  assert.deepEqual(lastParams.output_config.format, { type: 'json_schema', schema: PLAN_SCHEMA });
  assert.equal(lastParams.max_tokens, 256);
  assert.ok(!('temperature' in lastParams));
});

test('plan: minutes outside 1–60 become null; confident needs at least one category', async () => {
  nextReply = claudeText({ categoryIds: [], minutes: 500, confident: true });
  const j = await (await post('/plan', { lang: 'te-IN', transcript: 'hello', categories: CATS })).json();
  assert.equal(j.minutes, null);
  assert.equal(j.confident, false);
});

test('plan: refusal or max_tokens → empty, not confident (phone shows category buttons)', async () => {
  for (const stop of ['refusal', 'max_tokens']) {
    nextReply = { stop_reason: stop, content: [], usage: {} };
    const j = await (await post('/plan', { lang: 'en-IN', transcript: 'x', categories: CATS })).json();
    assert.deepEqual(j.categoryIds, []);
    assert.equal(j.confident, false);
    assert.equal(j.fallback, stop);
  }
});

test('plan: Claude timeout → 504 timeout; rate limit → 429', async () => {
  nextReply = new Anthropic.APIConnectionTimeoutError();
  let r = await post('/plan', { lang: 'en-IN', transcript: 'x', categories: CATS });
  assert.equal(r.status, 504);
  assert.equal((await r.json()).error.code, 'timeout');
  nextReply = new Anthropic.RateLimitError(429, { type: 'error' }, 'slow down', new Headers());
  r = await post('/plan', { lang: 'en-IN', transcript: 'x', categories: CATS });
  assert.equal(r.status, 429);
});

test('plan: bad input → 400; no Claude key → 501', async () => {
  assert.equal((await post('/plan', { lang: 'xx', transcript: 'x', categories: CATS })).status, 400);
  assert.equal((await post('/plan', { lang: 'en-IN', transcript: 'x', categories: [] })).status, 400);
  assert.equal((await post('/plan', 'not json')).status, 400);
  const noClaude = await startApp({ fake, anthropic: null });
  try {
    const r = await fetch(`${noClaude.base}/plan`, {
      method: 'POST', headers: { ...auth, 'content-type': 'application/json' },
      body: JSON.stringify({ lang: 'en-IN', transcript: 'x', categories: CATS }),
    });
    assert.equal(r.status, 501);
  } finally {
    await noClaude.close();
  }
});

test('/dev/tts returns WAV bytes (base64 pieces joined) and asks Sarvam for bulbul:v4-flash at 16 kHz', async () => {
  const r = await post('/dev/tts', { text: 'ఏనుగు', lang: 'te-IN' });
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('content-type'), 'audio/wav');
  assert.deepEqual(Buffer.from(await r.arrayBuffer()), tinyWav());
  const sent = JSON.parse(fake.state.http.at(-1).body.toString('utf8'));
  assert.equal(sent.model, 'bulbul:v4-flash');
  assert.equal(sent.language_code, 'te-IN');
  assert.equal(sent.speaker, 'kavitha_te_conversation');
  assert.equal(sent.speech_sample_rate, 16000);
});

test('/dev/tts speaks Kannada with the Kannada bulbul:v4-flash voice', async () => {
  const r = await post('/dev/tts', { text: 'ಆನೆ', lang: 'kn-IN' });
  assert.equal(r.status, 200);
  const sent = JSON.parse(fake.state.http.at(-1).body.toString('utf8'));
  assert.equal(sent.language_code, 'kn-IN');
  assert.equal(sent.speaker, 'chaitra_kn_conversation');
});

test('/dev/tts: Sarvam out of credit → 402 quota', async () => {
  const r = await post('/dev/tts', { text: 'QUOTA', lang: 'te-IN' });
  assert.equal(r.status, 402);
  assert.equal((await r.json()).error.code, 'quota');
});

test('/dev/stt sends a multipart form with model, mode, language and hints', async () => {
  const q = new URLSearchParams({ lang: 'te-IN', mode: 'codemix', keyterms: JSON.stringify(['enugu']) });
  const r = await post(`/dev/stt?${q}`, tinyWav(), { 'content-type': 'audio/wav' });
  assert.equal(r.status, 200);
  const j = await r.json();
  assert.equal(j.transcript, 'ఏనుగు');
  const body = fake.state.http.at(-1).body.toString('utf8');
  assert.match(body, /name="model"\r\n\r\nsaaras:v4/);
  assert.match(body, /name="mode"\r\n\r\ncodemix/);
  assert.match(body, /name="language_code"\r\n\r\nte-IN/);
  assert.match(body, /name="keyterms"\r\n\r\n\["enugu"\]/);
  assert.match(body, /filename="audio.wav"/);
});

test('/dev/stt rejects non-audio content types and empty bodies', async () => {
  assert.equal((await post('/dev/stt?lang=te-IN', 'x', { 'content-type': 'text/plain' })).status, 400);
  assert.equal((await post('/dev/stt?lang=te-IN', Buffer.alloc(0), { 'content-type': 'audio/wav' })).status, 400);
});

test('/dev/translit returns roman text', async () => {
  const j = await (await post('/dev/translit', { input: 'ఏనుగు', from: 'te-IN', to: 'en-IN' })).json();
  assert.equal(j.text, 'enugu');
});

test('dev routes are absent when CHIKUU_DEV_ROUTES=0', async () => {
  const prod = await startApp({ fake, overrides: { devRoutes: false } });
  try {
    const r = await fetch(`${prod.base}/dev/tts`, { method: 'POST', headers: auth, body: '{}' });
    assert.equal(r.status, 404);
  } finally {
    await prod.close();
  }
});
