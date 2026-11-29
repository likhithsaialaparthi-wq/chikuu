// Relay protocol v1 (src/relay.mjs) over real sockets on an ephemeral port.
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import { WebSocket } from 'ws';
import { startApp } from './helpers.mjs';

let app;
const open = new Set();
let ipSeq = 0;
let idSeq = 0;
// Each test gets its own client IP (via x-forwarded-for) so the per-IP limits do not leak between tests.
const newIp = () => `203.0.113.${++ipSeq}`;
const newTvId = () => `tv-test-${String(++idSeq).padStart(4, '0')}`;

before(async () => { app = await startApp({}); });
after(async () => {
  for (const ws of open) ws.terminate();
  await app.close();
});

/** Opens /relay?<query>; collects raw text frames; `next(pred)` waits for one; `closed` resolves with the close. */
function connect(query, ip) {
  const ws = new WebSocket(`${app.ws}/relay?${query}`, { headers: { 'x-forwarded-for': `${ip}, 10.0.0.1` } });
  open.add(ws);
  const frames = []; // every frame received, for assertions
  const unread = []; // frames not yet taken by next()
  const waiters = [];
  ws.on('message', (d, isBinary) => {
    const text = d.toString('utf8');
    frames.push({ text, isBinary });
    const w = waiters.find((x) => x.pred(text));
    if (w) { waiters.splice(waiters.indexOf(w), 1); w.resolve(text); } else unread.push(text);
  });
  const next = (pred, ms = 3000) => new Promise((resolve, reject) => {
    const i = unread.findIndex(pred);
    if (i >= 0) return resolve(unread.splice(i, 1)[0]);
    waiters.push({ pred, resolve });
    setTimeout(() => reject(new Error(`timed out; got ${JSON.stringify(frames)}`)), ms);
  });
  const control = (name) => next((t) => JSON.parse(t).relay === name).then(JSON.parse);
  const closed = new Promise((resolve) => ws.on('close', (code, reason) => { open.delete(ws); resolve({ code, reason: String(reason) }); }));
  ws.on('error', () => {});
  return { ws, frames, next, control, closed, send: (s) => ws.send(s) };
}

async function tvWithCode(ip, id = newTvId()) {
  const tv = connect(`role=tv&id=${id}`, ip);
  const { code } = await tv.control('code');
  return { tv, id, code };
}

const PACKET_TV = '{"v":1, "t":"show","id":"p1","body":{"text":"ఏనుగు  🐘","n":1.50}}';
const PACKET_PHONE = '{ "v":1,"t":"say","id":"p2","body":{"lang":"te-IN"} }';

test('TV gets a 4-digit code; phone joins by code; packets pipe both ways verbatim', async () => {
  const ip = newIp();
  const { tv, id, code } = await tvWithCode(ip);
  assert.match(code, /^\d{4}$/);
  const phone = connect(`role=phone&code=${code}`, ip);
  assert.deepEqual(await phone.control('joined'), { relay: 'joined', id, code });
  await tv.control('phone-joined');
  tv.send(PACKET_TV);
  assert.equal(await phone.next((t) => t.includes('"p1"')), PACKET_TV);
  phone.send(PACKET_PHONE);
  assert.equal(await tv.next((t) => t.includes('"p2"')), PACKET_PHONE);
  // and as text frames, not binary
  tv.send(PACKET_TV);
  await phone.next((t) => t.includes('"p1"'));
  assert.ok(phone.frames.every((f) => !f.isBinary));
  tv.ws.close();
  await phone.closed;
});

test('codes are unique among connected TVs', async () => {
  const ip = newIp();
  const tvs = await Promise.all([1, 2, 3, 4, 5].map(() => tvWithCode(ip)));
  assert.equal(new Set(tvs.map((t) => t.code)).size, 5);
  for (const t of tvs) t.tv.ws.close();
  await Promise.all(tvs.map((t) => t.tv.closed));
});

test('frames sent before the other side exists are dropped', async () => {
  const ip = newIp();
  const { tv, code } = await tvWithCode(ip);
  tv.send('{"v":1,"t":"early","id":"e0","body":{}}');
  const phone = connect(`role=phone&code=${code}`, ip);
  await phone.control('joined');
  await tv.control('phone-joined');
  tv.send('{"v":1,"t":"late","id":"e1","body":{}}');
  await phone.next((t) => t.includes('"late"'));
  assert.ok(!phone.frames.some((f) => f.text.includes('"early"')));
  tv.ws.close();
  await phone.closed;
});

test('phone reconnects by id; a second phone replaces the first', async () => {
  const ip = newIp();
  const { tv, id, code } = await tvWithCode(ip);
  const first = connect(`role=phone&code=${code}`, ip);
  await first.control('joined');
  await tv.control('phone-joined');
  const second = connect(`role=phone&id=${id}`, ip);
  assert.deepEqual(await second.control('joined'), { relay: 'joined', id, code });
  await first.control('replaced');
  assert.equal((await first.closed).code, 4409);
  await tv.control('phone-joined');
  tv.send(PACKET_TV);
  assert.equal(await second.next((t) => t.includes('"p1"')), PACKET_TV);
  second.send(PACKET_PHONE);
  assert.equal(await tv.next((t) => t.includes('"p2"')), PACKET_PHONE);
  // the replaced phone's close did not tell the TV its phone left
  await new Promise((r) => setTimeout(r, 50));
  assert.ok(!tv.frames.some((f) => f.text.includes('phone-left')));
  tv.ws.close();
  await second.closed;
});

