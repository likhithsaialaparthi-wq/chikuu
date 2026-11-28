// Voice loop without the app: a Telugu/Hindi WAV (or typed text) in → Surya's spoken reply WAV out, through the running
// backend's dev routes (same code as Chikuu Lab mode D): Sarvam STT → translate → Claude as Surya → translate back → TTS.
// Prints every step with its timing. Keys stay in server/.env; nothing secret is printed.
//
//   node tools/voice_loop.mjs --wav child.wav [--lang te-IN] [--out reply.wav] [--play]
//   node tools/voice_loop.mjs --text "నీకు ఏ పండు ఇష్టం?" [--lang hi-IN] [--out reply.wav] [--play]
//   node tools/voice_loop.mjs --chat            (keeps asking for typed lines; the conversation is remembered)
// Needs the backend running (start.sh / Chikuu Lab.sh). Set CHIKUU_URL to use another port.
import fs from 'node:fs';
import readline from 'node:readline/promises';
import { execFile } from 'node:child_process';
import { api, parseArgs } from './_common.mjs';

const { flags } = parseArgs();
const lang = typeof flags.lang === 'string' ? flags.lang : 'te-IN';
const out = typeof flags.out === 'string' ? flags.out : 'reply.wav';
const history = [];

const timed = async (fn) => { const t = Date.now(); const r = await fn(); return [r, Date.now() - t]; };

function play(file) {
  if (process.platform !== 'win32') return console.log(`  (play ${file} yourself)`);
  const ps = `(New-Object Media.SoundPlayer '${file.replace(/'/g, "''")}').PlaySync()`;
  return new Promise((r) => execFile('powershell.exe', ['-NoProfile', '-Command', ps], () => r()));
}

async function turn({ wav, text }) {
  const steps = {};
  let heard = text;
  if (wav) {
    const [stt, ms] = await timed(() => api(`/dev/stt?${new URLSearchParams({ lang, mode: 'codemix' })}`,
      { method: 'POST', body: fs.readFileSync(wav), headers: { 'content-type': 'audio/wav' } }));
    heard = stt.transcript || '';
    steps.stt = ms;
    console.log(`  🎤 Sarvam STT (${ms} ms): ${heard || '(nothing heard)'}`);
    if (!heard) return;
  }
  const [en, msIn] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: heard, from: lang, to: 'en-IN' } }));
  steps.translateIn = msIn;
  console.log(`  🌐 → English (${msIn} ms): ${en.text}`);
  const [chat, msC] = await timed(() => api('/dev/chat', { method: 'POST', json: { text: en.text, original: heard, history, lang } }));
  steps.claude = msC;
  console.log(`  🤖 Claude ${chat.model} (${msC} ms): ${chat.reply}`);
  const [back, msOut] = await timed(() => api('/dev/translate', { method: 'POST', json: { input: chat.reply, from: 'en-IN', to: lang } }));
  steps.translateOut = msOut;
  console.log(`  🌐 → ${lang} (${msOut} ms): ${back.text}`);
  const [audio, msT] = await timed(() => api('/dev/tts', { method: 'POST', json: { text: back.text, lang }, raw: true }));
  steps.tts = msT;
  fs.writeFileSync(out, audio);
  history.push({ role: 'user', content: en.text }, { role: 'assistant', content: chat.reply });
  const total = Object.values(steps).reduce((a, b) => a + b, 0);
  console.log(`  🔊 Sarvam TTS (${msT} ms): ${audio.length} bytes → ${out}`);
  console.log(`  ⏱  ${Object.entries(steps).map(([k, v]) => `${k} ${v}`).join(' · ')} = ${total} ms`);
  if (flags.play || flags.chat) await play(out);
}

try {
  if (flags.chat) {
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
    console.log(`Chat with Surya (${lang}). Type a line, empty line to quit.`);
    for (;;) {
      const line = (await rl.question('🧒 ')).trim();
      if (!line) break;
      await turn({ text: line });
    }
    rl.close();
  } else if (typeof flags.wav === 'string') {
    await turn({ wav: flags.wav });
  } else if (typeof flags.text === 'string') {
    await turn({ text: flags.text });
  } else {
    console.log('Usage: node tools/voice_loop.mjs --wav file.wav | --text "..." | --chat  [--lang te-IN|hi-IN] [--out reply.wav] [--play]');
    process.exit(2);
  }
} catch (e) {
  console.error(`✗ ${e.message}`);
  process.exit(1);
}
