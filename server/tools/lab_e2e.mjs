// Chikuu Lab, Mode C path without a mic, against the running backend with the real keys:
// Sarvam TTS (Surya's prompt) → Sarvam STT of that audio → transliterate → simplified match → Surya's reply (TTS)
// → Claude /plan for a typed parent plan. Prints every hop like the lab page's log. Usage: node tools/lab_e2e.mjs
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { api, serverDir } from './_common.mjs';
import { isAscii, matchHeard } from '../lab/match.js';

const repo = path.resolve(serverDir, '..');
const readJson = (p) => JSON.parse(readFileSync(path.join(repo, p), 'utf8'));
const words = readJson('content/words.json');
const categories = readJson('content/categories.json').categories;
const teLines = readJson('content/te/lines.json').lines;

const t0 = Date.now();
const hop = (icon, text) => console.log(`+${String(Date.now() - t0).padStart(5)} ms  ${icon} ${text}`);
const timed = async (fn) => { const s = Date.now(); const out = await fn(); return [out, Date.now() - s]; };
const wavSeconds = (buf) => (buf.length - 44) / 32000; // 16 kHz mono 16-bit

const lang = 'te-IN';
const word = words.find((w) => w.id === 'elephant');
const line = (id) => teLines.find((l) => l.id === id).text.replaceAll('{word}', word.te.script);
let ok = true;

try {
  // 1. Surya asks (TTS)
  const prompt = line('te.rar.prompt');
  hop('🗣️', `→ Sarvam TTS: '${prompt}'`);
  const [wav, ttsMs] = await timed(() => api('/dev/tts', { method: 'POST', json: { text: prompt, lang }, raw: true }));
  hop('  ', `Sarvam TTS → audio ${wavSeconds(wav).toFixed(1)} s (${ttsMs} ms, ${wav.length} bytes)`);

  // 2. "The child" = that audio, through batch STT with the word's aliases as hints
  const keyterms = [...word.te.aliases, ...word.en.aliases];
  hop('🎤', `→ Sarvam STT (batch, codemix, ${keyterms.length} keyterms)`);
  const q = new URLSearchParams({ lang, mode: 'codemix', keyterms: JSON.stringify(keyterms) });
  const stt = await api(`/dev/stt?${q}`, { method: 'POST', body: wav, headers: { 'content-type': 'audio/wav' } });
  hop('  ', `Sarvam → final: "${stt.transcript}" (${stt.latencyMs} ms)`);

  // 3. transliterate + match (simplified lab matcher)
  let heard = stt.transcript;
  let fromScript = false;
  if (!isAscii(heard)) {
    const [tr, ms] = await timed(() => api('/dev/translit', { method: 'POST', json: { input: heard, from: lang, to: 'en-IN' } }));
    heard = tr.text;
    fromScript = true;
    hop('🔤', `transliterate → roman: ${heard} (${ms} ms)`);
  }
  const m = matchHeard(heard, [...word.te.keys, ...word.en.keys], { fromScript });
  hop('🧩', `match: target '${word.te.roman}' vs heard '${heard}' → ${m.band.toUpperCase()}`
    + (m.key ? `  (span '${m.span}' key ${m.spanKey} vs ${m.key}: d=${m.d}, L=${m.L}, allowed=${m.allowed})` : ''));
  if (m.band !== 'high' && m.band !== 'medium') { ok = false; hop('✗', 'expected the prompt audio to match the word'); }

  // 4. Surya's reply (TTS)
  const reply = m.band === 'high' || m.band === 'medium' ? line('te.cheer.1') : line('te.rar.retry');
  hop('🗣️', `→ Sarvam TTS: '${reply}'`);
  const [rwav, rms] = await timed(() => api('/dev/tts', { method: 'POST', json: { text: reply, lang }, raw: true }));
  hop('🔊', `Sarvam TTS → audio ${wavSeconds(rwav).toFixed(1)} s (${rms} ms): Surya would speak now`);

  // 5. Mode B typed: parent plan → Claude
  const plan = { lang: 'hi-IN', transcript: 'aaj sirf fruits, 10 minute',
    categories: categories.map((c) => ({ id: c.id, names: c.names.hi.slice(0, 20) })) };
  hop('🤖', `→ Claude /plan request ${JSON.stringify({ ...plan, categories: `${plan.categories.length} categories` })}`);
  const [res, pms] = await timed(() => api('/plan', { method: 'POST', json: plan }));
  hop('  ', `Claude → ${JSON.stringify(res)} (${(pms / 1000).toFixed(2)} s round trip)`);
  if (!res.confident || !res.categoryIds.includes('fruits') || res.minutes !== 10) { ok = false; hop('✗', 'expected fruits, 10 minutes, confident'); }
} catch (e) {
  ok = false;
  hop('✗', `failed: ${e.message}`);
}
console.log(ok ? '\nLAB E2E: OK' : '\nLAB E2E: FAILED');
process.exit(ok ? 0 : 1);
