// Dev-only routes for testing from the shell and for the content studio.
// Turn them off with CHIKUU_DEV_ROUTES=0. They must not exist in the deployed backend (LLD §13.4: live TTS
// may only speak signed, approved lines).
import { HttpError, readBody, readJson, requireString, sendJson } from './http.mjs';
import { DEFAULT_SPEAKERS, LANGS, STT_MODES, TTS_SAMPLE_RATES } from './config.mjs';
import { speechToText, textToSpeech, translate, TRANSLATE_MODES, transliterate } from './sarvam.mjs';
import { log } from './log.mjs';

const AUDIO_TYPES = {
  'audio/wav': 'audio.wav', 'audio/x-wav': 'audio.wav', 'audio/wave': 'audio.wav',
  'audio/mpeg': 'audio.mp3', 'audio/mp3': 'audio.mp3',
  'audio/mp4': 'audio.m4a', 'audio/x-m4a': 'audio.m4a', 'audio/m4a': 'audio.m4a', 'audio/aac': 'audio.aac',
  'audio/ogg': 'audio.ogg', 'audio/opus': 'audio.opus', 'audio/webm': 'audio.webm', 'audio/flac': 'audio.flac',
};

// POST /dev/tts  {text, lang, speaker?, sampleRate?}  →  audio/wav
export async function devTts(req, res, { config }) {
  const body = await readJson(req);
  const text = requireString(body, 'text', { max: 500 });
  const lang = requireString(body, 'lang', { oneOf: LANGS });
  const speaker = body.speaker === undefined ? DEFAULT_SPEAKERS[lang] : requireString(body, 'speaker', { max: 64 });
  const sampleRate = body.sampleRate ?? 16000;
  if (!TTS_SAMPLE_RATES.includes(sampleRate)) {
    throw new HttpError(400, 'bad_request', `sampleRate must be one of ${TTS_SAMPLE_RATES.join(', ')}`);
  }
  const t0 = Date.now();
  const wav = await textToSpeech(config, { text, lang, speaker, sampleRate });
  log.info('dev_tts', { lang, speaker, chars: text.length, bytes: wav.length, ms: Date.now() - t0 });
  res.writeHead(200, { 'content-type': 'audio/wav', 'content-length': wav.length });
  res.end(wav);
}

// POST /dev/stt?lang=te-IN&mode=codemix&keyterms=["enugu"]   body: the audio file bytes
export async function devStt(req, res, { config }, url) {
  const lang = url.searchParams.get('lang') || 'te-IN';
  if (!LANGS.includes(lang)) throw new HttpError(400, 'bad_request', `lang must be one of ${LANGS.join(', ')}`);
  const mode = url.searchParams.get('mode') || 'codemix';
  if (!STT_MODES.includes(mode)) throw new HttpError(400, 'bad_request', `mode must be one of ${STT_MODES.join(', ')}`);
  let keyterms = [];
  if (url.searchParams.get('keyterms')) {
    try {
      keyterms = JSON.parse(url.searchParams.get('keyterms'));
    } catch {
      throw new HttpError(400, 'bad_request', 'keyterms must be a JSON array');
    }
  }
  const contentType = String(req.headers['content-type'] || '').split(';')[0].trim().toLowerCase();
  const filename = AUDIO_TYPES[contentType];
  if (!filename) throw new HttpError(400, 'bad_request', `Content-Type must be an audio type (${Object.keys(AUDIO_TYPES).join(', ')})`);
  const audio = await readBody(req, 10 * 1024 * 1024);
  if (audio.length === 0) throw new HttpError(400, 'bad_request', 'No audio in the body');
  const t0 = Date.now();
  const out = await speechToText(config, { audio, contentType, filename, lang, mode, keyterms });
  const latencyMs = Date.now() - t0;
  log.info('dev_stt', { lang, mode, bytes: audio.length, ms: latencyMs, empty: out.transcript === '' });
  sendJson(res, 200, { ...out, latencyMs });
}

// POST /dev/translit  {input, from, to}
export async function devTranslit(req, res, { config }) {
  const body = await readJson(req);
  const input = requireString(body, 'input', { max: 1000 });
  const from = requireString(body, 'from', { oneOf: LANGS });
  const to = requireString(body, 'to', { oneOf: LANGS });
  const text = await transliterate(config, { input, from, to });
  sendJson(res, 200, { text });
}

// POST /dev/translate  {input, from, to, mode?}  →  {text, ms}   (Lab mode D; studio drafts of new languages)
// mode: formal | modern-colloquial (default) | classic-colloquial | code-mixed
export async function devTranslate(req, res, { config }) {
  const body = await readJson(req);
  const input = requireString(body, 'input', { max: 1000 }); // mayura:v1 limit
  const from = requireString(body, 'from', { oneOf: LANGS });
  const to = requireString(body, 'to', { oneOf: LANGS });
  const mode = body.mode == null ? undefined : requireString(body, 'mode', { oneOf: TRANSLATE_MODES });
  if (from === to) throw new HttpError(400, 'bad_request', '"from" and "to" must be different languages');
  const t0 = Date.now();
  const text = await translate(config, { input, from, to, mode });
  const ms = Date.now() - t0;
  log.info('dev_translate', { from, to, chars: input.length, ms });
  sendJson(res, 200, { text, ms });
}
