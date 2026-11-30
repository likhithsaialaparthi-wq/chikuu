// Settings come from environment variables, usually loaded from .env (see .env.example).
import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const LANGS = ['te-IN', 'hi-IN', 'kn-IN', 'en-IN'];
export const STT_MODES = ['transcribe', 'codemix', 'translit', 'translate', 'verbatim'];
export const TTS_SAMPLE_RATES = [8000, 16000, 22050, 24000, 32000, 44100, 48000];
export const DEFAULT_SPEAKERS = {
  'te-IN': 'kavitha_te_conversation',
  'hi-IN': 'simran_hi_assistant',
  'kn-IN': 'chaitra_kn_conversation',   // bulbul:v4-flash Kannada voices: chaitra/chetan _kn_conversation, chaitra/suchitra _kn_narration
  'en-IN': 'simran_en_customer',
};

/** Reads KEY=VALUE lines from a .env file. Existing environment variables win. */
export function loadDotEnv(path, env = process.env) {
  if (!existsSync(path)) return false;
  for (const raw of readFileSync(path, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq < 1) continue;
    const key = line.slice(0, eq).trim();
    let value = line.slice(eq + 1).trim();
    if ((value.startsWith('"') && value.endsWith('"')) || (value.startsWith("'") && value.endsWith("'"))) {
      value = value.slice(1, -1);
    }
    if (env[key] === undefined || env[key] === '') env[key] = value;
  }
  return true;
}

function int(value, fallback) {
  const n = Number.parseInt(value ?? '', 10);
  return Number.isFinite(n) ? n : fallback;
}

/** True when the server is bound to this machine only (dev routes are allowed only then). */
export function isLoopbackBind(host) {
  return /^(localhost|::1|\[::1\]|127(\.\d{1,3}){3})$/i.test(String(host || ''));
}

export function loadConfig(env = process.env) {
  const host = env.HOST || '0.0.0.0';
  const devAsked = env.CHIKUU_DEV_ROUTES === '1';
  return {
    port: int(env.PORT, 8787),
    host,
    devToken: env.CHIKUU_DEV_TOKEN || '',
    sarvamKey: env.SARVAM_API_KEY || '',
    sarvamBase: (env.SARVAM_BASE_URL || 'https://api.sarvam.ai').replace(/\/+$/, ''),
    sarvamWsUrl: env.SARVAM_WS_URL || 'wss://api.sarvam.ai/speech-to-text-realtime/ws',
    sttModel: env.CHIKUU_STT_MODEL || 'saaras:v4',
    ttsModel: env.CHIKUU_TTS_MODEL || 'bulbul:v4-flash',
    anthropicKey: env.ANTHROPIC_API_KEY || '',
    planModel: env.CHIKUU_PLAN_MODEL || 'claude-haiku-5-5',
    planTimeoutMs: int(env.CHIKUU_PLAN_TIMEOUT_MS, 4000),   // measured 1.1–3 s from India (first call slowest), 28 Nov
    chatModel: env.CHIKUU_CHAT_MODEL || 'claude-haiku-5-5',
    chatTimeoutMs: int(env.CHIKUU_CHAT_TIMEOUT_MS, 6000),
    translateModel: env.CHIKUU_TRANSLATE_MODEL || 'mayura:v1',
    // Dev routes are off unless CHIKUU_DEV_ROUTES=1, and never while the server listens beyond this laptop.
    devRoutes: devAsked && isLoopbackBind(host),
    devRoutesRefused: devAsked && !isLoopbackBind(host),
    rateLimitPerMin: int(env.CHIKUU_RATE_LIMIT, 60),
    maxTurnSec: int(env.CHIKUU_MAX_TURN_SEC, 60),
    // Live talk (talk.mjs). Secrets are read here only; never logged.
    appKey: env.CHIKUU_APP_KEY || '',
    talkSecret: env.CHIKUU_TALK_SECRET || '',
    talkRevoked: (env.CHIKUU_TALK_REVOKED || '').split(',').map((s) => s.trim()).filter(Boolean),
    talkRevokedFile: env.CHIKUU_TALK_REVOKED_FILE || '',
    talkRatePerMin: int(env.CHIKUU_TALK_RATE, 20),
    sttDailyMinutes: int(env.CHIKUU_STT_DAILY_MINUTES, 30),
    // Folder written by studio/library_build.py, served at /library/* (content/LIBRARY-API.md).
    libraryDir: env.CHIKUU_LIBRARY_DIR || fileURLToPath(new URL('../../library', import.meta.url)),
    // The TV app's Flutter web build, served at /tv/ (README "Relay and web TV").
    // The public web demo page served at / (server/site) and the 3D friend pages it embeds.
    siteDir: env.SITE_DIR || fileURLToPath(new URL('../site', import.meta.url)),
    friendsDir: env.FRIENDS_DIR || fileURLToPath(new URL('../../apps/tv/assets/friends3d', import.meta.url)),
    tvWebDir: env.TV_WEB_DIR || fileURLToPath(new URL('../../apps/tv/build/web', import.meta.url)),
  };
}
