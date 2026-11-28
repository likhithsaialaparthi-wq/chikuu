// POST /dev/chat (dev only, Chikuu Lab mode D): a free conversation with Surya.
// The child's words arrive already translated to English (plus the original). By default Claude answers in English
// and the lab translates the reply back to Telugu/Hindi. With reply: "native" Claude answers in the child's language
// directly, so the translate-back step is skipped (an A/B switch, 10-CLAUDE-SARVAM-SPLIT.md question 2).
// Claude Haiku 5.5, thinking off, effort low, short timeout, no retries (like /plan).
import Anthropic from '@anthropic-ai/sdk';
import { HttpError, readJson, requireString, sendJson } from './http.mjs';
import { LANGS } from './config.mjs';
import { log } from './log.mjs';

export const CHAT_SYSTEM = [
  'You are Surya, a warm, playful plush bunny friend talking by voice with a young Indian child aged 3 to 8.',
  'Reply in 1 or 2 short, simple sentences (at most about 25 words) that are easy to translate into Telugu or Hindi.',
  'No emojis, no markdown, no lists. Often end with a simple question to keep the child talking.',
  'Always stay child-safe. Never ask for personal details such as address, school, phone number or full name.',
  'If the child asks about something scary or unsafe, gently change the subject and suggest asking a grown-up.',
  'You cannot see or touch anything.',
].join(' ');

const LANG_NAMES = { 'te-IN': 'Telugu', 'hi-IN': 'Hindi', 'kn-IN': 'Kannada', 'en-IN': 'English' };
export const MAX_HISTORY = 10;
export const REPLY_MODES = ['en', 'native'];
const SPEAKER_LABEL = /^(surya|సూర్య|सूर्य|ಸೂರ್ಯ)\s*[:：]\s*/i;
// Telugu and Hindi script take several times more tokens than English for the same words.
export const MAX_TOKENS = { en: 200, native: 600 };
export const MAX_CONTENT = 500;

function validate(body) {
  const text = requireString(body, 'text', { max: MAX_CONTENT });
  const lang = requireString(body, 'lang', { oneOf: LANGS });
  const history = body.history ?? [];
  const ok = Array.isArray(history) && history.length <= 200 && history.every((m) =>
    m && (m.role === 'user' || m.role === 'assistant') && typeof m.content === 'string' && m.content.trim() !== '');
  if (!ok) throw new HttpError(400, 'bad_request', 'history: up to 200 items of {role: "user"|"assistant", content: text}');
  // Last 10 messages, each cut to 500 characters; the conversation must start with the child (a user turn).
  const recent = history.slice(-MAX_HISTORY).map((m) => ({ role: m.role, content: m.content.slice(0, MAX_CONTENT) }));
  while (recent.length && recent[0].role !== 'user') recent.shift();
  const original = body.original == null ? null : requireString(body, 'original', { max: MAX_CONTENT });
  const reply = body.reply == null ? 'en' : requireString(body, 'reply', { oneOf: REPLY_MODES });
  return { text, lang, history: recent, original, reply };
}

/** The child's turn as Claude sees it: the transcript in their own language (when sent) plus Sarvam's English. */
export function childTurn({ text, lang, original }) {
  if (!original) return text;
  return `The child said (${LANG_NAMES[lang]}, speech-to-text): "${original}"\n`
    + `Machine translation to English (may contain mistakes): "${text}"`;
}

/** The system prompt: the shared Surya rules plus which language to read and to answer in. */
export function chatSystem({ lang, reply }) {
  const name = LANG_NAMES[lang];
  const heard = ` The child speaks ${name}. You get their words as transcribed by speech-to-text plus a machine`
    + ` translation into English; trust the original ${name} where the translation looks wrong.`;
  if (reply === 'native' && lang !== 'en-IN') {
    return `${CHAT_SYSTEM}${heard} Reply in everyday spoken ${name}, the way a friendly older child talks to a small`
      + ` child, written in ${name} script. Common English words that Indian children use (like ball, school, colour)`
      + ' may stay in English. It is read aloud by a text-to-speech voice, so write only words to be spoken,'
      + ' never your name or a label before them.';
  }
  return `${CHAT_SYSTEM}${heard} Always reply in simple English only (it is translated back for the child).`;
}

export async function devChat(req, res, { config, anthropic }) {
  const input = validate(await readJson(req));
  if (!anthropic) throw new HttpError(501, 'not_configured', 'ANTHROPIC_API_KEY is not set in .env');

  const system = chatSystem(input);
  const t0 = Date.now();
  let resp;
  try {
    resp = await anthropic.messages.create({
      model: config.chatModel,
      max_tokens: MAX_TOKENS[input.reply],
      thinking: { type: 'disabled' },
      output_config: { effort: 'low' },
      system,
      messages: [...input.history, { role: 'user', content: childTurn(input) }],
    }, { timeout: config.chatTimeoutMs });
  } catch (e) {
    if (e instanceof Anthropic.APIConnectionTimeoutError) throw new HttpError(504, 'timeout', 'Surya (Claude) took too long to answer');
    if (e instanceof Anthropic.RateLimitError) throw new HttpError(429, 'rate_limit', 'Claude is busy; try again');
    if (e instanceof Anthropic.AuthenticationError) throw new HttpError(502, 'auth', 'Claude rejected the API key');
    if (e instanceof Anthropic.APIError) throw new HttpError(502, 'upstream', `Claude failed (${e.status ?? 'network'})`);
    throw e;
  }
  const ms = Date.now() - t0;

  if (resp.stop_reason === 'refusal') {
    log.warn('chat_refusal', { ms });
    throw new HttpError(502, 'refusal', 'Claude declined to answer');
  }
  // A leading "Surya:" label would be read aloud, so it is removed.
  const reply = (resp.content ?? []).filter((b) => b.type === 'text').map((b) => b.text).join(' ').trim()
    .replace(SPEAKER_LABEL, '').trim();
  if (!reply) throw new HttpError(502, 'upstream', 'Claude returned no text');

  log.info('dev_chat', {
    model: config.chatModel, ms, reply: input.reply, history: input.history.length, stop: resp.stop_reason,
    inTokens: resp.usage?.input_tokens, outTokens: resp.usage?.output_tokens,
  });
  sendJson(res, 200, { reply, replyLang: input.reply === 'native' ? input.lang : 'en-IN', ms, model: config.chatModel });
}
