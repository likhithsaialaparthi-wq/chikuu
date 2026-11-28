/* Chikuu live character: an original anime-style 2D rig, animated in code (no image files).
   It blinks, breathes, looks around, gestures, lip-syncs Telugu by syllable (akshara),
   reacts while the child is speaking, and fidgets when idle.
   API:  const r = ChikuuLive.mount(el)   r.setState('idle'|'wave'|'listen'|'think'|'cheer'|'point'|'sleepy')
         r.speak(text, {caption, en, rate}) -> Promise   r.react('hop'|'boing'|'nod')   ChikuuLive.get(el)
         ChikuuLive.startMic(rig, onPhraseEnd) -> {stop()}                                         */
(function () {
  'use strict';

  const TPL = `
<svg viewBox="0 0 400 520" class="rig" aria-label="Chikuu">
 <defs>
  <radialGradient id="iris__ID__" cx=".5" cy=".3" r=".75"><stop offset="0" stop-color="#FFE09A"/><stop offset=".45" stop-color="#E8901F"/><stop offset="1" stop-color="#5E2D0C"/></radialGradient>
  <linearGradient id="skin__ID__" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#EDBB92"/><stop offset="1" stop-color="#DDA176"/></linearGradient>
  <linearGradient id="hair__ID__" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3A2D52"/><stop offset="1" stop-color="#17111F"/></linearGradient>
  <linearGradient id="kurta__ID__" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFD25A"/><stop offset="1" stop-color="#FFA21F"/></linearGradient>
  <pattern id="chk__ID__" width="12" height="12" patternUnits="userSpaceOnUse"><rect width="12" height="12" fill="#E63946"/><rect width="6" height="12" fill="#C1121F"/><rect width="12" height="3" y="4.5" fill="rgba(255,255,255,.6)"/></pattern>
  <clipPath id="ecl__ID__"><ellipse cx="158" cy="232" rx="27" ry="32"/></clipPath>
  <clipPath id="ecr__ID__"><ellipse cx="242" cy="232" rx="27" ry="32"/></clipPath>
 </defs>
 <g class="p-all">
  <ellipse cx="200" cy="506" rx="98" ry="11" fill="rgba(0,0,0,.18)"/>
  <g class="p-legs">
   <rect x="168" y="425" width="26" height="62" rx="12" fill="#3A3F6B"/><rect x="206" y="425" width="26" height="62" rx="12" fill="#3A3F6B"/>
   <ellipse cx="178" cy="490" rx="22" ry="11" fill="#E63946"/><ellipse cx="222" cy="490" rx="22" ry="11" fill="#E63946"/>
  </g>
  <g class="p-body">
   <rect x="186" y="298" width="28" height="40" rx="10" fill="url(#skin__ID__)"/>
   <path d="M150 335 Q200 318 250 335 Q268 390 272 440 Q200 456 128 440 Q132 390 150 335Z" fill="url(#kurta__ID__)"/>
   <path d="M200 334 L200 444" stroke="#E07A10" stroke-width="3"/>
   <circle cx="200" cy="372" r="3.5" fill="#fff"/><circle cx="200" cy="396" r="3.5" fill="#fff"/><circle cx="200" cy="420" r="3.5" fill="#fff"/>
   <path d="M128 440 Q200 456 272 440 L270 428 Q200 444 130 428Z" fill="#E07A10"/>
   <path d="M146 334 Q200 360 254 334 L259 350 Q200 382 141 350Z" fill="url(#chk__ID__)"/>
   <g class="p-scarf"><path d="M158 350 L148 414 L170 416 L178 354Z" fill="url(#chk__ID__)"/>
    <path d="M150 416 v8 M156 416 v9 M162 416 v8 M168 416 v8" stroke="#C1121F" stroke-width="2.5" stroke-linecap="round"/></g>
  </g>
  <g class="p-head">
   <path d="M92 220 C86 118 150 86 200 86 C250 86 316 118 308 225 C312 292 298 318 282 328 L118 328 C102 318 88 292 92 220Z" fill="url(#hair__ID__)"/>
   <ellipse cx="97" cy="238" rx="16" ry="22" fill="#E2A87D"/><ellipse cx="303" cy="238" rx="16" ry="22" fill="#E2A87D"/>
   <path d="M100 205 C100 140 148 112 200 112 C252 112 300 140 300 205 C300 268 262 318 200 320 C138 318 100 268 100 205Z" fill="url(#skin__ID__)"/>
   <ellipse class="p-blush" cx="128" cy="274" rx="19" ry="10" fill="#FF7FA0" opacity=".45"/>
   <ellipse class="p-blush" cx="272" cy="274" rx="19" ry="10" fill="#FF7FA0" opacity=".45"/>
   <g class="p-eyes">
    <g class="p-eyeL">
     <ellipse cx="158" cy="232" rx="27" ry="32" fill="#fff"/>
     <g clip-path="url(#ecl__ID__)"><g class="p-irisL">
      <ellipse cx="158" cy="237" rx="21" ry="26" fill="url(#iris__ID__)"/><ellipse cx="158" cy="240" rx="10" ry="13" fill="#2A1408"/>
      <circle cx="149" cy="226" r="8" fill="#fff"/><circle cx="167" cy="248" r="3.5" fill="#fff" opacity=".9"/></g></g>
     <path d="M127 224 Q158 190 189 224" stroke="#1E1530" stroke-width="7" fill="none" stroke-linecap="round"/>
     <path d="M127 224 L119 216" stroke="#1E1530" stroke-width="5" stroke-linecap="round"/>
    </g>
    <g class="p-eyeR">
     <ellipse cx="242" cy="232" rx="27" ry="32" fill="#fff"/>
     <g clip-path="url(#ecr__ID__)"><g class="p-irisR">
      <ellipse cx="242" cy="237" rx="21" ry="26" fill="url(#iris__ID__)"/><ellipse cx="242" cy="240" rx="10" ry="13" fill="#2A1408"/>
      <circle cx="233" cy="226" r="8" fill="#fff"/><circle cx="251" cy="248" r="3.5" fill="#fff" opacity=".9"/></g></g>
     <path d="M211 224 Q242 190 273 224" stroke="#1E1530" stroke-width="7" fill="none" stroke-linecap="round"/>
     <path d="M273 224 L281 216" stroke="#1E1530" stroke-width="5" stroke-linecap="round"/>
    </g>
   </g>
   <g class="p-happy" opacity="0">
    <path d="M132 240 Q158 210 184 240" stroke="#1E1530" stroke-width="8" fill="none" stroke-linecap="round"/>
    <path d="M216 240 Q242 210 268 240" stroke="#1E1530" stroke-width="8" fill="none" stroke-linecap="round"/>
   </g>
   <path class="p-browL" d="M134 186 Q156 175 178 183" stroke="#2E2440" stroke-width="6" fill="none" stroke-linecap="round"/>
   <path class="p-browR" d="M222 183 Q244 175 266 186" stroke="#2E2440" stroke-width="6" fill="none" stroke-linecap="round"/>
   <path d="M198 258 Q203 264 197 267" stroke="#B9774F" stroke-width="3" fill="none" stroke-linecap="round"/>
   <path class="p-mouth" fill="#7A1F35" d="M184 282 Q200 290 216 282 Q200 296 184 282Z"/>
   <path d="M96 200 C96 120 150 92 204 94 C262 96 306 128 304 206 C292 176 276 160 258 150 C262 170 256 184 248 190 C240 168 226 152 206 146 C204 166 194 180 182 186 C180 166 170 152 156 148 C150 168 136 184 120 190 C120 176 124 164 130 156 C114 166 102 182 96 200Z" fill="url(#hair__ID__)"/>
   <path d="M150 118 Q200 103 250 118" stroke="rgba(255,255,255,.28)" stroke-width="6" fill="none" stroke-linecap="round"/>
   <g class="p-ahoge"><path d="M204 98 C194 70 210 50 234 48 C218 60 214 78 213 98Z" fill="url(#hair__ID__)"/></g>
   <path d="M262 150 C272 131 297 133 301 142 C293 157 272 161 262 150Z" fill="#3BB273"/><path d="M265 149 L297 142" stroke="#23854F" stroke-width="2"/>
  </g>
  <g class="p-arms">
   <g transform="translate(152 346)"><g class="p-uL">
    <line x1="0" y1="0" x2="0" y2="46" stroke="#FFB627" stroke-width="27" stroke-linecap="round"/>
    <g class="p-fL" transform="translate(0 48)"><line x1="0" y1="0" x2="0" y2="34" stroke="#E2A87D" stroke-width="20" stroke-linecap="round"/><circle cx="0" cy="44" r="15" fill="#E2A87D"/></g>
   </g></g>
   <g transform="translate(248 346)"><g class="p-uR">
    <line x1="0" y1="0" x2="0" y2="46" stroke="#FFB627" stroke-width="27" stroke-linecap="round"/>
    <g class="p-fR" transform="translate(0 48)"><line x1="0" y1="0" x2="0" y2="34" stroke="#E2A87D" stroke-width="20" stroke-linecap="round"/><circle cx="0" cy="44" r="15" fill="#E2A87D"/></g>
   </g></g>
  </g>
 </g>
</svg>`;

  // Mouth shapes: same path structure so they can be blended smoothly.
  const MOUTH = {
    rest:  [184, 282, 200, 290, 216, 282, 200, 296, 184, 282],
    smile: [180, 280, 200, 289, 220, 280, 200, 302, 180, 280],
    grin:  [176, 278, 200, 284, 224, 278, 200, 314, 176, 278],
    small: [192, 287, 200, 285, 208, 287, 200, 291, 192, 287],
    A:     [184, 280, 200, 276, 216, 280, 200, 312, 184, 280],
    I:     [178, 282, 200, 280, 222, 282, 200, 298, 178, 282],
    U:     [192, 282, 200, 277, 208, 282, 200, 296, 192, 282],
    E:     [181, 281, 200, 278, 219, 281, 200, 303, 181, 281],
    O:     [188, 279, 200, 270, 212, 279, 200, 307, 188, 279],
    yawn:  [186, 276, 200, 262, 214, 276, 200, 318, 186, 276]
  };
  const mpath = a => `M${a[0]} ${a[1]} Q${a[2]} ${a[3]} ${a[4]} ${a[5]} Q${a[6]} ${a[7]} ${a[8]} ${a[9]} Z`;

  const BASE = { uL: 12, fL: -14, uR: -12, fR: 14, tilt: 0, browL: 0, browR: 0, happy: 0, blush: .45, lookX: 0, lookY: 0, lid: 1, wave: 0, bounce: 0, lean: 0, mouth: 'rest' };
  const STATES = {
    idle:   {},
    wave:   { uR: -140, fR: -30, wave: 1, mouth: 'smile', tilt: -4, browL: -3, browR: -3 },
    listen: { uR: -150, fR: -12, tilt: 8, browL: -4, browR: -4, lean: 1 },
    think:  { uL: -60, fL: -111, tilt: -6, browL: -7, browR: 3, mouth: 'small', lookX: -6, lookY: -8 },
    cheer:  { uL: 150, fL: 20, uR: -150, fR: -20, mouth: 'grin', happy: 1, blush: .75, bounce: 1, browL: -5, browR: -5 },
    point:  { uR: -95, fR: -15, lookX: 7, mouth: 'smile', tilt: -3 },
    sleepy: { uL: 8, fL: -30, uR: -8, fR: 30, tilt: 10, browL: 3, browR: 3, lid: .14, blush: .3 }
  };
  const NUM = ['uL', 'fL', 'uR', 'fR', 'tilt', 'browL', 'browR', 'happy', 'blush', 'lookX', 'lookY', 'lid', 'wave', 'bounce', 'lean'];

  // ---------- Telugu syllables -> mouth shapes ----------
  const TE = /[ఀ-౿]/;
  const VOWELS = [[/[ాఆఅ]/, 'A'], [/[ిీఇఈ]/, 'I'], [/[ుూఉఊ]/, 'U'], [/[ెేైఎఏఐ]/, 'E'], [/[ొోౌఒఓఔ]/, 'O']];
  function graphemes(text) {
    if (typeof Intl !== 'undefined' && Intl.Segmenter) {
      return [...new Intl.Segmenter('te', { granularity: 'grapheme' }).segment(text)].map(s => ({ g: s.segment, start: s.index }));
    }
    let i = 0; return Array.from(text).map(g => { const o = { g, start: i }; i += g.length; return o; });
  }
  function visemeOf(g) {
    for (let k = g.length - 1; k >= 0; k--) {
      const ch = g[k];
      if (ch === '్') return 'rest';           // virama: consonant with no vowel
      for (const [re, v] of VOWELS) if (re.test(ch)) return v;
    }
    return 'A';                                        // consonant carries the inherent "a"
  }
  function schedule(text, rate) {
    const out = [];
    const r = rate || 1;
    graphemes(text).forEach(({ g, start }, idx) => {
      const amp = .78 + Math.random() * .27;
      if (/^\s+$/.test(g)) { out.push({ v: 'rest', dur: 90 / r, idx, start }); return; }
      if (/[!?.,।…:;"“”]/.test(g)) { out.push({ v: 'rest', dur: 280 / r, idx, start }); return; }
      if (TE.test(g)) {
        const v = visemeOf(g), d = (v === 'rest' ? 95 : 170) / r;
        if (/^[పఫబభమ]/.test(g)) { out.push({ v: 'rest', dur: d * .35, idx, start }); out.push({ v, dur: d * .65, idx, start, amp }); }
        else out.push({ v, dur: d, idx, start, amp });
        if (g.includes('ం')) out.push({ v: 'U', dur: 50 / r, idx, start, amp: .5 });
        return;
      }
      const m = { a: 'A', e: 'E', i: 'I', o: 'O', u: 'U' }[g.toLowerCase()];
      out.push(m ? { v: m, dur: 110 / r, idx, start, amp } : { v: 'rest', dur: 55 / r, idx, start });
    });
    return out;
  }

  // ---------- voice (optional; the real build plays Sarvam audio instead) ----------
  let teVoice = null;
  const api = { sound: true, voice: null, onvoice: null };
  function pickVoice() {
    try {
      const vs = speechSynthesis.getVoices();
      teVoice = vs.find(v => /^te/i.test(v.lang)) || null;
      api.voice = teVoice; if (api.onvoice) api.onvoice(teVoice);
    } catch (e) { /* no speech synthesis */ }
  }
  if ('speechSynthesis' in window) { pickVoice(); speechSynthesis.onvoiceschanged = pickVoice; }

  // ---------- the rig ----------
  class Rig {
    constructor(el) {
      this.el = el;
      const q = s => el.querySelector(s);
      this.p = {
        all: q('.p-all'), body: q('.p-body'), arms: q('.p-arms'), head: q('.p-head'),
        uL: q('.p-uL'), fL: q('.p-fL'), uR: q('.p-uR'), fR: q('.p-fR'),
        eyes: q('.p-eyes'), eyeL: q('.p-eyeL'), eyeR: q('.p-eyeR'), irisL: q('.p-irisL'), irisR: q('.p-irisR'),
        happy: q('.p-happy'), browL: q('.p-browL'), browR: q('.p-browR'), mouth: q('.p-mouth'),
        blush: el.querySelectorAll('.p-blush'), ahoge: q('.p-ahoge'), scarf: q('.p-scarf')
      };
      this.state = 'idle';
      this.cur = Object.assign({}, BASE);
      this.mouthCur = MOUTH.rest.slice();
      this.nextBlink = 1 + Math.random() * 2; this.blinkAt = -1;
      this.nextSaccade = 0; this.sacc = [0, 0];
      this.nod = 0; this.boing = 0; this.hop = 0; this.level = 0; this.nodCool = 0;
      this.nextFidget = 6 + Math.random() * 4; this.lookAround = 0;
      this.speech = null;
      this.t = 0;
    }
    setState(s) { if (STATES[s]) this.state = s; return this; }
    react(kind) { if (kind === 'hop') this.hop = 1; if (kind === 'boing') this.boing = 1; if (kind === 'nod') this.nod = 1; return this; }
    stopSpeech() {
      if (this.speech) { const r = this.speech.resolve; this._clearCaption(); this.speech = null; if (r) r(); }
      if (this._utter) { try { speechSynthesis.cancel(); } catch (e) {} this._utter = null; }
    }
    speak(text, opts) {
      opts = opts || {};
      this.stopSpeech();
      const segs = schedule(text, opts.rate);
      const total = segs.reduce((s, x) => s + x.dur, 0);
      const now = performance.now();
      this.speech = { segs, i: 0, segStart: now, started: now, total, caption: opts.caption || null, voice: false };
      if (opts.caption) this._renderCaption(text, opts.en);
      if (api.sound && teVoice && TE.test(text)) {
        try {
          const u = new SpeechSynthesisUtterance(text);
          u.voice = teVoice; u.lang = teVoice.lang; u.rate = .95; u.pitch = 1.35;
          u.onboundary = e => this._resync(e.charIndex);
          u.onend = () => { if (this._utter === u) { this._utter = null; this._end(); } };
          speechSynthesis.cancel(); speechSynthesis.speak(u);
          this._utter = u; this.speech.voice = true;
        } catch (e) { /* fall back to silent lip-sync */ }
      }
      return new Promise(res => { if (this.speech) this.speech.resolve = res; else res(); });
    }
    _resync(ci) {
      const sp = this.speech; if (!sp) return;
      let j = sp.segs.findIndex(s => s.start >= ci);
      if (j < 0) return;
      sp.i = j; sp.segStart = performance.now(); this.nod = Math.max(this.nod, .5);
    }
    _end() { const sp = this.speech; if (!sp) return; this.speech = null; this._clearCaption(); if (sp.resolve) sp.resolve(); }
    _renderCaption(text, en) {
      const c = this.speech.caption;
      c.innerHTML = '<span class="k-line">' + graphemes(text).map((g, i) => '<span data-k="' + i + '">' + g.g.replace(/</g, '&lt;') + '</span>').join('') + '</span>' +
        (en ? '<span class="cap">' + en + '</span>' : '');
    }
    _highlight(idx) {
      const c = this.speech && this.speech.caption; if (!c) return;
      if (this._lastK === idx) return; this._lastK = idx;
      c.querySelectorAll('[data-k]').forEach(s => { const k = +s.dataset.k; s.className = k < idx ? 'k-done' : (k === idx ? 'k-on' : ''); });
    }
    _clearCaption() { const c = this.speech && this.speech.caption; this._lastK = -1; if (c) c.querySelectorAll('[data-k]').forEach(s => s.className = 'k-done'); }

    tick(t, dt, nowMs) {
      this.t = t;
      const tgt = Object.assign({}, BASE, STATES[this.state]);
      const k = 1 - Math.exp(-dt * 7);
      for (const n of NUM) this.cur[n] += (tgt[n] - this.cur[n]) * k;
      const c = this.cur;

      // idle fidgets: the character feels alive between turns
      if (this.state === 'idle' && !this.speech) {
        this.nextFidget -= dt;
        if (this.nextFidget <= 0) {
          const f = Math.random();
          if (f < .35) this.boing = 1; else if (f < .6) this.hop = 1; else this.lookAround = 1.8;
          this.nextFidget = 6 + Math.random() * 5;
        }
      }
      // listening: nod along when the child's voice is loud enough
      this.nodCool -= dt;
      if (this.state === 'listen' && this.level > .3 && this.nodCool <= 0) { this.nod = 1; this.nodCool = 1.1; }
      if (this.state === 'listen' && !this.level && this.nodCool <= -1.6) { this.nod = .6; this.nodCool = 0; }

      this.nod = Math.max(0, this.nod - dt * 2.2);
      this.boing = Math.max(0, this.boing - dt * 1.3);
      this.hop = Math.max(0, this.hop - dt * 2.4);
      this.lookAround = Math.max(0, this.lookAround - dt);

      // speech -> mouth shape
      let mouthT = MOUTH[tgt.mouth] || MOUTH.rest, talking = false;
      const sp = this.speech;
      if (sp) {
        let el = nowMs - sp.segStart;
        while (sp.i < sp.segs.length && el > sp.segs[sp.i].dur) { el -= sp.segs[sp.i].dur; sp.segStart += sp.segs[sp.i].dur; sp.i++; }
        if (sp.i < sp.segs.length) {
          const s = sp.segs[sp.i]; talking = true;
          const vis = MOUTH[s.v] || MOUTH.rest, a = s.amp || 1;
          mouthT = vis.map((v, i) => MOUTH.rest[i] + (v - MOUTH.rest[i]) * a);
          this._highlight(s.idx);
          if (s.v !== 'rest' && Math.random() < dt * 1.5) this.nod = Math.max(this.nod, .35);
        } else if (!sp.voice || nowMs - sp.started > sp.total * 3 + 2500) {
          this._end();
        }
      }
      const km = 1 - Math.exp(-dt * (talking ? 26 : 10));
      for (let i = 0; i < 10; i++) this.mouthCur[i] += (mouthT[i] - this.mouthCur[i]) * km;

      // blink
      this.nextBlink -= dt;
      if (this.nextBlink <= 0) { this.blinkAt = t; this.nextBlink = 2 + Math.random() * 3.5 + (Math.random() < .2 ? -1.8 : 0); }
      let blink = 1;
      if (this.blinkAt >= 0) { const ph = (t - this.blinkAt) / .14; if (ph < 1) blink = 1 - Math.sin(ph * Math.PI) * .92; else this.blinkAt = -1; }

      // eye darts
      this.nextSaccade -= dt;
      if (this.nextSaccade <= 0) { this.sacc = [(Math.random() - .5) * 5, (Math.random() - .5) * 3]; this.nextSaccade = .8 + Math.random() * 2; }
      const la = this.lookAround > 0 ? Math.sin((1.8 - this.lookAround) * 3.5) * 8 : 0;
      const lx = c.lookX + this.sacc[0] + la, ly = c.lookY + this.sacc[1];

      // apply transforms
      const P = this.p;
      const bounceY = -Math.abs(Math.sin(t * 7)) * 16 * c.bounce - Math.sin(this.hop * Math.PI) * 18;
      P.all.setAttribute('transform', `translate(0 ${bounceY.toFixed(2)})`);
      const br = 1 + Math.sin(t * 2.2) * .012;
      const breath = `translate(200 440) scale(1 ${br.toFixed(4)}) translate(-200 -440)`;
      P.body.setAttribute('transform', breath);
      P.arms.setAttribute('transform', breath);
      const headRot = c.tilt + Math.sin(t * .9) * 2 + Math.sin(this.nod * Math.PI * 2) * 3;
      const headDy = c.lean * 4 + Math.sin(this.nod * Math.PI) * 5 + (1 - br) * 300;
      P.head.setAttribute('transform', `translate(0 ${headDy.toFixed(2)}) rotate(${headRot.toFixed(2)} 200 318)`);
      const waveOsc = Math.sin(t * 9) * 25 * c.wave;
      const cheerOsc = Math.sin(t * 7) * 8 * c.bounce;
      P.uL.setAttribute('transform', `rotate(${(c.uL + cheerOsc).toFixed(2)})`);
      P.fL.setAttribute('transform', `translate(0 48) rotate(${c.fL.toFixed(2)})`);
      P.uR.setAttribute('transform', `rotate(${(c.uR - cheerOsc).toFixed(2)})`);
      P.fR.setAttribute('transform', `translate(0 48) rotate(${(c.fR + waveOsc).toFixed(2)})`);
      const lid = Math.max(.06, c.lid * blink);
      P.eyeL.setAttribute('transform', `translate(158 232) scale(1 ${lid.toFixed(3)}) translate(-158 -232)`);
      P.eyeR.setAttribute('transform', `translate(242 232) scale(1 ${lid.toFixed(3)}) translate(-242 -232)`);
      P.eyes.setAttribute('opacity', (1 - c.happy).toFixed(2));
      P.happy.setAttribute('opacity', c.happy.toFixed(2));
      P.irisL.setAttribute('transform', `translate(${lx.toFixed(2)} ${ly.toFixed(2)})`);
      P.irisR.setAttribute('transform', `translate(${lx.toFixed(2)} ${ly.toFixed(2)})`);
      P.browL.setAttribute('transform', `translate(0 ${c.browL.toFixed(2)})`);
      P.browR.setAttribute('transform', `translate(0 ${c.browR.toFixed(2)})`);
      P.blush.forEach(b => b.setAttribute('opacity', c.blush.toFixed(2)));
      P.mouth.setAttribute('d', mpath(this.mouthCur.map(v => +v.toFixed(2))));
      const ah = Math.sin(t * 2.6) * 5 + headRot * 1.2 + Math.sin(this.boing * 20) * 28 * this.boing;
      P.ahoge.setAttribute('transform', `rotate(${ah.toFixed(2)} 208 98)`);
      P.scarf.setAttribute('transform', `rotate(${(Math.sin(t * 2.2) * 4 + bounceY * .15).toFixed(2)} 162 352)`);
    }
  }

  // ---------- looks: recolour the base character and add hair, clothes and accessories ----------
  // look = { colours: {sk1, sk2, skl, skd, hr1, hr2, tp1, tp2, trim, slv, pant, shoe, ir1, ir2, ir3, blush},
  //          back, front, torso, lower, bodyback (SVG strings), lashes: bool,
  //          hide: ['leaf','kanduva','kurtaDetail','torso','ahoge'] }
  const BASE_HEX = { sk1: '#EDBB92', sk2: '#DDA176', skl: '#E2A87D', skd: '#B9774F', hr1: '#3A2D52', hr2: '#17111F',
    tp1: '#FFD25A', tp2: '#FFA21F', trim: '#E07A10', slv: '#FFB627', pant: '#3A3F6B', ir1: '#FFE09A', ir2: '#E8901F', ir3: '#5E2D0C', blush: '#FF7FA0' };
  const PIECES = {
    leaf: '<path d="M262 150 C272 131 297 133 301 142 C293 157 272 161 262 150Z" fill="#3BB273"/><path d="M265 149 L297 142" stroke="#23854F" stroke-width="2"/>',
    kurtaDetail: ['<path d="M200 334 L200 444" stroke="#E07A10" stroke-width="3"/>',
      '<circle cx="200" cy="372" r="3.5" fill="#fff"/><circle cx="200" cy="396" r="3.5" fill="#fff"/><circle cx="200" cy="420" r="3.5" fill="#fff"/>',
      '<path d="M128 440 Q200 456 272 440 L270 428 Q200 444 130 428Z" fill="#E07A10"/>'],
    torso: '<path d="M150 335 Q200 318 250 335 Q268 390 272 440 Q200 456 128 440 Q132 390 150 335Z" fill="url(#kurta__ID__)"/>',
    kanduvaBand: '<path d="M146 334 Q200 360 254 334 L259 350 Q200 382 141 350Z" fill="url(#chk__ID__)"/>',
    ahoge: '<path d="M204 98 C194 70 210 50 234 48 C218 60 214 78 213 98Z" fill="url(#hair__ID__)"/>'
  };
  function applyLook(svg, look) {
    if (!look) return svg;
    const L = Object.assign({ hide: [] }, look);
    // slots first (they use anchors that some removals delete)
    if (L.lower) svg = svg.replace('<g class="p-body">', L.lower + '\n  <g class="p-body">');
    if (L.bodyback) svg = svg.replace('<g class="p-body">', '<g class="p-body">' + L.bodyback);
    if (L.torso) svg = svg.replace(PIECES.kanduvaBand, L.torso + PIECES.kanduvaBand);
    if (L.back) svg = svg.replace('<path d="M100 205 C100 140', L.back + '<path d="M100 205 C100 140');
    if (L.front) svg = svg.replace(/<\/g>\s*<g class="p-arms">/, L.front + '</g>\n  <g class="p-arms">');
    if (L.lashes) {
      svg = svg.replace('<path d="M127 224 L119 216" stroke="#1E1530" stroke-width="5" stroke-linecap="round"/>',
        '<path d="M127 224 L119 216 M129 230 L117 226 M126 219 L121 209" stroke="#1E1530" stroke-width="4.5" stroke-linecap="round"/>');
      svg = svg.replace('<path d="M273 224 L281 216" stroke="#1E1530" stroke-width="5" stroke-linecap="round"/>',
        '<path d="M273 224 L281 216 M271 230 L283 226 M274 219 L279 209" stroke="#1E1530" stroke-width="4.5" stroke-linecap="round"/>');
    }
    // removals
    if (L.hide.includes('leaf')) svg = svg.replace(PIECES.leaf, '');
    if (L.hide.includes('kurtaDetail')) PIECES.kurtaDetail.forEach(p => { svg = svg.replace(p, ''); });
    if (L.hide.includes('torso')) svg = svg.replace(PIECES.torso, '');
    if (L.hide.includes('ahoge')) svg = svg.replace(PIECES.ahoge, '');
    if (L.hide.includes('kanduva')) {
      svg = svg.replace(PIECES.kanduvaBand, '');
      svg = svg.replace(/<g class="p-scarf">[\s\S]*?<\/g>/, '<g class="p-scarf"></g>');
    }
    // colours
    const c = L.colours || {};
    if (c.shoe) svg = svg.split('rx="22" ry="11" fill="#E63946"').join('rx="22" ry="11" fill="' + c.shoe + '"');
    for (const k in BASE_HEX) if (c[k]) svg = svg.split(BASE_HEX[k]).join(c[k]);
    return svg;
  }

  const all = [];
  let n = 0;
  const looks = {};
  function mount(el, look) {
    if (el._rig) return el._rig;
    look = look || (el.dataset.look && looks[el.dataset.look]);
    el.innerHTML = applyLook(TPL, look).replace(/__ID__/g, 'n' + (n++));
    const r = new Rig(el);
    el._rig = r; all.push(r);
    if (el.dataset.state) r.setState(el.dataset.state);
    return r;
  }
  let last = performance.now();
  function frame(now) {
    const dt = Math.min(.05, (now - last) / 1000); last = now;
    for (const r of all) if (r.el.offsetParent !== null) r.tick(now / 1000, dt, now);
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);

  // Microphone: the character reacts WHILE the child talks (volume only, no recognition, nothing stored).
  async function startMic(rig, onPhraseEnd) {
    const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
    const ac = new (window.AudioContext || window.webkitAudioContext)();
    const an = ac.createAnalyser(); an.fftSize = 1024;
    ac.createMediaStreamSource(stream).connect(an);
    const buf = new Float32Array(an.fftSize);
    let talking = false, lastLoud = 0, startedAt = 0;
    const iv = setInterval(() => {
      an.getFloatTimeDomainData(buf);
      let s = 0; for (let i = 0; i < buf.length; i++) s += buf[i] * buf[i];
      const rms = Math.sqrt(s / buf.length), now = performance.now();
      rig.level = Math.min(1, rms * 12);
      if (rms > .03) { if (!talking) { talking = true; startedAt = now; if (!rig.speech) rig.setState('listen'); } lastLoud = now; }
      else if (talking && now - lastLoud > 1300) { talking = false; rig.level = 0; if (now - startedAt > 400 && onPhraseEnd) onPhraseEnd(); }
    }, 60);
    return { stop() { clearInterval(iv); stream.getTracks().forEach(t => t.stop()); ac.close(); rig.level = 0; } };
  }

  api.mount = mount;
  api.looks = looks;
  api.get = el => el && (el._rig || mount(el));
  api.mountAll = (root) => (root || document).querySelectorAll('.live').forEach(mount);
  api.startMic = startMic;
  api.schedule = schedule;
  window.ChikuuLive = api;
})();
