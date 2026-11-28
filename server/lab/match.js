// Chikuu Lab matcher: a SIMPLIFIED version of the phone's matcher (LLD §7), for the lab page and its tests.
// Differences from the phone: script is turned into roman letters by Sarvam (/dev/translit) instead of the
// offline tables of §7.3; no age guard (§7.2 step 8), no collision guard (step 9), no confidence (step 10).
// Same as the phone: tokens and spans of 1–3 adjacent tokens, the phonetic key of §7.4, Levenshtein against the
// word's precomputed keys, and the bands high / medium / close / none.

/** Phonetic key of one roman token (LLD §7.4). fromScript: the token came from Telugu/Devanagari letters. */
export function phoneticKey(token, { fromScript = false } = {}) {
  let k = String(token).toLowerCase().replace(/[^a-z]/g, '');
  // 1. ch → c, other c → k
  k = k.replace(/ch/g, 'C').replace(/c/g, 'k').replace(/C/g, 'c');
  // 2. ph → f, then drop aspiration h after k g c j t d p b
  k = k.replace(/ph/g, 'f').replace(/([kgcjtdpb])h/g, '$1');
  // 3. sh → s, z → j, w → v, q → k, x → ks
  k = k.replace(/sh/g, 's').replace(/z/g, 'j').replace(/w/g, 'v').replace(/q/g, 'k').replace(/x/g, 'ks');
  // 4. long vowels; ai/au only when they came from the letters ఐ/ऐ, ఔ/औ (never a Latin vowel pair)
  k = k.replace(/aa/g, 'a').replace(/ii/g, 'i').replace(/ee/g, 'e').replace(/uu/g, 'u').replace(/oo/g, 'o');
  if (fromScript) k = k.replace(/ai/g, 'e').replace(/au/g, 'o');
  // 5. double letters → single
  k = k.replace(/(.)\1+/g, '$1');
  // 6. word-initial ye → e
  k = k.replace(/^ye/, 'e');
  // 7. final y after a vowel; final a when the key is longer than 3 letters
  k = k.replace(/([aeiou])y$/, '$1');
  if (k.length > 3 && k.endsWith('a')) k = k.slice(0, -1);
  return k;
}

export function levenshtein(a, b) {
  if (a === b) return 0;
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    const cur = [i];
    for (let j = 1; j <= b.length; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length];
}

/** Allowed distance for a target key of length L: 0 for ≤ 3 letters, else floor(40 %). */
export const allowedFor = (L) => (L <= 3 ? 0 : Math.floor(0.4 * L));

export function band(d, L) {
  const allowed = allowedFor(L);
  if (d === 0) return 'high';
  if (d <= allowed) return 'medium';
  if (d <= allowed + 1) return 'close';
  return 'none';
}

export const isAscii = (s) => /^[\x00-\x7F]*$/.test(s);

/** Lower case, no punctuation or digits, single spaces (LLD §7.2 step 1). */
export function normalise(text) {
  return String(text || '').normalize('NFC').toLowerCase()
    .replace(/[\p{P}\p{S}\p{N}]+/gu, ' ').replace(/\s+/g, ' ').trim();
}

/**
 * roman: the heard text in roman letters (already transliterated when it was script).
 * keys: the target word's precomputed keys. Returns the best span/key with its numbers.
 */
export function matchHeard(roman, keys, { fromScript = false } = {}) {
  const tokens = normalise(roman).split(' ').filter(Boolean);
  if (tokens.length === 0) return { band: 'empty', tokens: [], spans: 0 };
  const tk = tokens.map((t) => phoneticKey(t, { fromScript }));
  const spans = [];
  for (let len = 1; len <= 3; len++) {
    for (let i = 0; i + len <= tk.length; i++) {
      spans.push({ text: tokens.slice(i, i + len).join(' '), key: tk.slice(i, i + len).join('') });
    }
  }
  const exactOnly = tokens.length > 4; // long sentences: only an exact single-token key counts (§7.2 step 5)
  let best = null;
  for (const s of spans) {
    if (exactOnly && s.text.includes(' ')) continue;
    for (const key of keys) {
      const d = levenshtein(s.key, key);
      if (!best || d < best.d) best = { span: s.text, spanKey: s.key, key, d, L: key.length, allowed: allowedFor(key.length) };
    }
  }
  if (!best) return { band: 'none', tokens: tk, spans: spans.length };
  let b = band(best.d, best.L);
  if (exactOnly && b !== 'high') b = 'none';
  return { band: b, ...best, tokens: tk, spans: spans.length };
}
