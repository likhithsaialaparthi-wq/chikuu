// check.cmd [--lang te-IN]: one end-to-end check of the live backend with your real keys.
//  1 backend up   2 Sarvam key   3 text→speech   4 speech→text (whole file)   5 live stream through stt-proxy   6 Claude plan
import { writeFileSync } from 'node:fs';
import { api, baseUrl, CATEGORIES, describeWav, parseArgs, parseWav, roman, SAMPLES, SAMPLE_WORD } from './_common.mjs';
import { streamWav } from './stream.mjs';

const { flags } = parseArgs();
const lang = flags.lang || 'te-IN';
const results = [];
const step = async (name, fn) => {
  const t0 = Date.now();
  try {
    const note = await fn();
    results.push({ name, ok: true });
    console.log(`  ✓ ${name}${note ? ` — ${note}` : ''} (${Date.now() - t0} ms)`);
    return true;
  } catch (e) {
    results.push({ name, ok: false });
    console.log(`  ✗ ${name} — ${e.message}`);
    return false;
  }
};
const skip = (name, why) => { results.push({ name, ok: null }); console.log(`  – ${name} — skipped: ${why}`); };

console.log(`Chikuu backend check (${baseUrl}, ${lang})\n`);
let health = null;
const up = await step('1 Backend is running', async () => {
  const r = await fetch(`${baseUrl}/health`).catch(() => { throw new Error('not reachable; run start.cmd in another window'); });
  health = await r.json();
  return `version ${health.version}`;
});
if (!up) process.exit(1);

const hasSarvam = await step('2 Sarvam key is set', async () => { if (!health.sarvam) throw new Error('add SARVAM_API_KEY to .env, then restart start.cmd'); });
const file = `check-${lang}.wav`;
if (hasSarvam) {
  const said = await step('3 Text → speech (Sarvam bulbul)', async () => {
    const wav = await api('/dev/tts', { method: 'POST', raw: true, json: { text: SAMPLES[lang], lang, sampleRate: 16000 } });
    writeFileSync(file, wav);
    return `${file}: ${describeWav(parseWav(wav))}`;
  });
  if (said) {
    await step('4 Speech → text, whole file (Sarvam saaras REST)', async () => {
      const q = new URLSearchParams({ lang, mode: 'codemix' });
      const r = await api(`/dev/stt?${q}`, { method: 'POST', body: (await import('node:fs')).readFileSync(file), headers: { 'content-type': 'audio/wav' } });
      if (!r.transcript) throw new Error('empty transcript');
      return `heard "${await roman(r.transcript, lang)}"${r.transcript.includes(SAMPLE_WORD[lang]) ? ' (target word found)' : ''}`;
    });
    await step('5 Live stream through stt-proxy (hold-to-talk)', async () => {
      const r = await streamWav({ file, lang, hints: [SAMPLE_WORD[lang]], quiet: true });
      if (!r.finalText) throw new Error('empty final transcript');
      return `final "${await roman(r.finalText, lang)}", ${r.finalLatency ?? '?'} ms after release`;
    });
  } else {
    skip('4 Speech → text', 'needs step 3');
    skip('5 Live stream', 'needs step 3');
  }
} else {
  ['3 Text → speech', '4 Speech → text', '5 Live stream'].forEach((n) => skip(n, 'needs the Sarvam key'));
}

if (health.claude) {
  await step('6 Claude plan helper (Haiku)', async () => {
    const r = await api('/plan', { method: 'POST', json: { lang: 'en-IN', transcript: 'Aaj sirf fruits, 10 minute', categories: CATEGORIES } });
    if (!r.categoryIds.includes('fruits')) throw new Error(`expected fruits, got ${JSON.stringify(r)}`);
    return `fruits, ${r.minutes} min, ${r.latencyMs} ms`;
  });
} else {
  skip('6 Claude plan helper', 'no ANTHROPIC_API_KEY (optional)');
}

const failed = results.filter((r) => r.ok === false).length;
console.log(failed ? `\n  ${failed} step(s) failed.` : '\n  All run steps passed.');
process.exit(failed ? 1 : 0);
