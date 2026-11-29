// Touch play, sounds and repeat-after-me for the in-app 3D friends (added to every page by
// tools3d/make_app_3d.py). Our own design in the style of virtual-pet apps.
//
//  tap high (head)       -> hello (a happy wave)            + a bright "pop-ding"
//  tap low (tummy)       -> surprised (a little jump)       + a springy "boing"
//  rub back and forth    -> cheer (giggles)                 + a giggle
//  fast swipe            -> a full spin                     + a "whoosh"
//  nobody touches 25 s   -> sleepy                          + soft snores; a touch wakes them with a yawn
//  the child speaks      -> the friend listens, then says it back in a higher, faster voice
//  talk button (kid app) -> hold the round mic button, speak, let go: the friend says it back
//
// Every sound is made here with Web Audio (no sound files). Voice stays on the phone: no network,
// no AI, nothing saved. Audio starts after the first touch (browsers need a gesture for sound).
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

  // ---- audio: one context, made on the first touch ----
  let ctx = null, master = null;
  let quietUntil = 0; // the microphone ignores our own sounds until this time
  function audio() {
    if (!ctx) {
      try {
        ctx = new (window.AudioContext || window.webkitAudioContext)();
        master = ctx.createGain(); master.gain.value = 0.7; master.connect(ctx.destination);
      } catch (e) { ctx = null; }
    }
    if (ctx && ctx.state === 'suspended') ctx.resume();
    return ctx;
  }
  function tone(type, f0, f1, t, dur, vol) {
    const o = ctx.createOscillator(), g = ctx.createGain();
    o.type = type;
    o.frequency.setValueAtTime(f0, t);
    o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t + dur);
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(vol, t + 0.01);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g); g.connect(master); o.start(t); o.stop(t + dur + 0.02);
  }
  function noise(t, dur, f0, f1, q, vol) {
    const n = Math.ceil(ctx.sampleRate * dur), buf = ctx.createBuffer(1, n, ctx.sampleRate), d = buf.getChannelData(0);
    for (let i = 0; i < n; i++) d[i] = Math.random() * 2 - 1;
    const src = ctx.createBufferSource(), bp = ctx.createBiquadFilter(), g = ctx.createGain();
    src.buffer = buf; bp.type = 'bandpass'; bp.Q.value = q;
    bp.frequency.setValueAtTime(f0, t); bp.frequency.exponentialRampToValueAtTime(f1, t + dur);
    g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(vol, t + dur * 0.3); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    src.connect(bp); bp.connect(g); g.connect(master); src.start(t); src.stop(t + dur + 0.02);
  }
  function sfx(name) {
    if (!audio()) return;
    const t = ctx.currentTime + 0.01;
    let len = 0.5;
    if (name === 'pop') {            // tap on the head: a pop, then a little two-note ding
      tone('sine', 900, 300, t, 0.08, 0.5);
      tone('triangle', 1320, 1320, t + 0.07, 0.18, 0.25); tone('triangle', 1760, 1760, t + 0.16, 0.25, 0.22);
      len = 0.5;
    } else if (name === 'boing') {   // tummy poke: a springy wobble
      const o = ctx.createOscillator(), g = ctx.createGain(), lfo = ctx.createOscillator(), lg = ctx.createGain();
      o.type = 'sine'; o.frequency.setValueAtTime(180, t); o.frequency.exponentialRampToValueAtTime(420, t + 0.12); o.frequency.exponentialRampToValueAtTime(260, t + 0.5);
      lfo.frequency.value = 14; lg.gain.value = 40; lfo.connect(lg); lg.connect(o.frequency);
      g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.5, t + 0.02); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.55);
      o.connect(g); g.connect(master); o.start(t); lfo.start(t); o.stop(t + 0.6); lfo.stop(t + 0.6);
      len = 0.6;
    } else if (name === 'giggle') {  // tickle: quick bouncing "hee-hee-hee"
      for (let i = 0; i < 7; i++) {
        const s = t + i * 0.11, f = 700 + 120 * Math.sin(i * 1.7) + (i % 2 ? 90 : 0);
        tone('triangle', f * 1.15, f * 0.85, s, 0.09, 0.28);
      }
      len = 0.85;
    } else if (name === 'whoosh') {  // spin
      noise(t, 0.55, 300, 3000, 1.2, 0.5);
      len = 0.6;
    } else if (name === 'snore') {   // asleep: a soft, low breath
      noise(t, 1.1, 180, 120, 3, 0.25); tone('sine', 90, 70, t, 1.1, 0.08);
      len = 1.2;
    } else if (name === 'yawn') {    // waking up
      tone('sine', 300, 520, t, 0.45, 0.18); tone('sine', 520, 260, t + 0.45, 0.6, 0.15);
      len = 1.1;
    }
    quietUntil = Math.max(quietUntil, ctx.currentTime + len + 0.25);
  }

  // ---- sleep when left alone (soft snores while asleep) ----
  let asleep = false, idleTimer = 0, snoreTimer = 0;
  function snoreLoop() { if (!asleep) return; sfx('snore'); snoreTimer = setTimeout(snoreLoop, 2600); }
  function poked() {
    clearTimeout(idleTimer);
    idleTimer = setTimeout(() => { asleep = true; mood('sleepy'); if (ctx) snoreLoop(); }, 25000);
    if (asleep) { asleep = false; clearTimeout(snoreTimer); sfx('yawn'); moodThenCalm('hello', 2500); return true; }
    return false;
  }
  poked();

  // ---- gestures ----
  let down = null, path = [];
  stage.addEventListener('pointerdown', (e) => {
    audio();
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
    if (turns >= 3) { sfx('giggle'); moodThenCalm('cheer', 3000); return; }
    if (dist > stage.clientWidth * 0.35 && dt < 350) { sfx('whoosh'); spin(); return; }
    if (dist < 12 && dt < 400) {
      const r = stage.getBoundingClientRect();
      const high = (e.clientY - r.top) / r.height < 0.45;
      sfx(high ? 'pop' : 'boing');
      moodThenCalm(high ? 'hello' : 'surprised', 2200);
    }
  }, { passive: true });

  // ---- repeat after me ----
  // Two ways: the friend listens by itself after the first touch (review screen), or, once the app
  // shows the talk button (window.chikuuShowTalk), only while the child holds that button.
  let micStarted = false, listening = false, playing = false;
  let pushMode = false, holding = false, held = [];
  async function startMic() {
    if (micStarted || !audio()) return;
    micStarted = true;
    try {
      console.log('chikuu: mic asking');
      const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
      console.log('chikuu: mic on, audio ' + ctx.state + ' ' + ctx.sampleRate);
      const src = ctx.createMediaStreamSource(stream);
      const proc = ctx.createScriptProcessor(2048, 1, 1);
      src.connect(proc);
      const sink = ctx.createGain(); sink.gain.value = 0; proc.connect(sink); sink.connect(ctx.destination);
      let chunks = [], loud = 0, quietSince = 0, startAt = 0;
      const ON = 0.035, OFF = 0.018, MAX_S = 6;
      proc.onaudioprocess = (ev) => {
        if (pushMode) { if (holding) held.push(new Float32Array(ev.inputBuffer.getChannelData(0))); return; }
        const now = ctx.currentTime;
        if (playing || now < quietUntil) { if (!listening) loud = 0; return; } // not our own sounds
        const x = ev.inputBuffer.getChannelData(0);
        let s = 0; for (let i = 0; i < x.length; i++) s += x[i] * x[i];
        const rms = Math.sqrt(s / x.length);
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
      console.log('chikuu: mic error ' + err);
      micStarted = false; // no microphone (or not allowed): touch play and sounds still work
      if (talkBtn) talkBtn.classList.add('off');
    }
  }

  // ---- the talk button: hold, speak, let go ----
  let talkBtn = null;
  window.chikuuShowTalk = function () {
    if (talkBtn) return;
    pushMode = true;
    const css = document.createElement('style');
    css.textContent = '#chikuu-talk{position:fixed;right:14px;bottom:14px;width:68px;height:68px;border-radius:50%;' +
      'border:0;background:#e8892b;box-shadow:0 4px 0 #c96e1a;display:flex;align-items:center;justify-content:center;' +
      'touch-action:none;z-index:9;-webkit-tap-highlight-color:transparent}' +
      '#chikuu-talk svg{width:34px;height:34px}' +
      '#chikuu-talk.on{transform:scale(1.12);box-shadow:0 0 0 10px rgba(232,137,43,.28)}' +
      '#chikuu-talk.off{background:#c9bfb2;box-shadow:none}';
    document.head.appendChild(css);
    talkBtn = document.createElement('button');
    talkBtn.id = 'chikuu-talk';
    talkBtn.setAttribute('aria-label', 'Hold to talk');
    talkBtn.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">' +
      '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3"/></svg>';
    document.body.appendChild(talkBtn);
    const press = (e) => {
      e.preventDefault(); e.stopPropagation();
      if (playing) return;
      audio(); startMic(); poked();
      holding = true; held = [];
      console.log('chikuu: talk down, audio ' + (ctx && ctx.state));
      talkBtn.classList.add('on');
      mood(window.chikuuMood ? 'calm' : 'neutral');
    };
    const release = (e) => {
      e.preventDefault(); e.stopPropagation();
      if (!holding) return;
      holding = false;
      talkBtn.classList.remove('on');
      const n = held.reduce((a, c) => a + c.length, 0);
      console.log('chikuu: talk up, ' + held.length + ' chunks, ' + n + ' samples');
      if (ctx && n > ctx.sampleRate * 0.3) sayBack(held); // said something: say it back
      held = [];
    };
    talkBtn.addEventListener('pointerdown', press);
    talkBtn.addEventListener('pointerup', release);
    talkBtn.addEventListener('pointercancel', release);
    talkBtn.addEventListener('pointerleave', release);
  };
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
    quietUntil = Math.max(quietUntil, ctx.currentTime + buf.duration / 1.45 + 0.5);
    src.start();
  }
})();
