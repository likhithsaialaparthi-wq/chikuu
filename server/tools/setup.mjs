// Creates .env from .env.example with a fresh random dev token (only if .env doesn't exist yet).
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { randomBytes } from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const envPath = path.join(dir, '.env');
if (existsSync(envPath)) {
  console.log('.env already exists; leaving it as it is.');
} else {
  const token = randomBytes(24).toString('base64url');
  const text = readFileSync(path.join(dir, '.env.example'), 'utf8').replace(/^CHIKUU_DEV_TOKEN=.*$/m, `CHIKUU_DEV_TOKEN=${token}`);
  writeFileSync(envPath, text, 'utf8');
  console.log('Created .env with a new dev token.');
}
console.log('Next: paste your SARVAM_API_KEY (and ANTHROPIC_API_KEY if you have one) into .env, save, close Notepad.');
