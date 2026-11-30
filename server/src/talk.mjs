// Live talk: the child speaks, a friend answers in its own voice.
//   POST /talk/register  X-App-Key            {installId}                          → {token, exp}
//   POST /talk/reply     Bearer install token {friendId, lang, age, text, history, scrub?} → {reply, lang, flagged, reason?, lineId?, sig, exp}
//   POST /talk/tts       Bearer install token {friendId, lang, text, sig, exp}     → audio/wav
// Safety (talk_safety.mjs): nicknames and personal details are removed before Claude; distress and topics-to-avoid words
// get an approved line and no Claude call; Claude's reply is checked and replaced when it fails. TTS speaks only
// text this server signed. Logs hold timings, flags and counts only: never the child's words, the reply or nicknames.
import { createHash, timingSafeEqual } from 'node:crypto';
import { checkWsAuth, RateLimiter } from './auth.mjs';
import { HttpError, readJson, requireString, sendJson } from './http.mjs';
import { errorForStatus } from './sarvam.mjs';
import { log } from './log.mjs';
import {
  bearerOf, checkInstall, DailyMeter, INSTALL_ID, issueInstallToken, MIN_SECRET, readInstallToken, requireSecret, Revocations,
  signReply, verifyReply, WindowLimiter, wsTokenOf,
} from './install_tokens.mjs';
import { FRIEND_IDS, personaSystem, TALK_LANGS, TTS_SAMPLE_RATE, voiceFor } from './personas.mjs';
import { approvedLine, blockedTopic, isDistress, replyProblem, scrubPatterns, scrubText } from './talk_safety.mjs';

export const MAX_TEXT = 300;
export const MAX_HISTORY = 10;
export const HISTORY_GRACE_SEC = 60 * 60;   // a signed friend turn stays usable as context for an hour after its exp
const REGISTER_PER_IP_HOUR = 10;
const REGISTER_PER_INSTALL_HOUR = 10;
const REPLY_SCHEMA = {
  type: 'object',
  properties: { reply: { type: 'string' }, flagged: { type: 'boolean' } },
  required: ['reply', 'flagged'],
  additionalProperties: false,
};

const digest = (s) => createHash('sha256').update(String(s), 'utf8').digest();

function validateReply(body) {
  const friendId = requireString(body, 'friendId', { oneOf: FRIEND_IDS });
  const lang = requireString(body, 'lang', { oneOf: TALK_LANGS });
  const age = body?.age;
  if (!Number.isInteger(age) || age < 3 || age > 8) throw new HttpError(400, 'bad_request', '"age" must be a whole number 3–8');
  const text = requireString(body, 'text', { max: MAX_TEXT });
  const history = body.history ?? [];
  const okHistory = Array.isArray(history) && history.length <= MAX_HISTORY && history.every((m) => m
    && (m.role === 'user' || m.role === 'friend') && typeof m.text === 'string' && m.text.length <= MAX_TEXT
    && (m.sig === undefined || m.sig === null || typeof m.sig === 'string'));
  if (!okHistory) throw new HttpError(400, 'bad_request', `history: up to ${MAX_HISTORY} items of {role: "user"|"friend", text, sig?}`);
  const scrub = body.scrub ?? [];
  if (!Array.isArray(scrub) || scrub.length > 20 || !scrub.every((s) => typeof s === 'string' && s.length <= 40)) {
    throw new HttpError(400, 'bad_request', 'scrub: up to 20 strings of at most 40 characters');
  }
  return { friendId, lang, age, text, history, scrub };
}

/** Sarvam TTS with the friend's speaker, pitch, pace and loudness. */
async function speak(config, { text, lang, voice }) {
  if (!config.sarvamKey) throw new HttpError(501, 'not_configured', 'SARVAM_API_KEY is not set in .env');
  let res;
  try {
    res = await fetch(`${config.sarvamBase}/text-to-speech`, {
      method: 'POST',
      headers: { 'api-subscription-key': config.sarvamKey, 'content-type': 'application/json' },
      body: JSON.stringify({
        text, language_code: `${lang}-IN`, model: config.ttsModel, speaker: voice.speaker,
        pitch: voice.pitch, pace: voice.pace, loudness: voice.loudness,
        speech_sample_rate: TTS_SAMPLE_RATE, output_audio_codec: 'wav',
      }),
      signal: AbortSignal.timeout(20_000),
    });
  } catch (e) {
    if (e?.name === 'TimeoutError') throw new HttpError(504, 'timeout', 'Sarvam took too long to answer');
    throw new HttpError(502, 'upstream', 'Could not reach Sarvam (check the internet connection)');
  }
  if (!res.ok) throw errorForStatus(res.status);
  const j = await res.json();
  if (!Array.isArray(j.audios) || j.audios.length === 0) throw new HttpError(502, 'upstream', 'Sarvam returned no audio');
  return Buffer.from(j.audios.join(''), 'base64');
}

