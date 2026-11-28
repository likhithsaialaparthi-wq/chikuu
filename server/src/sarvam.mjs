// Sarvam AI client. Endpoints and fields checked against docs.sarvam.ai on 28 Nov 2026
// (see 06-VOICE-MODEL-CHECK.md and LLD §6.3). The key never leaves this server.
import { HttpError } from './http.mjs';

/** Map an upstream HTTP status to our error (LLD §12 codes). */
export function errorForStatus(status, detail = '') {
  const suffix = detail ? `: ${detail}` : '';
  if (status === 401 || status === 403) return new HttpError(502, 'auth', `Sarvam rejected the API key${suffix}`);
  if (status === 402) return new HttpError(402, 'quota', `Sarvam credit is used up${suffix}`);
  if (status === 429) return new HttpError(429, 'rate_limit', `Sarvam rate limit reached${suffix}`);
  if (status >= 400 && status < 500) return new HttpError(400, 'bad_request', `Sarvam did not accept the request${suffix}`);
  return new HttpError(502, 'upstream', `Sarvam had a problem (${status})${suffix}`);
}

/** Speech error kinds the phone understands (LLD §6.2). */
export function speechKindForStatus(status) {
  if (status === 401 || status === 403) return 'auth';
  if (status === 402) return 'quota';
  if (status === 429) return 'rateLimit';
  return 'server';
}

function requireKey(cfg) {
  if (!cfg.sarvamKey) throw new HttpError(501, 'not_configured', 'SARVAM_API_KEY is not set in .env');
}

async function call(cfg, path, init, timeoutMs) {
  requireKey(cfg);
  let res;
  try {
    res = await fetch(cfg.sarvamBase + path, {
      ...init,
      headers: { 'api-subscription-key': cfg.sarvamKey, ...(init.headers || {}) },
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (e) {
    if (e?.name === 'TimeoutError') throw new HttpError(504, 'timeout', 'Sarvam took too long to answer');
    throw new HttpError(502, 'upstream', 'Could not reach Sarvam (check the internet connection)');
  }
  if (!res.ok) {
    let detail = '';
    try {
      detail = (await res.text()).slice(0, 300);
    } catch { /* ignore */ }
    throw errorForStatus(res.status, detail);
  }
  return res.json();
}

/** Text → WAV bytes. */
export async function textToSpeech(cfg, { text, lang, speaker, model, sampleRate }) {
  const j = await call(cfg, '/text-to-speech', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      text,
      language_code: lang,
      model: model || cfg.ttsModel,
      speaker,
      speech_sample_rate: sampleRate,
      output_audio_codec: 'wav',
    }),
  }, 20_000);
  if (!Array.isArray(j.audios) || j.audios.length === 0) {
    throw new HttpError(502, 'upstream', 'Sarvam returned no audio');
  }
  // The docs say to join the array before decoding.
  return Buffer.from(j.audios.join(''), 'base64');
}

/** Audio file → transcript (REST, best for clips under 30 s). */
export async function speechToText(cfg, { audio, contentType, filename, lang, mode, keyterms }) {
  const form = new FormData();
  form.append('file', new Blob([audio], { type: contentType }), filename);
  form.append('model', cfg.sttModel);
  form.append('mode', mode);
  form.append('language_code', lang);
  if (keyterms?.length) form.append('keyterms', JSON.stringify(keyterms));
  const j = await call(cfg, '/speech-to-text', { method: 'POST', body: form }, 30_000);
  return { transcript: j.transcript ?? '', languageCode: j.language_code ?? null };
}

/** Script ↔ roman letters, e.g. ఏనుగు → enugu. */
export async function transliterate(cfg, { input, from, to }) {
  const j = await call(cfg, '/transliterate', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ input, source_language_code: from, target_language_code: to }),
  }, 10_000);
  return j.transliterated_text ?? '';
}

/**
 * Text → text in another language. mayura:v1 with mode "modern-colloquial" (everyday spoken style; mayura is the
 * only Sarvam translate model with colloquial/code-mixed modes; sarvam-translate:v1 is formal-only).
 * speaker_gender "Female" matches the default TTS voices (kavitha / simran), so Hindi verb forms agree with the voice.
 */
export const TRANSLATE_MODES = ['formal', 'modern-colloquial', 'classic-colloquial', 'code-mixed'];   // mayura:v1 only

export async function translate(cfg, { input, from, to, mode = 'modern-colloquial' }) {
  const model = cfg.translateModel;
  const j = await call(cfg, '/translate', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({
      input,
      source_language_code: from,
      target_language_code: to,
      model,
      ...(model === 'mayura:v1' ? { mode } : {}),
      speaker_gender: 'Female',
      numerals_format: 'international',
    }),
  }, 10_000);
  return j.translated_text ?? '';
}

/** URL for Sarvam realtime speech-to-text (auth goes in a header, never the URL). */
export function realtimeUrl(cfg, { lang, mode, endpointing, keyterms, silenceMs, streamType }) {
  const u = new URL(cfg.sarvamWsUrl);
  u.searchParams.set('language_code', lang);
  u.searchParams.set('model', cfg.sttModel);
  u.searchParams.set('mode', mode);
  u.searchParams.set('stream_type', streamType);
  u.searchParams.set('endpointing', endpointing);
  u.searchParams.set('sample_rate', '16000');
  u.searchParams.set('encoding', 'linear16');
  if (keyterms?.length) u.searchParams.set('keyterms', JSON.stringify(keyterms));
  if (endpointing === 'vad') u.searchParams.set('silence_duration_ms', String(silenceMs));
  return u.toString();
}
