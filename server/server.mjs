// Starts the Chikuu backend: node server.mjs (or start.cmd)
import { randomBytes } from 'node:crypto';
import { networkInterfaces } from 'node:os';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { loadConfig, loadDotEnv } from './src/config.mjs';
import { createApp, VERSION } from './src/app.mjs';
import { makeAnthropic } from './src/plan.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
loadDotEnv(path.join(here, '.env'));
const config = loadConfig();
if (config.devRoutesRefused) {
  console.warn(`CHIKUU_DEV_ROUTES=1 ignored: dev routes run only when HOST is 127.0.0.1 (HOST is ${config.host}).`);
}

if (!config.devToken) {
  // No .env (for example a fresh `docker compose up`): the public pages still work. The phone-only routes get a
  // random one-off token, so nobody can use them until CHIKUU_DEV_TOKEN is set (setup.cmd writes one).
  config.devToken = randomBytes(24).toString('hex');
  console.log('CHIKUU_DEV_TOKEN is not set: phone routes are locked with a one-off token (set it in .env to pair the phone).');
}

const app = createApp({ config, anthropic: makeAnthropic(config) });
app.listen(config.port, config.host, () => {
  const lan = Object.values(networkInterfaces()).flat()
    .filter((a) => a && a.family === 'IPv4' && !a.internal).map((a) => a.address);
  console.log(`Chikuu backend ${VERSION} is running.`);
  console.log(`  On this laptop:      http://127.0.0.1:${config.port}/health`);
  for (const ip of lan) console.log(`  From the phone (LAN): http://${ip}:${config.port}`);
  console.log(`  Web demo:            http://127.0.0.1:${config.port}/`);
  console.log(`  Sarvam key: ${config.sarvamKey ? 'set' : 'not set (voice features show "key not set")'}`);
  console.log(`  Claude key: ${config.anthropicKey ? 'set' : 'not set (only /plan needs it)'}`);
  console.log(`  Dev routes: ${config.devRoutes ? 'on' : 'off'}`);
  console.log('Press Ctrl+C to stop.');
});
