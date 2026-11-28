// Probe the mode D chain from SPEECH, step by step, printing the exact data at each hop:
// Telugu sentence → Sarvam TTS (stands in for the child's voice) → Sarvam STT (same settings as the lab mic: codemix)
// → Sarvam translate → Claude /dev/chat. Usage: CHIKUU_URL=http://127.0.0.1:8799 node tools/chat_speech_probe.mjs
import { api } from './_common.mjs';

const LANG = 'te-IN';
const SENTENCES = [
  'నీకు ఏ పండు ఇష్టం?',
  'నా పేరు చిన్ను, నేను స్కూల్ కి వెళ్తాను',
  'ఈ రోజు నాకు ఒక కథ చెప్పు',
  'ఏనుగు ఎంత పెద్దగా ఉంటుంది?',
];

for (const s of SENTENCES) {
  console.log(`\n=== said: ${s}`);
  const wav = await api('/dev/tts', { method: 'POST', json: { text: s, lang: LANG, sampleRate: 16000 }, raw: true });
  for (const mode of ['codemix', 'transcribe', 'translate']) {
    const q = new URLSearchParams({ lang: LANG, mode });
    const stt = await api(`/dev/stt?${q}`, { method: 'POST', body: wav, headers: { 'content-type': 'audio/wav' } });
    console.log(`  STT ${mode.padEnd(10)} → ${JSON.stringify(stt.transcript)}`);
    if (mode === 'translate') continue;
    const tr = await api('/dev/translate', { method: 'POST', json: { input: stt.transcript, from: LANG, to: 'en-IN' } });
    console.log(`  translate (${mode}) → ${JSON.stringify(tr.text)}`);
    if (mode === 'codemix') {
      const chat = await api('/dev/chat', { method: 'POST', json: { text: tr.text, history: [], lang: LANG } });
      console.log(`  Claude (${chat.model}) → ${JSON.stringify(chat.reply)}`);
    }
  }
}
