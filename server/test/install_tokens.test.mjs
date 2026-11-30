import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, rmSync, utimesSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DailyMeter, Revocations, WindowLimiter } from '../src/install_tokens.mjs';

test('WindowLimiter: filling up evicts expired windows, not everyone', () => {
  const l = new WindowLimiter(2, 1000, 3);
  l.hit('old1', 0); l.hit('old2', 0); l.hit('live', 900);
  assert.equal(l.hit('new', 1500), true);   // old1/old2 expired and go; 'live' stays
  assert.deepEqual([...l.windows.keys()].sort(), ['live', 'new']);
  l.hit('live', 1600);
  assert.equal(l.hit('live', 1700), false, 'live kept its count');
});

test('WindowLimiter: when nothing has expired the oldest go, never all', () => {
  const l = new WindowLimiter(1, 10_000, 3);
  l.hit('a', 1); l.hit('b', 2); l.hit('c', 3);
  l.hit('d', 4);
  assert.equal(l.windows.size, 3);
  assert.equal(l.windows.has('a'), false);
  assert.equal(l.hit('c', 5), false, 'c still counted');
});

test('DailyMeter: days before today are dropped', () => {
  const m = new DailyMeter(1);
  const day1 = Date.UTC(2026, 10, 1, 6), day2 = Date.UTC(2026, 10, 2, 6);
  m.add('install:a', 10, day1); m.add('install:b', 10, day1);
  m.add('install:c', 10, day2);
  assert.deepEqual([...m.days.keys()], ['install:c']);
});

test('Revocations: the file is checked at most every 30 s', () => {
  const dir = mkdtempSync(join(tmpdir(), 'rev-'));
  try {
    const file = join(dir, 'revoked.txt');
    writeFileSync(file, 'bad-one\n');
    const r = new Revocations({ talkRevokedFile: file });
    assert.equal(r.has('bad-one', 1000), true);
    writeFileSync(file, 'bad-one\nbad-two\n');
    utimesSync(file, new Date(), new Date(Date.now() + 5000));
    assert.equal(r.has('bad-two', 20_000), false, 'inside 30 s: cached, no stat');
    assert.equal(r.has('bad-two', 32_000), true, 'after 30 s: re-read');
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
