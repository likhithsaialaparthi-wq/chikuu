// Chikuu puppet engine (browser prototype of LLD §16, "route A").
// One Gemini character comes alive in code: green screen removed at load, poses cross-faded,
// eyes / mouth / ears / body driven by emotions that can be triggered from outside.
// The same rules port to the Flutter TV app later.
(function () {
  'use strict';

  // ---------- mouth shapes (LLD §16 table) ----------
  const SHAPES = {
    rest: { o: 0.0, w: 0.5, r: 0.2 }, A: { o: 0.9, w: 0.6, r: 0.2 }, I: { o: 0.35, w: 0.9, r: 0.0 },
    U: { o: 0.35, w: 0.2, r: 1.0 }, E: { o: 0.5, w: 0.75, r: 0.1 }, O: { o: 0.7, w: 0.35, r: 0.8 },
    closed: { o: 0.0, w: 0.5, r: 0.3 }, smile: { o: 0.1, w: 0.85, r: 0.0 },
  };

  // ---------- Telugu + Hindi syllables → mouth shapes (from chikuu-live.js, plus Devanagari) ----------
  const INDIC = /[ऀ-ॿఀ-౿]/;
  const VOWELS = [
    [/[ాఆఅाआअ]/, 'A'], [/[ిీఇఈिीइई]/, 'I'], [/[ుూఉఊुूउऊ]/, 'U'],
    [/[ెేైఎఏఐेैएऐ]/, 'E'], [/[ొోౌఒఓఔोौओऔ]/, 'O'],
  ];
  function graphemes(text) {
    if (typeof Intl !== 'undefined' && Intl.Segmenter) {
      return [...new Intl.Segmenter('und', { granularity: 'grapheme' }).segment(text)].map((s) => s.segment);
    }
    return Array.from(text);
  }
  function visemeOf(g) {
    for (let k = g.length - 1; k >= 0; k--) {
      const ch = g[k];
      if (ch === '్' || ch === '्') return 'rest';
      for (const [re, v] of VOWELS) if (re.test(ch)) return v;
    }
    return 'A';
  }
  function schedule(text) {
    const out = [];
    for (const g of graphemes(text)) {
      const amp = 0.8 + Math.random() * 0.25;
      if (/^\s+$/.test(g)) { out.push({ v: 'rest', dur: 90 }); continue; }
      if (/[!?.,।…:;"“”]/.test(g)) { out.push({ v: 'rest', dur: 260 }); continue; }
      if (INDIC.test(g)) {
        const v = visemeOf(g);
        const d = v === 'rest' ? 95 : 170;
        if (/^[పఫబభమपफबभम]/.test(g)) { out.push({ v: 'closed', dur: d * 0.35 }); out.push({ v, dur: d * 0.65, amp }); }
        else out.push({ v, dur: d, amp });
        if (/[ంं]/.test(g)) out.push({ v: 'U', dur: 50, amp: 0.5 });
        continue;
      }
      const m = { a: 'A', e: 'E', i: 'I', o: 'O', u: 'U' }[g.toLowerCase()];
      out.push(m ? { v: m, dur: 110, amp } : { v: /[pbm]/i.test(g) ? 'closed' : 'rest', dur: 60 });
    }
    return out;
  }

  // ---------- emotions: each is a set of targets; the puppet glides to them ----------
  // Arm angles are degrees away from the resting (hanging) arm: 0 = hanging, 90 = out to the side, 150 = up high.
  // Negative = the arm swings inward across the body (drawn in front), e.g. a paw to the chin.
  // armSwing/armHz: gentle swing on both arms; waveR/waveL: a waving swing on one arm only.
  const BASE = {
    bobAmp: 4, bobHz: 0.5, tilt: 0, breath: 0.012, happy: 0, wide: 0, closed: 0, blush: 0.3,
    earSway: 6, earLean: 0, earStretch: 1, swayRot: 0, scale: 1, hopLoop: 0,
    aL: 0, aR: 0, armSwing: 3, armHz: 0.5, waveR: 0, waveL: 0,
  };
  const EMOTIONS = {
    neutral: {},
    happy: { bobAmp: 8, bobHz: 0.9, tilt: 3, happy: 0.85, blush: 0.9, earSway: 12, aL: 22, aR: 22, armSwing: 8, armHz: 0.9 },
    excited: { bobAmp: 2, bobHz: 1.2, happy: 0.9, blush: 1, earSway: 16, earStretch: 1.04, hopLoop: 0.6, fx: 'sparkle', aL: 118, aR: 118, armSwing: 12, armHz: 1.67 },
    hello: { swayRot: 2, happy: 0.5, blush: 0.6, earSway: 10, bobHz: 0.8, aL: 4, aR: 112, waveR: 16 },
    listening: { tilt: 7, bobAmp: 2, bobHz: 0.4, earLean: 16, happy: 0.15, blush: 0.4, aL: 6, aR: 6, armSwing: 2 },
    thinking: { tilt: -6, bobAmp: 2, bobHz: 0.3, swayRot: 1.5, earLean: -10, fx: 'think', aL: 4, aR: 10, armSwing: 1.5, armHz: 0.3 },
    surprised: { wide: 1, earStretch: 1.1, blush: 0.5, mouth: 'O', fx: 'bang', bobAmp: 1, aL: 60, aR: 60, armSwing: 2 },
    proud: { scale: 1.035, tilt: -2, happy: 0.6, blush: 0.8, earStretch: 1.05, fx: 'sparkle', aL: 28, aR: 28, armSwing: 2 },
    sleepy: { closed: 0.92, earStretch: 0.84, earSway: 3, bobHz: 0.25, bobAmp: 3, tilt: 8, breath: 0.022, blush: 0.2, fx: 'zzz', aL: -4, aR: -4, armSwing: 1 },
    oh: { tilt: 5, earStretch: 0.93, mouth: 'U', blush: 0.4, bobAmp: 2, aL: 8, aR: 38, armSwing: 2 }, // gentle "oh!" for a retry: never sad
    point: { tilt: -3, happy: 0.4, blush: 0.6, aL: 4, aR: 80, armSwing: 2, earLean: 6 }, // points to the picture card on the right
    yawn: { closed: 0.55, mouth: 'A', earStretch: 0.9, tilt: 6, aL: 45, aR: 45, armSwing: 1, bobAmp: 1, scale: 1.02 },
  };
  // Old pose names (LLD cue "pose") map onto arm presets.
  const POSE_ARMS = { master: null, wave: { aR: 112, waveR: 16 }, cheer: { aL: 118, aR: 118, armSwing: 12, armHz: 1.67 } };

  const lerpK = (cur, tgt, k, dt) => cur + (tgt - cur) * (1 - Math.exp(-k * dt));

  /** Green screen → transparent, with green spill removed from the fur edges. */
  function keyImage(img, size, wipe) {
    const c = document.createElement('canvas');
    c.width = c.height = size;
    const x = c.getContext('2d', { willReadFrequently: true });
    x.drawImage(img, 0, 0, size, size);
    const id = x.getImageData(0, 0, size, size);
    const d = id.data;
    for (let i = 0; i < d.length; i += 4) {
      const p = i / 4;
      const px = p % size, py = (p / size) | 0;
      if (wipe && px > wipe[0] && py > wipe[1]) { d[i + 3] = 0; continue; } // Gemini sparkle mark
      const r = d[i], g = d[i + 1], b = d[i + 2];
      const e = g - Math.max(r, b);
      if (e <= 18) continue;
      if (e >= 70) { d[i + 3] = 0; continue; }
      d[i + 3] = Math.round(255 * (1 - (e - 18) / 52));
      d[i + 1] = Math.max(r, b); // despill
    }
    x.putImageData(id, 0, 0);
    return c;
  }

  function canvas(size) {
    const c = document.createElement('canvas');
    c.width = c.height = size;
    return c;
  }

  class Puppet {
    /**
     * @param {HTMLCanvasElement} view
     * @param {object} rig  see surya rig in index.html
     */
    constructor(view, rig) {
      this.view = view;
      this.vx = view.getContext('2d');
      this.rig = rig;
      this.S = rig.size;
      this.body = canvas(this.S);
      this.bx = this.body.getContext('2d');
      this.comp = canvas(this.S);
      this.cx = this.comp.getContext('2d');
      this.layers = {};
      this.p = { ...BASE };
      this.emotionName = 'neutral';
      this.target = { ...BASE };
      this.pose = { cur: 'master', prev: 'master', fade: 1 };
      this.mouth = { o: 0, w: 0.5, r: 0.2 };
      this.speech = null;
      this.level = 0;
      this.levelSmooth = 0;
      this.anims = []; // one-shot reactions
      this.blink = { next: 1.5, t: -1 };
      this.fxName = null;
      this.fxAlpha = 0;
      this.lastT = performance.now() / 1000;
      this.onevent = null;
      this.paused = false;
      this.stageX = 0;        // where on the stage the friend stands (art pixels from the centre)
      this.stageTarget = 0;
      this.arrive = null;
    }

    async load() {
      const entries = Object.entries(this.rig.images);
      await Promise.all(entries.map(([k, src]) => new Promise((res, rej) => {
        const im = new Image();
        im.onload = () => { this.layers[k] = keyImage(im, this.S, this.rig.wipe); res(); };
        im.onerror = () => rej(new Error(`Could not load ${src}`));
        im.src = src;
      })));
      // fur colour just under each eye, for the "smiling eyes" lid
      const d = this.layers.master.getContext('2d').getImageData(0, 0, this.S, this.S).data;
      this.lidColor = this.rig.eyes.map((e) => {
        const i = (Math.round(e.y + e.ry + 12) * this.S + Math.round(e.x)) * 4;
        return `rgb(${d[i]},${d[i + 1]},${d[i + 2]})`;
      });
      this.buildArms();
      this.setEmotion('neutral');
      return this;
    }

    /**
     * Cuts the hanging arms out of the master image so code can rotate them at the shoulder, and builds an
     * armless body from the cheer image (where the arms are up, so the body's sides are visible).
     * The head and scarf come from the master image, so the face matches the rig exactly.
     */
    buildArms() {
      const { S, rig } = this;
      const A = rig.arms;
      const md = this.layers.master.getContext('2d').getImageData(0, 0, S, S).data;
      const cd = this.layers.cheer.getContext('2d').getImageData(0, 0, S, S).data;
      const fg = (d, i) => d[i + 3] > 128;
      const inBox = (b, x, y) => x >= b[0] && x <= b[2] && y >= b[1] && y <= b[3];

      // body: master above headCut; cheer below it, without the raised arms
      const torso = canvas(S);
      const tx = torso.getContext('2d');
      const tImg = tx.createImageData(S, S);
      const td = tImg.data;
      for (let i = 0; i < td.length; i += 4) {
        const y = (i / 4 / S) | 0;
        const src = y < A.headCut ? md : cd;
        td[i] = src[i]; td[i + 1] = src[i + 1]; td[i + 2] = src[i + 2]; td[i + 3] = src[i + 3];
        if (src === cd && fg(cd, i) && !fg(md, i)) td[i + 3] = 0; // raised arm in the cheer image
      }
      tx.putImageData(tImg, 0, 0);
      this.layers.torso = torso;

      // arms: the master image cut along a hand-drawn outline per arm, with a soft (blurred) edge so no seam shows
      this.arms = {};
      for (const side of ['L', 'R']) {
        const poly = A.polys[side];
        const c = canvas(S);
        const cx = c.getContext('2d');
        cx.filter = `blur(${A.feather}px)`;
        cx.fillStyle = '#000';
        cx.beginPath();
        poly.forEach(([x, y], i) => (i ? cx.lineTo(x, y) : cx.moveTo(x, y)));
        cx.closePath();
        cx.fill();
        cx.filter = 'none';
        cx.globalCompositeOperation = 'source-in';
        cx.drawImage(this.layers.master, 0, 0);
        cx.globalCompositeOperation = 'source-over';
        const [px, py] = A.pivots[side];
        this.arms[side] = { canvas: c, pivot: { x: px, y: py }, side: side === 'L' ? 1 : -1 };
      }
      this.armPose = null; // temporary arm override from a reaction
    }

    start() {
      const loop = () => { this.frame(); this.raf = requestAnimationFrame(loop); };
      this.raf = requestAnimationFrame(loop);
      return this;
    }

    emit(type, data) { if (this.onevent) this.onevent(type, data); }

    // ---------- outside controls ----------
    setEmotion(name) {
      const e = EMOTIONS[name];
      if (!e) throw new Error(`Unknown emotion "${name}". Known: ${Object.keys(EMOTIONS).join(', ')}`);
      this.emotionName = name;
      this.target = { ...BASE, ...e };
      this.armPose = null;
      this.fxName = e.fx || null;
      this.emit('emotion', name);
    }

    /** Put the friend at a spot instantly (art pixels from the centre; ±1100 is off-stage). */
    placeAt(x) { this.stageX = this.stageTarget = x; }

    /** Hop along to a spot; resolves on arrival. */
    moveTo(x) {
      this.stageTarget = x;
      return new Promise((resolve) => { this.arrive = resolve; });
    }

    /** LLD cue "pose": master | wave | cheer → arm presets on top of the current emotion. */
    setPose(name) {
      if (!(name in POSE_ARMS)) return;
      this.armPose = POSE_ARMS[name] ? { ...POSE_ARMS[name] } : null;
    }

    /** One-shot reactions: hop, nod, gasp, giggle, cheer, wave, blink */
    react(kind) {
      const now = performance.now() / 1000;
      const known = { hop: 0.6, nod: 0.7, gasp: 0.7, giggle: 0.6, cheer: 1.4, wave: 1.8, blink: 0.15 };
      if (!(kind in known)) throw new Error(`Unknown reaction "${kind}". Known: ${Object.keys(known).join(', ')}`);
      if (kind === 'blink') { this.blink.t = 0; return; }
      if (kind === 'cheer' || kind === 'wave') {
        const pose = { ...POSE_ARMS[kind] };
        this.armPose = pose;
        setTimeout(() => { if (this.armPose === pose) this.armPose = null; }, known[kind] * 1000);
      }
      this.anims.push({ kind: kind === 'cheer' ? 'hop' : kind, t0: now, dur: known[kind] });
      this.emit('react', kind);
    }

    /** Lip-sync a line. audio: optional HTMLAudioElement (already loaded). Returns a promise that ends with the line. */
    say(text, { audio = null, durMs = null } = {}) {
      const segs = schedule(text);
      const natural = segs.reduce((s, x) => s + x.dur, 0) || 1;
      return new Promise((resolve) => {
        const begin = (total) => {
          const k = total / natural;
          let t = 0;
          const timeline = segs.map((s) => { const o = { ...s, at: t, dur: s.dur * k }; t += o.dur; return o; });
          this.speech = { timeline, start: performance.now(), total, audio, resolve, analyser: null };
          if (audio) this.attachAnalyser(audio);
          this.emit('say', { text, ms: Math.round(total) });
        };
        if (audio) {
          const go = () => { begin((durMs || audio.duration * 1000) || natural); audio.currentTime = 0; audio.play(); };
          if (audio.readyState >= 1) go(); else audio.addEventListener('loadedmetadata', go, { once: true });
          audio.addEventListener('ended', () => this.endSpeech(), { once: true });
        } else {
          begin(durMs || natural);
        }
      });
    }

    attachAnalyser(audio) {
      try {
        this.ac = this.ac || new (window.AudioContext || window.webkitAudioContext)();
        if (!audio._chikuuSrc) {
          audio._chikuuSrc = this.ac.createMediaElementSource(audio);
          audio._chikuuAn = this.ac.createAnalyser();
          audio._chikuuAn.fftSize = 512;
          audio._chikuuSrc.connect(audio._chikuuAn);
          audio._chikuuAn.connect(this.ac.destination);
        }
        this.ac.resume();
        this.speech.analyser = audio._chikuuAn;
        this.speech.buf = new Float32Array(audio._chikuuAn.fftSize);
      } catch (e) { /* plays without loudness */ }
    }

    endSpeech() {
      if (!this.speech) return;
      const r = this.speech.resolve;
      this.speech = null;
      this.emit('said', null);
      r();
    }

    /** Child's voice loudness while listening, 0..1 (LLD "level" packet). */
    setLevel(v) { this.level = Math.max(0, Math.min(1, Number(v) || 0)); }

    /** Accepts simple commands and the LLD §2.2 packets. */
    handle(msg) {
      if (!msg || typeof msg !== 'object') return;
      const b = msg.body || msg;
      if (msg.emotion) this.setEmotion(msg.emotion);
      if (msg.react) this.react(msg.react);
      if (msg.say) this.say(typeof msg.say === 'string' ? msg.say : msg.say.text);
      switch (msg.t) {
        case 'cue':
          if (b.face) this.setEmotion(b.face);
          if (b.pose) this.setPose(b.pose);
          if (b.caption && b.caption.text) this.say(b.caption.text, { durMs: b.durMs });
          break;
        case 'react': this.react(b.kind); break;
        case 'level': this.setLevel(b.v); break;
        case 'listen': this.setEmotion(b.on ? 'listening' : 'neutral'); break;
        default: break;
      }
    }

    // ---------- per frame ----------
    frame() {
      const now = performance.now() / 1000;
      const dt = Math.min(0.05, now - this.lastT);
      this.lastT = now;
      const p = this.p;
      const tgt = this.armPose ? { ...this.target, ...this.armPose } : this.target;
      for (const k of Object.keys(BASE)) {
        const speed = k === 'aL' || k === 'aR' ? 9 : 7;
        p[k] = lerpK(p[k], tgt[k], speed, dt);
      }
      this.levelSmooth = lerpK(this.levelSmooth, this.level, 12, dt);
      this.fxAlpha = lerpK(this.fxAlpha, this.fxName ? 1 : 0, 5, dt);
      if (!this.fxName && this.fxAlpha < 0.02) this.fxDrawn = null; else if (this.fxName) this.fxDrawn = this.fxName;

      // blink: random every 2–6 s
      if (this.blink.t < 0 && now > this.blink.nextAt) this.blink.t = 0;
      if (!this.blink.nextAt) this.blink.nextAt = now + 2 + Math.random() * 4;
      let blinkA = 0;
      if (this.blink.t >= 0) {
        this.blink.t += dt;
        const bt = this.blink.t / 0.15;
        blinkA = bt < 0.5 ? bt * 2 : Math.max(0, 2 - bt * 2);
        if (bt >= 1) { this.blink.t = -1; this.blink.nextAt = now + 2 + Math.random() * 4; }
      }

      // one-shot reactions
      let lift = -this.levelSmooth * 8, squashY = 1, rotExtra = 0, wideExtra = 0;
      this.anims = this.anims.filter((a) => {
        const u = (now - a.t0) / a.dur;
        if (u >= 1) return false;
        if (a.kind === 'hop') {
          lift -= Math.sin(Math.PI * Math.min(1, u * 1.1)) * 70;
          if (u < 0.12) squashY *= 1 - 0.08 * Math.sin((u / 0.12) * Math.PI);
          if (u > 0.85) squashY *= 1 - 0.09 * Math.sin(((u - 0.85) / 0.15) * Math.PI);
        } else if (a.kind === 'nod') {
          lift += Math.abs(Math.sin(u * Math.PI * 2)) * 10;
          rotExtra += Math.sin(u * Math.PI * 2) * 1.5;
        } else if (a.kind === 'gasp') {
          wideExtra = Math.max(wideExtra, Math.sin(u * Math.PI));
          lift -= Math.sin(u * Math.PI) * 18;
        } else if (a.kind === 'giggle') {
          rotExtra += Math.sin(u * Math.PI * 10) * 2.5 * (1 - u);
          lift -= Math.abs(Math.sin(u * Math.PI * 5)) * 6;
        } else if (a.kind === 'wave') {
          rotExtra += Math.sin(u * Math.PI * 6) * 3;
        }
        return true;
      });
      if (p.hopLoop > 0.05) {
        const u = (now % this.target.hopLoop || 0.6) / (this.target.hopLoop || 0.6);
        lift -= Math.abs(Math.sin(u * Math.PI)) * 26 * p.hopLoop / 0.6;
        if (u > 0.9 || u < 0.05) squashY *= 0.97;
      }

      // walking: hop along to the target spot
      const gap = this.stageTarget - this.stageX;
      if (Math.abs(gap) > 1) {
        const stepPx = Math.sign(gap) * Math.min(Math.abs(gap), 620 * dt);
        this.stageX += stepPx;
        if (!this.anims.some((a) => a.kind === 'hop')) this.anims.push({ kind: 'hop', t0: now, dur: 0.42 });
      } else if (this.arrive) {
        const r = this.arrive;
        this.arrive = null;
        r();
      }

      // mouth target
      let shape = this.target.mouth ? SHAPES[this.target.mouth] : null;
      let amp = 1;
      if (this.speech) {
        const t = performance.now() - this.speech.start;
        if (!this.speech.audio && t > this.speech.total + 120) this.endSpeech();
        else if (this.speech) {
          const seg = this.speech.timeline.find((s) => t >= s.at && t < s.at + s.dur);
          shape = SHAPES[seg ? seg.v : 'rest'];
          amp = seg && seg.amp ? seg.amp : 1;
          if (this.speech.analyser) {
            this.speech.analyser.getFloatTimeDomainData(this.speech.buf);
            let s = 0;
            for (const v of this.speech.buf) s += v * v;
            const rms = Math.sqrt(s / this.speech.buf.length);
            amp *= Math.min(1.2, 0.35 + rms * 6);
          }
        }
      }
      const mt = shape || { o: 0, w: this.mouth.w, r: this.mouth.r };
      const mk = this.speech ? 28 : 12;
      this.mouth.o = lerpK(this.mouth.o, mt.o * amp, mk, dt);
      this.mouth.w = lerpK(this.mouth.w, mt.w, mk, dt);
      this.mouth.r = lerpK(this.mouth.r, mt.r, mk, dt);

      this.drawBody(now, Math.max(p.closed, blinkA), Math.min(1, p.wide + wideExtra));
      this.drawComp(now);
      this.drawView(now, lift, squashY, rotExtra);
    }

    drawBody(now, closedA, wide) {
      const { bx, S, rig, p } = this;
      bx.clearRect(0, 0, S, S);
      // arms rotate at the shoulder; behind the body when raised outward, in front when crossing inward
      const angle = (side, base) => base
        + p.armSwing * Math.sin(now * 2 * Math.PI * p.armHz + (side === 'L' ? 0 : Math.PI * 0.15))
        + (side === 'R' ? p.waveR : p.waveL) * Math.sin(now * 2 * Math.PI * 2.2);
      const armA = { L: angle('L', p.aL), R: angle('R', p.aR) };
      const drawArm = (side) => {
        const arm = this.arms[side];
        const rot = (arm.side * armA[side] * Math.PI) / 180;
        bx.save();
        bx.translate(arm.pivot.x, arm.pivot.y);
        bx.rotate(rot);
        bx.translate(-arm.pivot.x, -arm.pivot.y);
        bx.drawImage(arm.canvas, 0, 0);
        bx.restore();
      };
      const behind = (side) => armA[side] > 25;
      for (const s of ['L', 'R']) if (behind(s)) drawArm(s);
      bx.drawImage(this.layers.torso, 0, 0);
      for (const s of ['L', 'R']) if (!behind(s)) drawArm(s);

      for (let k = 0; k < rig.eyes.length; k++) {
        const e = rig.eyes[k];
        // surprised: eyes a little bigger
        if (wide > 0.02) {
          const s = 1 + 0.16 * wide;
          bx.save();
          bx.beginPath(); bx.ellipse(e.x, e.y, e.rx + 7, e.ry + 7, 0, 0, Math.PI * 2); bx.clip();
          bx.translate(e.x, e.y); bx.scale(s, s); bx.translate(-e.x, -e.y);
          bx.drawImage(this.layers.master, e.x - e.rx - 8, e.y - e.ry - 8, (e.rx + 8) * 2, (e.ry + 8) * 2,
            e.x - e.rx - 8, e.y - e.ry - 8, (e.rx + 8) * 2, (e.ry + 8) * 2);
          bx.restore();
        }
        // closed lids (blink, sleepy) from the eyes-closed image
        if (closedA > 0.02 && this.layers.eyesclosed) {
          bx.save();
          bx.globalAlpha = Math.min(1, closedA);
          bx.beginPath(); bx.ellipse(e.x, e.y + 2, e.rx + 14, e.ry + 10, 0, 0, Math.PI * 2); bx.clip();
          bx.drawImage(this.layers.eyesclosed, 0, 0);
          bx.restore();
        }
        // smiling eyes: cheeks push up a little (a soft fur lid from below, never more than a third of the eye)
        if (p.happy > 0.02 && closedA < 0.5) {
          const h = Math.min(1, p.happy) * 0.42;
          bx.save();
          bx.beginPath(); bx.ellipse(e.x, e.y, e.rx + 3, e.ry + 3, 0, 0, Math.PI * 2); bx.clip();
          const g = bx.createLinearGradient(0, e.y + e.ry * (1 - 2 * h) - 6, 0, e.y + e.ry);
          g.addColorStop(0, 'rgba(0,0,0,0)');
          g.addColorStop(0.25, this.lidColor[k]);
          g.addColorStop(1, this.lidColor[k]);
          bx.fillStyle = g;
          bx.beginPath();
          bx.ellipse(e.x, e.y + e.ry * (2.1 - 2 * h), e.rx * 1.8, e.ry * 1.25, 0, 0, Math.PI * 2);
          bx.fill();
          bx.restore();
        }
      }

      // cheeks
      if (p.blush > 0.02) {
        for (const c of rig.cheeks) {
          const g = bx.createRadialGradient(c.x, c.y, 0, c.x, c.y, c.r);
          g.addColorStop(0, `rgba(255,105,115,${0.32 * p.blush})`);
          g.addColorStop(1, 'rgba(255,105,115,0)');
          bx.fillStyle = g;
          bx.beginPath(); bx.arc(c.x, c.y, c.r, 0, Math.PI * 2); bx.fill();
        }
      }

      this.drawMouth();
    }

    drawMouth() {
      const { bx, rig } = this;
      const m = this.mouth;
      if (m.o < 0.04) return;
      const M = rig.mouth;
      const w = M.w * (0.55 + 0.55 * m.w) * (1 - 0.35 * m.r);
      const h = 3 + M.h * m.o;
      const top = M.y;
      bx.save();
      bx.beginPath();
      if (m.r > 0.55) {
        bx.ellipse(M.x, top + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2);
      } else {
        bx.moveTo(M.x - w / 2, top);
        bx.quadraticCurveTo(M.x, top - 2, M.x + w / 2, top);
        bx.quadraticCurveTo(M.x + w * 0.45, top + h * 1.05, M.x, top + h * 1.08);
        bx.quadraticCurveTo(M.x - w * 0.45, top + h * 1.05, M.x - w / 2, top);
        bx.closePath();
      }
      bx.fillStyle = rig.colors.mouthInside;
      bx.fill();
      bx.save();
      bx.clip();
      if (h > 10) {
        bx.fillStyle = rig.colors.tongue;
        bx.beginPath(); bx.ellipse(M.x, top + h * 0.95, w * 0.32, h * 0.32, 0, 0, Math.PI * 2); bx.fill();
      }
      bx.restore();
      bx.lineWidth = 2.4;
      bx.strokeStyle = rig.colors.lip;
      bx.stroke();
      bx.restore();
    }

    // ears and the top tuft bend like soft plush (row strips), the rest is copied as is
    drawComp(now) {
      const { cx, S, rig, p } = this;
      const { top, bottom } = rig.earBand;
      cx.clearRect(0, 0, S, S);
      cx.drawImage(this.body, 0, bottom, S, S - bottom, 0, bottom, S, S - bottom);
      const sway = p.earLean + p.earSway * Math.sin(now * 2 * Math.PI * 0.55);
      const step = 2;
      for (let y = top; y < bottom; y += step) {
        const s = (bottom - y) / (bottom - top);
        const dx = sway * s * s;
        const dy = bottom - (bottom - y) * p.earStretch;
        cx.drawImage(this.body, 0, y, S, step, dx, dy, S, step * p.earStretch + 0.6);
      }
    }

    drawView(now, lift, squashY, rotExtra) {
      const { vx, view, S, rig, p } = this;
      const W = view.width, H = view.height;
      vx.clearRect(0, 0, W, H);
      const k = (H * 0.9) / S;
      const fx = W / 2, fy = H * 0.94;
      // floor shadow (shrinks when the friend hops)
      const sh = Math.max(0.35, 1 + lift / 160);
      const sx = fx + this.stageX * k;
      vx.fillStyle = `rgba(60,40,20,${0.22 * sh})`;
      vx.beginPath(); vx.ellipse(sx, fy, 150 * k * sh * p.scale, 22 * k * sh, 0, 0, Math.PI * 2); vx.fill();

      const bob = Math.sin(now * 2 * Math.PI * p.bobHz) * p.bobAmp;
      const breath = 1 + Math.sin(now * 2 * Math.PI * 0.25) * p.breath;
      const rot = p.tilt + p.swayRot * Math.sin(now * 2 * Math.PI * 0.6) + rotExtra;
      vx.save();
      vx.translate(sx, fy + (lift + Math.min(0, bob)) * k);
      vx.rotate((rot * Math.PI) / 180);
      vx.scale(k * p.scale * (2 - squashY), k * p.scale * breath * squashY);
      vx.translate(-rig.feet.x, -rig.feet.y);
      vx.drawImage(this.comp, 0, 0);
      this.drawFx(now);
      vx.restore();
    }

    drawFx(now) {
      const name = this.fxName || this.fxDrawn;
      if (!name || this.fxAlpha < 0.02) return;
      const { vx, rig } = this;
      const h = rig.headTop;
      vx.save();
      vx.globalAlpha = this.fxAlpha;
      if (name === 'sparkle') {
        for (let i = 0; i < 6; i++) {
          const a = now * 0.8 + i * 1.05;
          const x = rig.feet.x + Math.cos(a) * 250, y = h.y + 120 + Math.sin(a * 1.3) * 140;
          const s = 10 + 8 * Math.sin(now * 4 + i);
          vx.fillStyle = i % 2 ? '#ffd54a' : '#fff6c2';
          vx.beginPath();
          for (let j = 0; j < 8; j++) {
            const rr = j % 2 ? s * 0.35 : s, aa = (j * Math.PI) / 4;
            vx.lineTo(x + Math.cos(aa) * rr, y + Math.sin(aa) * rr);
          }
          vx.fill();
        }
      } else if (name === 'think' || name === 'bang') {
        const x = h.x + 230, y = h.y + 40 + Math.sin(now * 2) * 8;
        vx.fillStyle = '#ffffff';
        vx.strokeStyle = '#6b4a2a';
        vx.lineWidth = 5;
        vx.beginPath(); vx.arc(x, y, 58, 0, Math.PI * 2); vx.fill(); vx.stroke();
        vx.beginPath(); vx.arc(x - 60, y + 70, 14, 0, Math.PI * 2); vx.fill(); vx.stroke();
        vx.fillStyle = name === 'think' ? '#5b6cff' : '#ff6b3d';
        vx.font = 'bold 80px system-ui, sans-serif';
        vx.textAlign = 'center';
        vx.textBaseline = 'middle';
        vx.fillText(name === 'think' ? '?' : '!', x, y + 4);
      } else if (name === 'zzz') {
        vx.fillStyle = '#7d86c9';
        vx.textAlign = 'center';
        for (let i = 0; i < 3; i++) {
          const u = (now * 0.35 + i / 3) % 1;
          vx.globalAlpha = this.fxAlpha * (1 - u);
          vx.font = `bold ${36 + 30 * u}px system-ui, sans-serif`;
          vx.fillText('z', h.x + 150 + u * 120, h.y + 60 - u * 160);
        }
      }
      vx.restore();
    }
  }

  window.ChikuuPuppet = { Puppet, EMOTIONS, SHAPES, schedule, keyImage };
})();
