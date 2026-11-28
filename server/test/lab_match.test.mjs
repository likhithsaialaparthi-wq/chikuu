// The lab's simplified matcher (server/lab/match.js) against LLD §7.4–7.5 and content/words.json.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { matchHeard, phoneticKey, levenshtein, band } from '../lab/match.js';

const words = JSON.parse(readFileSync(new URL('../../content/words.json', import.meta.url), 'utf8'));
const word = (id) => words.find((w) => w.id === id);
const teKeys = (id) => [...word(id).te.keys, ...word(id).en.keys];

test('phonetic key follows LLD §7.4', () => {
  assert.equal(phoneticKey('yenugu'), 'enugu');
  assert.equal(phoneticKey('haathi'), 'hati');
  assert.equal(phoneticKey('machli'), 'macli');
  assert.equal(phoneticKey('cat'), 'kat');
  assert.equal(phoneticKey('draksha'), 'draks');
  assert.equal(phoneticKey('gaay'), 'ga');
  assert.equal(phoneticKey('gai'), 'gai');
  assert.equal(phoneticKey('maingo', { fromScript: true }), 'mengo');
  assert.equal(phoneticKey('phal'), 'fal');
});

test('every Latin alias in words.json keys to one of its precomputed keys', () => {
  for (const w of words) {
    for (const lang of ['te', 'hi', 'en']) {
      for (const alias of w[lang].aliases.filter((a) => /^[a-z ]+$/.test(a))) {
        assert.ok(w[lang].keys.includes(phoneticKey(alias.replace(/ /g, ''))), `${w.id}.${lang}: ${alias} → ${phoneticKey(alias)} not in ${w[lang].keys}`);
      }
    }
  }
});

test('bands and LLD §7.5 vectors that apply to the simplified matcher', () => {
  assert.equal(levenshtein('enuku', 'enugu'), 1);
  assert.equal(band(0, 5), 'high');
  assert.equal(band(2, 5), 'medium');
  assert.equal(band(3, 5), 'close');
  assert.equal(band(1, 3), 'close');
  assert.equal(band(2, 3), 'none');
  for (const heard of ['enugu', 'yenugu', 'e nu gu', 'elephant ante enugu', 'Enugu!']) {
    assert.equal(matchHeard(heard, teKeys('elephant')).band, 'high', heard);
  }
  assert.equal(matchHeard('enuku', teKeys('elephant')).band, 'medium');
  assert.equal(matchHeard('mamidi pandu', teKeys('mango')).band, 'high');
  assert.equal(matchHeard('', teKeys('mango')).band, 'empty');
  assert.equal(matchHeard('I want to go to the park now please', teKeys('elephant')).band, 'none');
  const m = matchHeard('enuku', teKeys('elephant'));
  assert.deepEqual([m.key, m.d, m.L, m.allowed], ['enugu', 1, 5, 2]);
});
