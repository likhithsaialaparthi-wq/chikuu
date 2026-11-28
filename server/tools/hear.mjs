// hear.cmd <audio file> [--lang te-IN] [--mode codemix|transcribe|translit|translate|verbatim] [--hints "enugu,ఏనుగు"]
// Sends a whole recording (wav, mp3, m4a, ogg, webm, flac) and prints what Sarvam heard.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { api, fail, parseArgs, roman } from './_common.mjs';

const TYPES = { '.wav': 'audio/wav', '.mp3': 'audio/mpeg', '.m4a': 'audio/mp4', '.aac': 'audio/aac', '.ogg': 'audio/ogg', '.opus': 'audio/opus', '.webm': 'audio/webm', '.flac': 'audio/flac' };
const { flags, pos } = parseArgs();
const file = pos[0];
if (!file) fail('Give an audio file, for example:  hear.cmd say-te-IN.wav   or   hear.cmd me.m4a');
if (!existsSync(file)) fail(`File not found: ${file}`);
const type = TYPES[path.extname(file).toLowerCase()];
if (!type) fail(`Unsupported file type. Use one of: ${Object.keys(TYPES).join(' ')}`);
const lang = flags.lang || 'te-IN';
const mode = flags.mode || 'codemix';
const hints = typeof flags.hints === 'string' ? flags.hints.split(',').map((s) => s.trim()).filter(Boolean) : [];

const q = new URLSearchParams({ lang, mode });
if (hints.length) q.set('keyterms', JSON.stringify(hints));
try {
  const r = await api(`/dev/stt?${q}`, { method: 'POST', body: readFileSync(file), headers: { 'content-type': type } });
  const rom = await roman(r.transcript, lang);
  writeFileSync('hear-result.json', JSON.stringify({ file, lang, mode, hints, ...r, roman: rom }, null, 2), 'utf8');
  console.log(`  Heard (${mode}, ${r.latencyMs} ms):`);
  console.log(`    script: ${r.transcript || '(nothing)'}`);
  console.log(`    roman:  ${rom || '(nothing)'}`);
  console.log('  Full result saved to hear-result.json');
} catch (e) {
  fail(`Speech-to-text failed: ${e.message}`);
}