test('phone closes -> phone-left to the TV; TV closes -> tv-left to the phone, then close', async () => {
  const ip = newIp();
  const { tv, code } = await tvWithCode(ip);
  const phone = connect(`role=phone&code=${code}`, ip);
  await phone.control('joined');
  phone.ws.close();
  await tv.control('phone-left');

  const again = connect(`role=phone&code=${code}`, ip);
  await again.control('joined');
  tv.ws.close();
  await again.control('tv-left');
  assert.equal((await again.closed).code, 1000);
  // the TV is gone, so its code no longer works
  const late = connect(`role=phone&code=${code}`, ip);
  assert.equal((await late.control('error')).reason, 'no-tv');
});

test('a second TV with the same id replaces the first and keeps the code', async () => {
  const ip = newIp();
  const { tv: oldTv, id, code } = await tvWithCode(ip);
  const phone = connect(`role=phone&code=${code}`, ip);
  await phone.control('joined');
  const { tv: newTv, code: newCode } = await tvWithCode(ip, id);
  assert.equal(newCode, code);
  await oldTv.control('replaced');
  assert.equal((await oldTv.closed).code, 4409);
  await phone.control('tv-left');
  await phone.closed;
  const rejoin = connect(`role=phone&id=${id}`, ip);
  await rejoin.control('joined');
  await newTv.control('phone-joined');
  newTv.send(PACKET_TV);
  assert.equal(await rejoin.next((t) => t.includes('"p1"')), PACKET_TV);
  newTv.ws.close();
  await rejoin.closed;
});

test('unknown code -> no-tv and close 4404; malformed join -> bad-request and close 4400', async () => {
  const ip = newIp();
  const phone = connect('role=phone&code=0000', ip); // earlier tests closed all their TVs
  assert.deepEqual(await phone.control('error'), { relay: 'error', reason: 'no-tv' });
  assert.equal((await phone.closed).code, 4404);
  for (const q of ['role=phone&code=12a4', 'role=phone', 'role=phone&id=short', 'role=phone&code=1234&id=abcdefgh', 'role=fridge']) {
    const c = connect(q, ip);
    assert.equal((await c.control('error')).reason, 'bad-request', q);
    assert.equal((await c.closed).code, 4400, q);
  }
  const badTv = connect('role=tv&id=bad id!', ip);
  assert.equal((await badTv.control('error')).reason, 'bad-request');
  assert.equal((await badTv.closed).code, 4400);
});

test('11th failed join from one IP -> slow-down (even with a good code); other IPs unaffected', async () => {
  const ip = newIp();
  for (let i = 0; i < 10; i++) {
    const c = connect('role=phone&id=nobody-home-here', ip);
    assert.equal((await c.control('error')).reason, 'no-tv', `attempt ${i + 1}`);
    await c.closed;
  }
  const other = newIp();
  const { tv, code } = await tvWithCode(other);
  const blocked = connect(`role=phone&code=${code}`, ip);
  assert.deepEqual(await blocked.control('error'), { relay: 'error', reason: 'slow-down' });
  assert.equal((await blocked.closed).code, 4429);
  const fine = connect(`role=phone&code=${code}`, other);
  await fine.control('joined');
  tv.ws.close();
  await fine.closed;
});

test('21st TV connection from one IP within a minute -> slow-down', async () => {
  const ip = newIp();
  const tvs = [];
  for (let i = 0; i < 20; i++) tvs.push((await tvWithCode(ip)).tv);
  const extra = connect(`role=tv&id=${newTvId()}`, ip);
  assert.equal((await extra.control('error')).reason, 'slow-down');
  assert.equal((await extra.closed).code, 4429);
  for (const t of tvs) t.ws.close();
  await Promise.all(tvs.map((t) => t.closed));
});

test('frames over 16 KB close with 1009; binary frames close with 1003; 16 KB exactly passes', async () => {
  const ip = newIp();
  const { tv, code } = await tvWithCode(ip);
  const phone = connect(`role=phone&code=${code}`, ip);
  await phone.control('joined');
  const exact = `{"v":1,"t":"big","id":"x","body":"${'a'.repeat(16 * 1024 - 36)}"}`;
  assert.equal(Buffer.byteLength(exact), 16 * 1024);
  phone.send(exact);
  assert.equal(await tv.next((t) => t.includes('"big"')), exact);
  phone.send(`${exact} `);
  assert.equal((await phone.closed).code, 1009);
  await tv.control('phone-left');

  const binary = connect(`role=phone&code=${code}`, ip);
  await binary.control('joined');
  binary.ws.send(Buffer.from('{"v":1}'), { binary: true });
  assert.equal((await binary.closed).code, 1003);
  assert.ok(!tv.frames.some((f) => f.text === '{"v":1}'));
  tv.ws.close();
  await tv.closed;
});

test('other WebSocket paths still go to the stt-proxy handler', async () => {
  const ws = new WebSocket(`${app.ws}/nope`);
  const status = await new Promise((resolve) => {
    ws.on('unexpected-response', (_q, res) => resolve(res.statusCode));
    ws.on('open', () => resolve(101));
    ws.on('error', () => {});
  });
  assert.equal(status, 404);
});
