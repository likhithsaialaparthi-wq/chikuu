// A/B test for 10-CLAUDE-SARVAM-SPLIT.md question 2, against the running backend with the real keys.
// The same 10 child sentences go through Chikuu Lab mode D two ways:
//   A "translate": child → Sarvam translate → Claude replies in English → Sarvam translate back → TTS
//   B "direct":    child → Sarvam translate → Claude replies in Telugu/Hindi        →            TTS
// Both get the child's original words plus the English (decision 1). Prints both replies and timings, and saves each
// reply as a WAV in compare-out/<lang>/ so a native speaker can listen and pick the more natural one.
// Usage: node tools/chat_compare.mjs [--lang te-IN|hi-IN] [--count 10]
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { api, fail, parseArgs, serverDir } from './_common.mjs';

const CHILD = {
  'te-IN': [
    'నాకు మామిడి పండు ఇష్టం',
    'నీ పేరు ఏంటి?',
    'నేను ఈరోజు పార్క్ కి వెళ్ళాను',
    'మా ఇంట్లో ఒక కుక్క ఉంది',
    'నాకు ఆకలిగా ఉంది',
    'నువ్వు ఏం తింటావు?',
    'నాకు చీకటి అంటే భయం',
    'ఏనుగు చాలా పెద్దది!',
    'నాకు ఒక కథ చెప్పు',
    'నేను ఒక బొమ్మ గీశాను',
  ],
  'hi-IN': [
    'मुझे आम पसंद है',
    'तुम्हारा नाम क्या है?',
    'मैं आज पार्क गया था',
    'मेरे घर में एक कुत्ता है',
    'मुझे भूख लगी है',
    'तुम क्या खाते हो?',
    'मुझे अंधेरे से डर लगता है',
    'हाथी बहुत बड़ा है!',
    'मुझे एक कहानी सुनाओ',
    'मैंने एक चित्र बनाया',
  ],
};

const { flags } = parseArgs();
const lang = typeof flags.lang === 'string' ? flags.lang : 'te-IN';
if (!CHILD[lang]) fail('--lang must be te-IN or hi-IN');
const count = Math.min(CHILD[lang].length, Math.max(1, Number.parseInt(flags.count ?? '10', 10) || 10));
const outDir = path.join(serverDir, 'compare-out', lang);
mkdirSync(outDir, { recursive: true });

const timed = async (fn) => { const s = Date.now(); const out = await fn(); return [out, Date.now() - s]; };
const tts = (text) => timed(() => api('/dev/tts', { method: 'POST', json: { text, lang }, raw: true }));
const sum = { A: [], B: [] };
const rows = [];
let failures = 0;

for (let i = 0; i < count; i++) {
  const child = CHILD[lang][i];
  const n = String(i + 1).padStart(2, '0');
  console.log(`\n${n}. 🧒 ${child}`);
  try {
    const [en, inMs] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: child, from: lang, to: 'en-IN' } }));
    console.log(`    🌐 English: ${en.text}  (${inMs} ms)`);
    const ask = (reply) => timed(() => api('/dev/chat', { method: 'POST', json: { text: en.text, original: child, history: [], lang, reply } }));

    // A: English reply, translated back
    const [a, aClaude] = await ask('en');
    const [aOut, aOutMs] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: a.reply, from: 'en-IN', to: lang } }));
    const [aWav, aTts] = await tts(aOut.text);
    writeFileSync(path.join(outDir, `${n}-A-translate.wav`), aWav);
    const aTotal = inMs + aClaude + aOutMs + aTts;
    console.log(`    A translate: ${aOut.text}`);
    console.log(`                 (Claude said: ${a.reply})`);
    console.log(`                 Claude ${aClaude} · translate back ${aOutMs} · TTS ${aTts} = ${aTotal} ms`);

    // B: Claude answers in the child's language
    const [b, bClaude] = await ask('native');
    const [bWav, bTts] = await tts(b.reply);
    writeFileSync(path.join(outDir, `${n}-B-direct.wav`), bWav);
    const bTotal = inMs + bClaude + bTts;
    console.log(`    B direct:    ${b.reply}`);
    console.log(`                 Claude ${bClaude} · TTS ${bTts} = ${bTotal} ms`);

    sum.A.push(aTotal);
    sum.B.push(bTotal);
    rows.push({ n, child, english: en.text, A: { claude: a.reply, spoken: aOut.text, ms: aTotal }, B: { spoken: b.reply, ms: bTotal } });
  } catch (e) {
    failures++;
    console.log(`    ✗ failed: ${e.message}`);
  }
}

const avg = (xs) => (xs.length ? Math.round(xs.reduce((s, x) => s + x, 0) / xs.length) : 0);
writeFileSync(path.join(outDir, 'results.json'), JSON.stringify({ lang, rows }, null, 2));
console.log(`\nAverage time from final transcript until Surya could start speaking (${sum.A.length} sentences):`);
console.log(`  A translate: ${avg(sum.A)} ms`);
console.log(`  B direct:    ${avg(sum.B)} ms`);
console.log(`\nListen: ${outDir}  (NN-A-translate.wav vs NN-B-direct.wav; texts in results.json)`);
console.log(failures ? `\nCOMPARE: ${failures} FAILED` : '\nCOMPARE: OK');
process.exit(failures ? 1 : 0);
