// POST /plan (LLD §10 step 5, §13.1): the fallback when the phone's plain rules can't read the parent's plan.
// Claude Haiku 5.5, thinking off, effort low, one fixed schema, 1.8 s timeout, no retries.
// Only the parent's words go to Claude. Never the child's speech, names or audio.
import Anthropic from '@anthropic-ai/sdk';
import { HttpError, readJson, requireString, sendJson } from './http.mjs';
import { LANGS } from './config.mjs';
import { log } from './log.mjs';

export const PLAN_SCHEMA = {
  type: 'object',
  properties: {
    categoryIds: { type: 'array', items: { type: 'string' } },
    minutes: { anyOf: [{ type: 'integer' }, { type: 'null' }] },
    confident: { type: 'boolean' },
  },
  required: ['categoryIds', 'minutes', 'confident'],
  additionalProperties: false,
};

export const PLAN_SYSTEM = [
  'You read a parent\'s spoken plan for a children\'s word game and pick which word categories they want today.',
  'The parent may speak Telugu, Hindi, English or a mix, in native script or roman letters, and the transcript may contain recognition mistakes.',
  'Use only category ids from the list you are given. Pick every category the parent asked for, and none they did not.',
  'Set minutes to the session length if the parent said one (for example "10 minutes", "padi nimishalu", "das minute"), otherwise null.',
  'Set confident to false if you are unsure, if nothing matches, or if the request is not a plan.',
].join(' ');

function validate(body) {
  const lang = requireString(body, 'lang', { oneOf: LANGS });
  const transcript = requireString(body, 'transcript', { max: 500 });
  const cats = body?.categories;
  const ok = Array.isArray(cats) && cats.length >= 1 && cats.length <= 30 && cats.every((c) =>
    c && typeof c.id === 'string' && c.id.length > 0 && c.id.length <= 40
    && Array.isArray(c.names) && c.names.length >= 1 && c.names.length <= 20
    && c.names.every((n) => typeof n === 'string' && n.length > 0 && n.length <= 40));
  if (!ok) throw new HttpError(400, 'bad_request', 'categories: 1–30 items of {id, names[1–20]}');
  return { lang, transcript, categories: cats.map((c) => ({ id: c.id, names: c.names })) };
}

function fallback(res, reason, latencyMs) {
  sendJson(res, 200, { categoryIds: [], minutes: null, confident: false, fallback: reason, latencyMs });
}

export function makeAnthropic(config) {
  if (!config.anthropicKey) return null;
  return new Anthropic({ apiKey: config.anthropicKey, timeout: config.planTimeoutMs, maxRetries: 0 });
}

export async function handlePlan(req, res, { config, anthropic }) {
  const input = validate(await readJson(req));
  if (!anthropic) throw new HttpError(501, 'not_configured', 'ANTHROPIC_API_KEY is not set in .env');

  const t0 = Date.now();
  let resp;
  try {
    resp = await anthropic.messages.create({
      model: config.planModel,
      max_tokens: 256,
      thinking: { type: 'disabled' },
      output_config: { effort: 'low', format: { type: 'json_schema', schema: PLAN_SCHEMA } },
      system: PLAN_SYSTEM,
      messages: [{ role: 'user', content: JSON.stringify(input) }],
    });
  } catch (e) {
    if (e instanceof Anthropic.APIConnectionTimeoutError) throw new HttpError(504, 'timeout', 'The plan helper took too long');
    if (e instanceof Anthropic.RateLimitError) throw new HttpError(429, 'rate_limit', 'The plan helper is busy; try again');
    if (e instanceof Anthropic.AuthenticationError) throw new HttpError(502, 'auth', 'Claude rejected the API key');
    if (e instanceof Anthropic.APIError) throw new HttpError(502, 'upstream', `The plan helper failed (${e.status ?? 'network'})`);
    throw e;
  }
  const latencyMs = Date.now() - t0;

  if (resp.stop_reason === 'refusal' || resp.stop_reason === 'max_tokens') {
    log.warn('plan_fallback', { reason: resp.stop_reason, ms: latencyMs });
    fallback(res, resp.stop_reason, latencyMs);
    return;
  }
  const text = resp.content?.find((b) => b.type === 'text')?.text;
  let parsed;
  try {
    parsed = JSON.parse(text ?? '');
  } catch {
    log.warn('plan_fallback', { reason: 'unparseable', ms: latencyMs });
    fallback(res, 'unparseable', latencyMs);
    return;
  }
  const allowed = new Set(input.categories.map((c) => c.id));
  const categoryIds = [...new Set(Array.isArray(parsed.categoryIds) ? parsed.categoryIds : [])].filter((id) => allowed.has(id));
  const minutes = Number.isInteger(parsed.minutes) && parsed.minutes >= 1 && parsed.minutes <= 60 ? parsed.minutes : null;
  const confident = parsed.confident === true && categoryIds.length > 0;

  log.info('plan', {
    model: config.planModel, ms: latencyMs, categories: categoryIds.length, confident,
    inTokens: resp.usage?.input_tokens, outTokens: resp.usage?.output_tokens,
  });
  sendJson(res, 200, { categoryIds, minutes, confident, latencyMs });
}
