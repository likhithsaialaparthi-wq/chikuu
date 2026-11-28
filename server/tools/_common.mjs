// Shared helpers for the shell tools: settings, calling the local server, simple flags, WAV reading.
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { loadConfig, loadDotEnv } from '../src/config.mjs';

export const serverDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
loadDotEnv(path.join(serverDir, '.env'));
export const config = loadConfig();
export const baseUrl = process.env.CHIKUU_URL || `http://127.0.0.1:${config.port}`;
export const wsBaseUrl = baseUrl.replace(/^http/, 'ws');
export const authHeader = { authorization: `Bearer ${config.devToken}` };

/** Sample lines (kept in this UTF-8 file so the Windows console can't garble the script). */
export const SAMPLES = {
  'te-IN': 'ఏనుగు. ఏనుగు. ఇప్పుడు నువ్వు చెప్పు!',
  'hi-IN': 'हाथी. हाथी. अब तुम बोलो!',
  'kn-IN': 'ಆನೆ. ಆನೆ. ಈಗ ನೀನು ಹೇಳು!',
  'en-IN': 'Elephant. Elephant. Now you say it!',
};
export const SAMPLE_WORD = { 'te-IN': 'ఏనుగు', 'hi-IN': 'हाथी', 'kn-IN': 'ಆನೆ', 'en-IN': 'elephant' };

export const CATEGORIES = [
  { id: 'fruits', names: ['fruits', 'fruit', 'pandlu', 'పండ్లు', 'phal', 'फल'] },
  { id: 'animals', names: ['animals', 'jantuvulu', 'జంతువులు', 'janwar', 'जानवर'] },
];

/** --name value / --flag parsing; everything else is positional. */
export function parseArgs(argv = process.argv.slice(2)) {
  const flags = {};
  const pos = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const name = a.slice(2);
      const next = argv[i + 1];
      if (next !== undefined && !next.startsWith('--')) {
        flags[name] = next;
        i++;
      } else {
        flags[name] = true;
      }
    } else {
      pos.push(a);
    }
  }
  return { flags, pos };
}

export function fail(message) {
  console.error(`\n  ✗ ${message}\n`);
  process.exit(1);
}

export async function api(pathname, { method = 'GET', json, body, headers = {}, raw = false } = {}) {
  let res;
  try {
    res = await fetch(baseUrl + pathname, {
      method,
      headers: { ...authHeader, ...(json ? { 'content-type': 'application/json' } : {}), ...headers },
      body: json ? JSON.stringify(json) : body,
    });
  } catch {
    fail(`Can't reach the backend at ${baseUrl}. Start it first with start.cmd (in another window).`);
  }
  if (!res.ok) {
    let msg = `${res.status}`;
    try {
      const j = await res.json();
      msg = `${res.status} ${j.error?.code}: ${j.error?.message}`;
    } catch { /* ignore */ }
    throw new Error(msg);
  }
  return raw ? Buffer.from(await res.arrayBuffer()) : res.json();
}

/** Script → roman letters through the backend, so the result is readable in any console. */
export async function roman(text, lang) {
  if (!text || lang === 'en-IN' || /^[\x00-\x7F]*$/.test(text)) return text;
  try {
    return (await api('/dev/translit', { method: 'POST', json: { input: text.slice(0, 1000), from: lang, to: 'en-IN' } })).text;
  } catch {
    return '(could not convert to roman letters)';
  }
}

/** Reads a WAV file's format and PCM data. */
export function parseWav(buf) {
  if (buf.length < 12 || buf.toString('ascii', 0, 4) !== 'RIFF' || buf.toString('ascii', 8, 12) !== 'WAVE') {
    throw new Error('Not a WAV file');
  }
  let off = 12;
  let fmt = null;
  let data = null;
  while (off + 8 <= buf.length) {
    const id = buf.toString('ascii', off, off + 4);
    let size = buf.readUInt32LE(off + 4);
    const start = off + 8;
    if (id === 'data' && (size === 0 || size === 0xffffffff || start + size > buf.length)) size = buf.length - start; // streamed WAVs
    if (id === 'fmt ') {
      fmt = {
        format: buf.readUInt16LE(start),
        channels: buf.readUInt16LE(start + 2),
        sampleRate: buf.readUInt32LE(start + 4),
        bits: buf.readUInt16LE(start + 14),
      };
    } else if (id === 'data') {
      data = buf.subarray(start, start + size);
    }
    off = start + size + (size % 2);
  }
  if (!fmt || !data) throw new Error('WAV file has no fmt or data section');
  return { ...fmt, data };
}

export function describeWav(w) {
  return `${w.sampleRate} Hz, ${w.channels} channel(s), ${w.bits}-bit, ${(w.data.length / (w.sampleRate * w.channels * (w.bits / 8))).toFixed(2)} s`;
}
