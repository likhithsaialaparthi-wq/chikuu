// Touch play and repeat-after-me for the in-app 3D friends (added to every page by
// tools3d/make_app_3d.py). Our own design in the style of virtual-pet apps.
//
//  tap high (head)       -> hello (a happy wave)
//  tap low (tummy)       -> surprised (a little jump)
//  rub back and forth    -> cheer (giggles); dragging turns the friend (it faces front otherwise)
//  fast swipe            -> a full spin
//  nobody touches 25 s   -> sleepy; the next touch wakes the friend with a hello
//  the child speaks      -> the friend listens, then says it back in a higher, faster voice
//
// Voice stays on the phone: no network, no AI, nothing saved. The microphone is opened after
// the first touch (browsers need a gesture to start audio).
(function () {
  'use strict';
  const stage = document.getElementById('stage') || document.body;

  // ---- moods: the page's own buttons (Surya, Vennela) or window.chikuuMood (simple models) ----
  function mood(name) {
    if (typeof window.chikuuMood === 'function') return window.chikuuMood(name);
    const b = document.querySelector('[data-mood="' + name + '"]');
    if (b) b.click();
  }
  function talkFor(seconds) {
    if (typeof window.chikuuTalk === 'function') return window.chikuuTalk(seconds);
    const b = document.getElementById('b-talk');
    if (!b) return;
    const end = performance.now() + seconds * 1000;
    (function again() { if (performance.now() < end) { b.click(); setTimeout(again, 2000); } })();
  }
  function spin() {
    if (typeof window.chikuuSpin === 'function') return window.chikuuSpin();
    mood('cheer');
  }
  let calmTimer = 0;
  function moodThenCalm(name, ms) {
    mood(name);
    clearTimeout(calmTimer);
    calmTimer = setTimeout(() => mood(window.chikuuMood ? 'calm' : 'neutral'), ms || 2500);
  }

  // ---- face front; turn only when the child drags (pages with a "Turning" button start turning) ----
  (function faceFront(tries) {
    const turn = document.getElementById('b-turn'), front = document.querySelector('[data-view="0"]');
    // the page's own script wires its buttons later (module scripts run after this one)
    if (!turn || !front || !turn.onclick || !front.onclick) { if (tries < 80) setTimeout(() => faceFront(tries + 1), 250); return; }
    if (turn.classList.contains('on')) turn.click();
    front.click();
  })(0);

  // ---- sleep when left alone ----
  let asleep = false, idleTimer = 0;
  function poked() {
    clearTimeout(idleTimer);
    idleTimer = setTimeout(() => { asleep = true; mood('sleepy'); }, 25000);
    if (asleep) { asleep = false; moodThenCalm('hello', 2500); return true; }
    return false;
  }
  poked();

  // ---- gestures ----
  let down = null, path = [];
  stage.addEventListener('pointerdown', (e) => {
    startMic();
    down = { x: e.clientX, y: e.clientY, t: performance.now() };
    path = [{ x: e.clientX, t: down.t }];
  }, { passive: true });
  stage.addEventListener('pointermove', (e) => {
    if (down) path.push({ x: e.clientX, t: performance.now() });
  }, { passive: true });
  stage.addEventListener('pointerup', (e) => {
    if (!down) return;
    const woke = poked();
    const dt = performance.now() - down.t;
    const dx = e.clientX - down.x, dy = e.clientY - down.y, dist = Math.hypot(dx, dy);
    // direction changes along x = rubbing
    let turns = 0, last = 0;
    for (let i = 1; i < path.length; i++) {
      const d = Math.sign(path[i].x - path[i - 1].x);
      if (d && last && d !== last) turns++;
      if (d) last = d;
    }
    down = null;
    if (woke) return;
    if (turns >= 3) { moodThenCalm('cheer', 3000); return; }
    if (dist > stage.clientWidth * 0.35 && dt < 350) { spin(); return; }
    if (dist < 12 && dt < 400) {
      const r = stage.getBoundingClientRect();
      const high = (e.clientY - r.top) / r.height < 0.45;
      moodThenCalm(high ? 'hello' : 'surprised', 2200);
    }
  }, { passive: true });

  // ---- repeat after me ----
  let ctx = null, listening = false, playing = false;
  async function startMic() {
    if (ctx) { if (ctx.state === 'suspended') ctx.resume(); return; }
    try {
      ctx = new (window.AudioContext || window.webkitAudioContext)();
      const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
      const src = ctx.createMediaStreamSource(stream);
      const proc = ctx.createScriptProcessor(2048, 1, 1);
      src.connect(proc);
      const sink = ctx.createGain(); sink.gain.value = 0; proc.connect(sink); sink.connect(ctx.destination);
      let chunks = [], loud = 0, quietSince = 0, startAt = 0;
      const ON = 0.035, OFF = 0.018, MAX_S = 6;
      proc.onaudioprocess = (ev) => {
        if (playing) return;
        const x = ev.inputBuffer.getChannelData(0);
        let s = 0; for (let i = 0; i < x.length; i++) s += x[i] * x[i];
        const rms = Math.sqrt(s / x.length), now = ctx.currentTime;
        if (!listening) {
          if (rms > ON) { loud++; if (loud >= 2) { listening = true; chunks = []; startAt = now; quietSince = 0; poked(); mood('neutral'); } }
          else loud = 0;
          return;
        }
        chunks.push(new Float32Array(x));
        if (rms < OFF) { if (!quietSince) quietSince = now; } else quietSince = 0;
        if ((quietSince && now - quietSince > 0.8) || now - startAt > MAX_S) {
          listening = false; loud = 0;
          if (now - startAt > 0.5) sayBack(chunks);
        }
      };
    } catch (err) {
      ctx = ctx || { state: 'closed', resume() {} }; // no microphone: touch play still works
    }
  }
  function sayBack(chunks) {
    const n = chunks.reduce((a, c) => a + c.length, 0);
    const buf = ctx.createBuffer(1, n, ctx.sampleRate);
    const data = buf.getChannelData(0);
    let o = 0; for (const c of chunks) { data.set(c, o); o += c.length; }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    src.playbackRate.value = 1.45; // higher and faster: the friend's funny voice
    const gain = ctx.createGain(); gain.gain.value = 1.6;
    src.connect(gain); gain.connect(ctx.destination);
    playing = true;
    talkFor(buf.duration / 1.45 + 0.2);
    src.onended = () => { setTimeout(() => { playing = false; }, 300); };
    src.start();
  }
})();
