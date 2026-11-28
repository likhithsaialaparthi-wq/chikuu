// Chikuu Lab mode D without a mic, against the running backend with the real keys:
// the child's Telugu (or Hindi) → Sarvam translate → English → Claude as Surya (/dev/chat) → Sarvam translate back
// → Sarvam TTS. Prints every step with its timing, like the lab page's log.
// Usage: node tools/chat_e2e.mjs [--lang te-IN|hi-IN] [--text "..."]
import { api, parseArgs } from './_common.mjs';

const CHILD = { 'kn-IN': 'ನಿನಗೆ ಯಾವ ಹಣ್ಣು ಇಷ್ಟ?', 'te-IN': 'నీకు ఏ పండు ఇష్టం?','hi-IN': 'तुम्हें कौन सा फल पसंद है?' };
const { flags } = parseArgs();
const lang = typeof flags.lang === 'string' ? flags.lang : 'te-IN';
const child = typeof flags.text === 'string' ? flags.text : CHILD[lang];

const t0 = Date.now();
const hop = (icon, text) => console.log(`+${String(Date.now() - t0).padStart(5)} ms  ${icon} ${text}`);
const timed = async (fn) => { const s = Date.now(); const out = await fn(); return [out, Date.now() - s]; };
const wavSeconds = (buf) => (buf.length - 44) / 32000; // 16 kHz mono 16-bit (approximate)

let ok = true;
let step = '';
try {
  hop('🧒', `child (${lang}): ${child}`);

  step = `translate ${lang} → en-IN`;
  const [inRes, inMs] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: child, from: lang, to: 'en-IN' } }));
  hop('🌐', `${step}: ${inRes.text}  (${inMs} ms, Sarvam ${inRes.ms} ms)`);

  step = 'Claude /dev/chat';
  const [chat, chatMs] = await timed(() => api('/dev/chat', { method: 'POST', json: { text: inRes.text, history: [], lang } }));
  hop('🤖', `Claude (${chat.model}): ${chat.reply}  (${chatMs} ms, Claude ${chat.ms} ms)`);

  step = `translate en-IN → ${lang}`;
  const [outRes, outMs] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: chat.reply, from: 'en-IN', to: lang } }));
  hop('🌐', `${step}: ${outRes.text}  (${outMs} ms, Sarvam ${outRes.ms} ms)`);

  step = 'Sarvam TTS';
  const [wav, ttsMs] = await timed(() => api('/dev/tts', { method: 'POST', json: { text: outRes.text, lang }, raw: true }));
  hop('🔊', `Sarvam TTS → ${wav.length} bytes, about ${wavSeconds(wav).toFixed(1)} s audio (${ttsMs} ms): Surya would speak now`);
  if (wav.length <= 44) { ok = false; hop('✗', 'TTS returned no audio'); }

  console.log(`\n  steps: translate in ${inMs} ms · Claude ${chatMs} ms · translate out ${outMs} ms · TTS ${ttsMs} ms`
    + ` = ${inMs + chatMs + outMs + ttsMs} ms until Surya could start speaking`);
} catch (e) {
  ok = false;
  hop('✗', `failed at "${step}": ${e.message}`);
}
console.log(ok ? '\nCHAT E2E: OK' : '\nCHAT E2E: FAILED');
process.exit(ok ? 0 : 1);
