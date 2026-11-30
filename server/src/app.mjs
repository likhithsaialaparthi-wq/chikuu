// Builds the HTTP + WebSocket server. Kept free of process-level side effects so tests can start it on any port.
import { EventEmitter } from 'node:events';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkAuth, RateLimiter } from './auth.mjs';
import { HttpError, sendError, sendJson } from './http.mjs';
import { handlePlan } from './plan.mjs';
import { devStt, devTranslate, devTranslit, devTts } from './dev_routes.mjs';
import { devChat } from './chat.mjs';
import { attachSttProxy } from './stt_proxy.mjs';
import { createTalk } from './talk.mjs';
import { isLoopbackBind } from './config.mjs';
import { isStaticPath, serveStatic, staticRoots } from './static.mjs';
import { serveLibrary } from './library.mjs';
import { createRelay } from './relay.mjs';
import { isTvPath, serveTvWeb } from './tv_web.mjs';
import { isSitePath, serveSite } from './site.mjs';
import { log } from './log.mjs';

export const VERSION = '0.1.0';
const SERVER_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

export function createApp({ config, anthropic = null }) {
  const limiter = new RateLimiter(config.rateLimitPerMin);
  const ctx = { config, anthropic };
  const talk = createTalk({ config, anthropic });
  // Dev routes only while listening on this laptop alone (config.mjs refuses CHIKUU_DEV_ROUTES=1 otherwise, too).
  const devRoutes = config.devRoutes && isLoopbackBind(config.host);

  const routes = new Map([
    ['GET /health', async (_req, res) => sendJson(res, 200, {
      ok: true,
      service: 'chikuu-server',
      version: VERSION,
      sarvam: Boolean(config.sarvamKey),
      claude: Boolean(anthropic),
      devRoutes,
      talk: Boolean(config.appKey && config.talkSecret),
    })],
    ['POST /plan', (req, res) => handlePlan(req, res, ctx)],
    // Wispr Flow (LLD §12): added once Wispr access is approved and the token API is confirmed.
    ['POST /voice-token', async () => {
      throw new HttpError(501, 'not_configured', 'Wispr Flow access is not set up yet; the parent plan uses Sarvam for now');
    }],
    // Live talk (talk.mjs): their own auth (app key / install token), not the dev token.
    ['POST /talk/register', (req, res) => talk.register(req, res)],
    ['POST /talk/reply', (req, res) => talk.reply(req, res)],
    ['POST /talk/tts', (req, res) => talk.tts(req, res)],
  ]);
  if (devRoutes) {
    routes.set('POST /dev/tts', (req, res) => devTts(req, res, ctx));
    routes.set('POST /dev/stt', (req, res, url) => devStt(req, res, ctx, url));
    routes.set('POST /dev/translit', (req, res) => devTranslit(req, res, ctx));
    routes.set('POST /dev/translate', (req, res) => devTranslate(req, res, ctx));
    routes.set('POST /dev/chat', (req, res) => devChat(req, res, ctx));
  }
  const PUBLIC = new Set(['GET /health']);
  const OWN_AUTH = new Set(['POST /talk/register', 'POST /talk/reply', 'POST /talk/tts']);
  const roots = staticRoots(SERVER_DIR);

  const server = http.createServer(async (req, res) => {
    const t0 = Date.now();
    const url = new URL(req.url, 'http://local');
    const key = `${req.method} ${url.pathname}`;
    let status = 200;
    try {
      // The content library is public static files (no child data), like the S3/CDN copy it becomes later.
      if ((req.method === 'GET' || req.method === 'HEAD') && url.pathname.startsWith('/library/')) {
        await serveLibrary(req, res, url, config.libraryDir);
        return;
      }
      // The TV app's web build, opened in the TV browser: public, like the library.
      if ((req.method === 'GET' || req.method === 'HEAD') && isTvPath(url.pathname)) {
        await serveTvWeb(req, res, url, config.tvWebDir);
        return;
      }
      // The public web demo page at / and the 3D friend pages it shows.
      if ((req.method === 'GET' || req.method === 'HEAD') && isSitePath(url.pathname)) {
        await serveSite(req, res, url, { siteDir: config.siteDir, friendsDir: config.friendsDir });
        return;
      }
      // Chikuu Lab (dev only): static files for loopback clients, no token (see static.mjs).
      if (devRoutes && req.method === 'GET' && isStaticPath(url.pathname)) {
        await serveStatic(req, res, url, { config, roots });
        return;
      }
      const handler = routes.get(key);
      if (!handler) throw new HttpError(404, 'not_found', `No route for ${key}`);
      if (!PUBLIC.has(key) && !OWN_AUTH.has(key)) limiter.hit(checkAuth(req, config));
      await handler(req, res, url);
    } catch (e) {
      status = e instanceof HttpError ? e.status : 500;
      sendError(res, e);
    } finally {
      if (key !== 'GET /health') log.info('http', { route: key, status, ms: Date.now() - t0 });
    }
  });

  // One upgrade listener routes /relay to the relay; everything else goes to the stt-proxy's own listener
  // (which answers 404 for paths it does not know).
  const relay = createRelay();
  const sttUpgrades = new EventEmitter();
  attachSttProxy(sttUpgrades, { config, limiter, authorize: talk.wsAuthorize, meter: talk.meter });
  server.on('upgrade', (req, socket, head) => {
    if (new URL(req.url, 'http://local').pathname === '/relay') relay.handleUpgrade(req, socket, head);
    else sttUpgrades.emit('upgrade', req, socket, head);
  });
  server.on('close', () => relay.close());
  return server;
}
