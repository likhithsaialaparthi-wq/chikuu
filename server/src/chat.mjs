// POST /dev/chat (dev only, Chikuu Lab mode D): a free conversation with Surya.
// The child's words arrive already translated to English; Claude answers in English as Surya and the lab translates
// the reply back to Telugu/Hindi. Claude Haiku 5.5, thinking off, effort low, short timeout, no retries (like /plan).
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

const LANG_NAMES = { 'te-IN': 'Telugu', 'hi-IN': 'Hindi', 'en-IN': 'English' };
export const MAX_HISTORY = 10;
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
  return { text, lang, history: recent };
}

export async function devChat(req, res, { config, anthropic }) {
  const input = validate(await readJson(req));
  if (!anthropic) throw new HttpError(501, 'not_configured', 'ANTHROPIC_API_KEY is not set in .env');

  const system = `${CHAT_SYSTEM} The child speaks ${LANG_NAMES[input.lang]}; you see their words translated into English.`;
  const t0 = Date.now();
  let resp;
  try {
    resp = await anthropic.messages.create({
      model: config.chatModel,
      max_tokens: 200,
      thinking: { type: 'disabled' },
      output_config: { effort: 'low' },
      system,
      messages: [...input.history, { role: 'user', content: input.text }],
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
  const reply = (resp.content ?? []).filter((b) => b.type === 'text').map((b) => b.text).join(' ').trim();
  if (!reply) throw new HttpError(502, 'upstream', 'Claude returned no text');

  log.info('dev_chat', {
    model: config.chatModel, ms, history: input.history.length, stop: resp.stop_reason,
    inTokens: resp.usage?.input_tokens, outTokens: resp.usage?.output_tokens,
  });
  sendJson(res, 200, { reply, ms, model: config.chatModel });
}
