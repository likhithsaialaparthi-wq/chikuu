// The shell tools' streaming path (WAV reading, 100 ms real-time frames, finish, final) against the fake Sarvam.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { writeFileSync, rmSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { startFakeSarvam, startApp, TOKEN } from './helpers.mjs';

let fake;
let app;
let dir;
before(async () => {
  fake = await startFakeSarvam();
  app = await startApp({ fake });
  dir = mkdtempSync(path.join(tmpdir(), 'chikuu-tools-'));
});
after(async () => {
  await app.close();
  await fake.close();
  rmSync(dir, { recursive: true, force: true });
});

function wav(seconds, rate = 16000, channels = 1) {
  const data = Buffer.alloc(Math.round(seconds * rate) * 2 * channels);
  const h = Buffer.alloc(44);
  h.write('RIFF', 0); h.writeUInt32LE(36 + data.length, 4); h.write('WAVE', 8); h.write('fmt ', 12);
  h.writeUInt32LE(16, 16); h.writeUInt16LE(1, 20); h.writeUInt16LE(channels, 22); h.writeUInt32LE(rate, 24);
  h.writeUInt32LE(rate * 2 * channels, 28); h.writeUInt16LE(2 * channels, 32); h.writeUInt16LE(16, 34);
  h.write('data', 36); h.writeUInt32LE(data.length, 40);
  return Buffer.concat([h, data]);
}

test('streamWav sends 1 s of audio as 10 real-time frames and returns the final text', async () => {
  process.env.CHIKUU_URL = app.base;
  process.env.CHIKUU_DEV_TOKEN = TOKEN;
  const { streamWav } = await import('../tools/stream.mjs');
  const file = path.join(dir, 'one-second.wav');
  writeFileSync(file, wav(1));
  fake.state.ws.messages.length = 0;
  const t0 = Date.now();
  const r = await streamWav({ file, lang: 'te-IN', hints: ['ఏనుగు'], quiet: true });
  assert.equal(r.finalText, 'ఏనుగు');
  assert.ok(Date.now() - t0 >= 900, 'audio is paced in real time');
  const audio = fake.state.ws.messages.filter((m) => m.event === 'audio_input');
  assert.equal(audio.length, 10);
  assert.equal(Buffer.from(audio[0].audio, 'base64').length, 3200);
});

test('streamWav refuses a WAV that is not 16 kHz mono', async () => {
  const { streamWav } = await import('../tools/stream.mjs');
  const file = path.join(dir, 'stereo.wav');
  writeFileSync(file, wav(0.2, 22050, 2));
  await assert.rejects(streamWav({ file, quiet: true }), /16 kHz, mono, 16-bit/);
});
