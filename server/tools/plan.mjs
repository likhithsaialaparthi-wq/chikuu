// plan.cmd [what the parent said] [--lang en-IN]
// Asks the Claude plan helper which categories the parent meant. Default sentence: "Aaj sirf fruits, 10 minute".
import { api, CATEGORIES, fail, parseArgs } from './_common.mjs';

const { flags, pos } = parseArgs();
const transcript = pos.join(' ') || 'Aaj sirf fruits, 10 minute';
const lang = flags.lang || 'en-IN';
try {
  const r = await api('/plan', { method: 'POST', json: { lang, transcript, categories: CATEGORIES } });
  console.log(`  Parent said: "${transcript}"`);
  console.log(`  Plan: categories=${JSON.stringify(r.categoryIds)} minutes=${r.minutes} confident=${r.confident}${r.fallback ? ` fallback=${r.fallback}` : ''} (${r.latencyMs} ms)`);
} catch (e) {
  fail(`Plan failed: ${e.message}`);
}
