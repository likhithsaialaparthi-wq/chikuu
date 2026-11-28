// say.cmd [text] [--lang te-IN|hi-IN|en-IN] [--speaker name] [--out file.wav] [--no-play]
// With no text it speaks the sample line "ఏనుగు. ఏనుగు. ఇప్పుడు నువ్వు చెప్పు!" (or the Hindi/English one).
import { writeFileSync } from 'node:fs';
import { spawn } from 'node:child_process';
import { api, describeWav, fail, parseArgs, parseWav, SAMPLES } from './_common.mjs';

const { flags, pos } = parseArgs();
const lang = flags.lang || 'te-IN';
if (!SAMPLES[lang]) fail('--lang must be te-IN, hi-IN, kn-IN or en-IN');
const text = pos.join(' ') || SAMPLES[lang];
const out = typeof flags.out === 'string' ? flags.out : `say-${lang}.wav`;

try {
  const t0 = Date.now();
  const wav = await api('/dev/tts', {
    method: 'POST', raw: true,
    json: { text, lang, ...(typeof flags.speaker === 'string' ? { speaker: flags.speaker } : {}), sampleRate: 16000 },
  });
  writeFileSync(out, wav);
  let info = '';
  try { info = describeWav(parseWav(wav)); } catch { info = 'unknown format'; }
  console.log(`  ✓ Saved ${out} (${info}) in ${Date.now() - t0} ms`);
  if (!flags['no-play']) spawn('cmd', ['/c', 'start', '', out], { detached: true, stdio: 'ignore' }).unref();
} catch (e) {
  fail(`Text-to-speech failed: ${e.message}`);
}