// The phone swaps the nickname for {child}; if Claude echoes it back, use a neutral word instead.
const NEUTRAL_NAME = { en: 'friend', te: 'నేస్తం', kn: 'ಗೆಳೆಯ', hi: 'दोस्त' };
function withoutChildToken(text, lang) {
  return text.replace(/\{child\}/gi, NEUTRAL_NAME[lang] ?? 'friend').replace(/ {2,}/g, ' ').replace(/ +([,.!?;:])/g, '$1').trim();
}

/** First x-forwarded-for hop (set by the reverse proxy), else the socket address (same rule as relay.mjs). */
function clientIp(req) {
  const fwd = req.headers['x-forwarded-for'];
  const first = typeof fwd === 'string' ? fwd.split(',')[0].trim() : '';
  return first || req.socket?.remoteAddress || '';
}

export function createTalk({ config, anthropic }) {
  const revocations = new Revocations(config);
  const perIp = new WindowLimiter(REGISTER_PER_IP_HOUR, 3600_000);
  const perInstallRegister = new WindowLimiter(REGISTER_PER_INSTALL_HOUR, 3600_000);
  const perInstall = new RateLimiter(config.talkRatePerMin);
  const meter = new DailyMeter(config.sttDailyMinutes);

  function authInstall(req) {
    const caller = checkInstall(bearerOf(req), config, revocations);
    perInstall.hit(caller);
    return caller;
  }

  async function register(req, res) {
    const ip = clientIp(req) || 'unknown';
    if (!perIp.hit(ip)) throw new HttpError(429, 'rate_limit', 'Too many sign-ups from this network; try later');
    if (!config.appKey) throw new HttpError(501, 'not_configured', 'CHIKUU_APP_KEY is not set');
    const secret = requireSecret(config);
    const key = String(req.headers['x-app-key'] || '');
    if (!key || !timingSafeEqual(digest(key), digest(config.appKey))) throw new HttpError(401, 'auth', 'App key is not valid');
    const body = await readJson(req, 1024);
    const installId = body?.installId;
    if (typeof installId !== 'string' || !INSTALL_ID.test(installId)) {
      throw new HttpError(400, 'bad_request', '"installId" must be 8–64 letters, digits, "-" or "_"');
    }
    if (!perInstallRegister.hit(installId)) throw new HttpError(429, 'rate_limit', 'Too many sign-ups for this install; try later');
    if (revocations.has(installId)) throw new HttpError(403, 'forbidden', 'This install is blocked');
    log.info('talk_register', {});
    sendJson(res, 200, issueInstallToken(secret, installId));
  }

  async function reply(req, res) {
    const t0 = Date.now();
    authInstall(req);
    const secret = requireSecret(config);
    const input = validateReply(await readJson(req, 16 * 1024));
    const { friendId, lang } = input;
    const patterns = scrubPatterns(input.scrub);
    const stats = { history: input.history.length, dropped: 0 };

    const answer = (out) => {
      const { sig, exp } = signReply(secret, lang, out.reply);
      log.info('talk_reply', {
        ms: Date.now() - t0, friendId, lang, flagged: out.flagged, reason: out.reason ?? null, lineId: out.lineId ?? null,
        ...stats,
      });
      sendJson(res, 200, { ...out, lang, sig, exp });
    };
    const line = (lineId, reason, flagged = false) => answer({ reply: approvedLine(lineId, friendId, lang), flagged, reason, lineId });

    // The child's own words, checked before anything else (raw, so scrubbing can't hide a hit).
    if (isDistress(input.text)) return line('tell_grownup', 'distress', true);
    const topic = blockedTopic(input.text);
    if (topic) return line('redirect_play', `topic_${topic}`);

    // History: friend turns only with a valid sig from this server; child turns that hit the lists are left out.
    const messages = [];
    for (const m of input.history) {
      if (m.role === 'friend') {
        if (!verifyReply(secret, { lang, text: m.text, sig: m.sig }, { graceSec: HISTORY_GRACE_SEC })) { stats.dropped += 1; continue; }
        messages.push({ role: 'assistant', content: JSON.stringify({ reply: m.text, flagged: false }) });
      } else {
        const t = scrubText(m.text, patterns);
        if (!t || isDistress(m.text) || blockedTopic(m.text)) { stats.dropped += 1; continue; }
        messages.push({ role: 'user', content: t });
      }
    }
    while (messages.length && messages[0].role !== 'user') messages.shift();
    const text = scrubText(input.text, patterns);
    if (!text) return line('say_again', 'empty');
    if (!anthropic) throw new HttpError(501, 'not_configured', 'ANTHROPIC_API_KEY is not set in .env');
    messages.push({ role: 'user', content: text });

    const c0 = Date.now();
    let resp;
    try {
      resp = await anthropic.messages.create({
        model: config.chatModel,
        max_tokens: 400,
        thinking: { type: 'disabled' },
        output_config: { effort: 'low', format: { type: 'json_schema', schema: REPLY_SCHEMA } },
        system: personaSystem(friendId, input),
        messages,
      }, { timeout: config.chatTimeoutMs });
    } catch (e) {
      stats.claudeMs = Date.now() - c0;
      stats.error = e?.status ?? e?.name ?? 'error';
      return line('say_again', 'unavailable');
    }
    stats.claudeMs = Date.now() - c0;
    stats.inTokens = resp.usage?.input_tokens;
    stats.outTokens = resp.usage?.output_tokens;
    if (resp.stop_reason === 'refusal') return line('redirect_play', 'refusal');
    if (resp.stop_reason === 'max_tokens') return line('say_again', 'max_tokens');
    let parsed;
    try {
      parsed = JSON.parse(resp.content?.find((b) => b.type === 'text')?.text ?? '');
    } catch {
      return line('say_again', 'unparseable');
    }
    if (parsed?.flagged === true) return line('tell_grownup', 'model_flag', true);
    const said = typeof parsed?.reply === 'string' ? withoutChildToken(parsed.reply.normalize('NFC'), lang) : '';
    const problem = replyProblem(said);
    if (problem) return line(problem === 'empty' ? 'say_again' : 'lets_play', problem);
    return answer({ reply: said, flagged: false });
  }

  async function tts(req, res) {
    authInstall(req);
    const secret = requireSecret(config);
    const body = await readJson(req, 4 * 1024);
    const friendId = requireString(body, 'friendId', { oneOf: FRIEND_IDS });
    const lang = requireString(body, 'lang', { oneOf: TALK_LANGS });
    const text = requireString(body, 'text', { max: 500 });
    const sig = requireString(body, 'sig', { max: 100 });
    if (!Number.isInteger(body.exp)) throw new HttpError(400, 'bad_request', '"exp" must be a whole number');
    if (!verifyReply(secret, { lang, text, sig, exp: body.exp })) {
      throw new HttpError(401, 'bad_sig', 'This line was not signed by the server, or its signature has expired');
    }
    const t0 = Date.now();
    const wav = await speak(config, { text, lang, voice: voiceFor(friendId, lang) });
    log.info('talk_tts', { friendId, lang, chars: text.length, bytes: wav.length, ms: Date.now() - t0 });
    res.writeHead(200, { 'content-type': 'audio/wav', 'content-length': wav.length });
    res.end(wav);
  }

  /** stt-proxy auth: an install token (not revoked) or, as before, the dev token. */
  function wsAuthorize(req) {
    const token = wsTokenOf(req);
    const iid = token && config.talkSecret.length >= MIN_SECRET ? readInstallToken(config.talkSecret, token) : null;
    if (iid) {
      if (revocations.has(iid)) throw new HttpError(401, 'auth', 'Install token is not valid');
      return `install:${iid}`;
    }
    return checkWsAuth(req, config);
  }

  return { register, reply, tts, wsAuthorize, meter };
}
