import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { startFakeSarvam, startApp, openProxy, sleep } from './helpers.mjs';

let fake;
let app;
before(async () => {
  fake = await startFakeSarvam();
  app = await startApp({ fake });
});
after(async () => {
  await app.close();
  await fake.close();
});

test('hold-to-talk turn: sends Sarvam the right messages in order and relays partial + final', async () => {
  fake.state.ws.messages.length = 0;
  const hints = encodeURIComponent(JSON.stringify(['enugu', 'ఏనుగు']));
  const p = openProxy(`${app.ws}/stt-proxy?lang=te-IN&keyterms=${hints}`);
  assert.equal(await p.status, 101);
  await p.waitFor((m) => m.type === 'ready');
  p.ws.send(JSON.stringify({ type: 'start' }));
  const pcm = Buffer.from([1, 2, 3, 4, 5, 6]);
  p.ws.send(pcm, { binary: true });
  await p.waitFor((m) => m.type === 'partial');
  p.ws.send(JSON.stringify({ type: 'finish' }));
  const fin = await p.waitFor((m) => m.type === 'final');
  assert.equal(fin.text, 'ఏనుగు');
  assert.equal(typeof fin.latencyMs, 'number');

  const events = fake.state.ws.messages.map((m) => m.event);
  assert.deepEqual(events.slice(0, 4), ['speech_start', 'audio_input', 'speech_end', 'flush']);
  assert.equal(fake.state.ws.messages[1].audio, pcm.toString('base64'));
  assert.deepEqual(Object.keys(fake.state.ws.messages[1]).sort(), ['audio', 'event']);

  // Query and auth sent upstream
  const q = new URL(fake.state.ws.url, 'http://x').searchParams;
  assert.equal(q.get('language_code'), 'te-IN');
  assert.equal(q.get('model'), 'saaras:v4');
  assert.equal(q.get('mode'), 'codemix');
  assert.equal(q.get('endpointing'), 'manual');
  assert.equal(q.get('sample_rate'), '16000');
  assert.equal(q.get('encoding'), 'linear16');
  assert.deepEqual(JSON.parse(q.get('keyterms')), ['enugu', 'ఏనుగు']);
  assert.equal(fake.state.ws.headers['api-subscription-key'], 'test-key');
  assert.ok(!fake.state.ws.url.includes('test-key'), 'key must never be in the URL');

  p.ws.close();
  await sleep(100);
  assert.ok(fake.state.ws.messages.some((m) => m.event === 'end'), 'closing the phone socket ends the Sarvam session');
});

test('audio before "start" still starts speech (manual mode)', async () => {
  fake.state.ws.messages.length = 0;
  const p = openProxy(`${app.ws}/stt-proxy?lang=hi-IN`);
  await p.waitFor((m) => m.type === 'ready');
  p.ws.send(Buffer.from([9, 9]), { binary: true });
  await p.waitFor((m) => m.type === 'partial');
  assert.deepEqual(fake.state.ws.messages.map((m) => m.event).slice(0, 2), ['speech_start', 'audio_input']);
  p.ws.close();
});

test('hands-free (vad) mode: no manual speech_start; finish sends end; silence_ms passed', async () => {
  fake.state.ws.messages.length = 0;
  const p = openProxy(`${app.ws}/stt-proxy?lang=te-IN&endpointing=vad&silence_ms=1200`);
  await p.waitFor((m) => m.type === 'ready');
  p.ws.send(Buffer.from([1, 2]), { binary: true });
  await p.waitFor((m) => m.type === 'partial');
  p.ws.send(JSON.stringify({ type: 'finish' }));
  await p.waitFor((m) => m.type === 'session_end');
  const events = fake.state.ws.messages.map((m) => m.event);
  assert.ok(!events.includes('speech_start'));
  assert.ok(events.includes('end'));
  assert.equal(new URL(fake.state.ws.url, 'http://x').searchParams.get('silence_duration_ms'), '1200');
});

test('odd-length binary frames are dropped (not valid PCM16)', async () => {
  fake.state.ws.messages.length = 0;
  const p = openProxy(`${app.ws}/stt-proxy?lang=te-IN`);
  await p.waitFor((m) => m.type === 'ready');
  p.ws.send(Buffer.from([1, 2, 3]), { binary: true });
  await sleep(100);
  assert.ok(!fake.state.ws.messages.some((m) => m.event === 'audio_input'));
  p.ws.close();
});

test('refuses: no token (401), bad lang (400), bad keyterms (400), wrong path (404)', async () => {
  assert.equal(await openProxy(`${app.ws}/stt-proxy?lang=te-IN`, {}).status, 401);
  assert.equal(await openProxy(`${app.ws}/stt-proxy?lang=te-IN`, { authorization: 'Bearer nope' }).status, 401);
  assert.equal(await openProxy(`${app.ws}/stt-proxy?lang=ta-IN`).status, 400);
  assert.equal(await openProxy(`${app.ws}/stt-proxy?lang=te-IN&keyterms=notjson`).status, 400);
  assert.equal(await openProxy(`${app.ws}/elsewhere?lang=te-IN`).status, 404);
});

test('Sarvam refuses our key → phone gets error kind "auth" (so it switches provider, LLD §6.2)', async () => {
  const bad = await startApp({ fake, overrides: { sarvamKey: 'wrong-key' } });
  try {
    const p = openProxy(`${bad.ws}/stt-proxy?lang=te-IN`);
    const err = await p.waitFor((m) => m.type === 'error');
    assert.equal(err.kind, 'auth');
    assert.equal(err.fatal, true);
  } finally {
    await bad.close();
  }
});

test('Sarvam unreachable → error kind "noNetwork"', async () => {
  const off = await startApp({ fake, overrides: { sarvamWsUrl: 'ws://127.0.0.1:1/speech-to-text-realtime/ws' } });
  try {
    const p = openProxy(`${off.ws}/stt-proxy?lang=te-IN`);
    const err = await p.waitFor((m) => m.type === 'error');
    assert.equal(err.kind, 'noNetwork');
  } finally {
    await off.close();
  }
});

test('no Sarvam key configured → 501 on connect', async () => {
  const nokey = await startApp({ fake, overrides: { sarvamKey: '' } });
  try {
    assert.equal(await openProxy(`${nokey.ws}/stt-proxy?lang=te-IN`).status, 501);
  } finally {
    await nokey.close();
  }
});

test('turn longer than the limit is closed with kind "aborted"', async () => {
  const short = await startApp({ fake, overrides: { maxTurnSec: 1 } });
  try {
    const p = openProxy(`${short.ws}/stt-proxy?lang=te-IN`);
    const err = await p.waitFor((m) => m.type === 'error', 3000);
    assert.equal(err.kind, 'aborted');
  } finally {
    await short.close();
  }
});
