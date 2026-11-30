// Starts the Chikuu backend: node server.mjs (or start.cmd)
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
  console.error('CHIKUU_DEV_TOKEN is missing. Run setup.cmd first (it creates .env with a token).');
  process.exit(1);
}

const app = createApp({ config, anthropic: makeAnthropic(config) });
app.listen(config.port, config.host, () => {
  const lan = Object.values(networkInterfaces()).flat()
    .filter((a) => a && a.family === 'IPv4' && !a.internal).map((a) => a.address);
  console.log(`Chikuu backend ${VERSION} is running.`);
  console.log(`  On this laptop:      http://127.0.0.1:${config.port}/health`);
  for (const ip of lan) console.log(`  From the phone (LAN): http://${ip}:${config.port}`);
  console.log(`  Sarvam key: ${config.sarvamKey ? 'set' : 'MISSING (add SARVAM_API_KEY to .env)'}`);
  console.log(`  Claude key: ${config.anthropicKey ? 'set' : 'not set (only /plan needs it)'}`);
  console.log(`  Dev routes: ${config.devRoutes ? 'on' : 'off'}`);
  console.log('Press Ctrl+C to stop.');
});
