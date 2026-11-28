// stream.cmd <file.wav> [--lang te-IN] [--mode codemix] [--vad] [--hints "enugu,ఏనుగు"]
// Plays a 16 kHz mono 16-bit WAV into /stt-proxy in real time (100 ms frames), exactly like the phone will
// during hold-to-talk, and prints every event with its time. Make a test file with:  say.cmd --no-play
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { WebSocket } from 'ws';
import { authHeader, describeWav, fail, parseArgs, parseWav, roman, wsBaseUrl } from './_common.mjs';

export async function streamWav({ file, lang = 'te-IN', mode = 'codemix', vad = false, hints = [], quiet = false }) {
  const wav = parseWav(readFileSync(file));
  if (wav.format !== 1 || wav.sampleRate !== 16000 || wav.channels !== 1 || wav.bits !== 16) {
    throw new Error(`Need 16 kHz, mono, 16-bit PCM WAV; this file is ${describeWav(wav)}. Make one with: say.cmd --no-play`);
  }
  const q = new URLSearchParams({ lang, mode, endpointing: vad ? 'vad' : 'manual' });
  if (hints.length) q.set('keyterms', JSON.stringify(hints));
  const ws = new WebSocket(`${wsBaseUrl}/stt-proxy?${q}`, { headers: authHeader });
  const t0 = Date.now();
  const events = [];
  const say = (s) => { if (!quiet) console.log(s); };

  return await new Promise((resolve, reject) => {
    let finalText = null;
    let finalLatency = null;
    let timer = null;
    const done = (err) => {
      clearTimeout(timer);
      try { ws.close(); } catch { /* ignore */ }
      if (err) reject(err); else resolve({ finalText, finalLatency, events, audio: describeWav(wav) });
    };

    ws.on('unexpected-response', (_req, res) => {
      let body = '';
      res.on('data', (c) => { body += c; });
      res.on('end', () => done(new Error(`Backend refused the connection (${res.statusCode}) ${body}`)));
    });
    ws.on('error', (e) => done(new Error(`Can't connect to the backend (${e.message}). Is start.cmd running?`)));

    ws.on('open', async () => {
      say(`  connected (${Date.now() - t0} ms); streaming ${describeWav(wav)} …`);
      ws.send(JSON.stringify({ type: 'start' }));
      const frame = 3200; // 100 ms at 16 kHz × 2 bytes
      const tStart = Date.now();
      for (let off = 0, i = 0; off < wav.data.length; off += frame, i++) {
        if (ws.readyState !== WebSocket.OPEN) return;
        ws.send(wav.data.subarray(off, Math.min(off + frame, wav.data.length)), { binary: true });
        const wait = tStart + (i + 1) * 100 - Date.now(); // keep real-time pace
        if (wait > 0) await new Promise((r) => setTimeout(r, wait));
      }
      if (vad) {
        const silence = Buffer.alloc(3200);
        for (let i = 0; i < 15; i++) { // 1.5 s of silence so the hands-free end-of-speech can fire
          if (ws.readyState !== WebSocket.OPEN) return;
          ws.send(silence, { binary: true });
          await new Promise((r) => setTimeout(r, 100));
        }
      }
      say(`  ${String(Date.now() - t0).padStart(5)} ms  → finish (button released)`);
      ws.send(JSON.stringify({ type: 'finish' }));
      timer = setTimeout(() => done(finalText === null ? new Error('No final transcript within 10 s after finish') : null), 10_000);
    });

    ws.on('message', (data) => {
      const m = JSON.parse(data.toString('utf8'));
      const at = Date.now() - t0;
      events.push({ at, ...m });
      if (m.type === 'partial') say(`  ${String(at).padStart(5)} ms  partial: ${m.text}`);
      else if (m.type === 'final') {
        say(`  ${String(at).padStart(5)} ms  FINAL:   ${m.text}   (${m.latencyMs ?? '?'} ms after finish)`);
        if (finalText === null) {
          finalText = m.text;
          finalLatency = m.latencyMs;
          clearTimeout(timer);
          timer = setTimeout(() => done(null), 300); // allow a moment for any second final
        }
      } else if (m.type === 'error') {
        say(`  ${String(at).padStart(5)} ms  ERROR (${m.kind}): ${m.message}`);
        if (m.fatal) done(new Error(`${m.kind}: ${m.message}`));
      } else say(`  ${String(at).padStart(5)} ms  ${m.type}`);
    });
    ws.on('close', () => { if (finalText !== null) done(null); });
  });
}

const isMain = process.argv[1] && import.meta.url.endsWith(process.argv[1].replace(/\\/g, '/').split('/').pop());
if (isMain) {
  const { flags, pos } = parseArgs();
  const file = pos[0];
  if (!file) fail('Give a WAV file, for example:  stream.cmd say-te-IN.wav');
  if (!existsSync(file)) fail(`File not found: ${file}`);
  const lang = flags.lang || 'te-IN';
  const hints = typeof flags.hints === 'string' ? flags.hints.split(',').map((s) => s.trim()).filter(Boolean) : [];
  try {
    const r = await streamWav({ file, lang, mode: flags.mode || 'codemix', vad: Boolean(flags.vad), hints });
    const rom = await roman(r.finalText, lang);
    console.log(`\n  Final (roman): ${rom || '(nothing)'}`);
    console.log(`  Time from release to final: ${r.finalLatency ?? '?'} ms`);
    writeFileSync('stream-result.json', JSON.stringify({ file, lang, ...r, roman: rom }, null, 2), 'utf8');
    console.log('  Full timeline saved to stream-result.json');
  } catch (e) {
    fail(e.message);
  }
}
