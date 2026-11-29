// Chikuu web demo: reads the public content library (/library/) and the server status (/health).
// No keys and no child data: everything here is the same static content the phone downloads.
'use strict';

const $ = (id) => document.getElementById(id);
const LANG_KEY = 'chikuu.lang';
const SPEECH = { te: 'te-IN', hi: 'hi-IN', kn: 'kn-IN', en: 'en-IN' };
const NAMES = {
  surya: { en: 'Surya', te: 'సూర్య', hi: 'सूर्या', kn: 'ಸೂರ್ಯ' },
  vennela: { en: 'Vennela', te: 'వెన్నెల', hi: 'वेन्नेला', kn: 'ವೆನ್ನೆಲ' },
};
const HELLO = {
  te: 'నమస్తే! నేను సూర్య. ఆడుకుందామా?',
  hi: 'नमस्ते! मैं सूर्या हूँ। खेलें?',
  kn: 'ನಮಸ್ಕಾರ! ನಾನು ಸೂರ್ಯ. ಆಟ ಆಡೋಣವಾ?',
  en: 'Hello! I am Surya. Shall we play?',
};
const FRIEND_NOTES = {
  surya: 'Surya is a cream bunny with a red scarf. He loves numbers and silly questions.',
  vennela: 'Vennela is a lavender moon rabbit with a mint bow. She loves stories, songs and the night sky.',
};
const KIND_LABEL = { SAY: 'Friend says', ITEM: 'Word', ASK: 'Friend asks', PAGE: 'Story page', KIND: 'Kind words',
  'CHILD-ASKS': 'Child asks' };

const state = { lang: 'te', manifest: null, area: '', age: '', q: '', health: null };

function readLang() {
  try { return localStorage.getItem(LANG_KEY) || 'te'; } catch { return 'te'; }
}
function saveLang(lang) {
  try { localStorage.setItem(LANG_KEY, lang); } catch { /* private window: just do not remember */ }
}

/** Text in the chosen language, else English, else the first one there is. Fills in the friends' names. */
function pick(obj, lang = state.lang) {
  if (!obj) return { text: '', lang };
  if (typeof obj === 'string') return { text: obj, lang: 'en' };
  const got = obj[lang] != null ? lang : obj.en != null ? 'en' : Object.keys(obj)[0];
  const text = String(obj[got] ?? '')
    .replace(/\{(surya|vennela)\}/g, (_, n) => NAMES[n][got] || NAMES[n].en)
    .replace(/\{word\}/g, '…');
  return { text, lang: got };
}

function el(tag, attrs = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v == null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const kid of kids.flat()) if (kid != null) e.append(kid.nodeType ? kid : String(kid));
  return e;
}

async function getJson(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.json();
}

// ---- Read aloud: the browser's own voice, if it has one for the language (the phone app has real voices).
function voiceFor(lang) {
  if (!('speechSynthesis' in window)) return null;
  const tag = SPEECH[lang].toLowerCase();
  const voices = speechSynthesis.getVoices();
  return voices.find((v) => v.lang.toLowerCase() === tag)
    || voices.find((v) => v.lang.toLowerCase().startsWith(lang)) || null;
}
function speak(text, lang, btn) {
  const voice = voiceFor(lang);
  if (!voice) {
    btn.textContent = 'No voice in this browser';
    btn.disabled = true;
    return;
  }
  speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text);
  u.voice = voice;
  u.lang = voice.lang;
  u.rate = 0.9;
  speechSynthesis.speak(u);
}
function speakButton(text, lang) {
  const b = el('button', { class: 'speak', title: 'Read aloud', 'aria-label': 'Read aloud' }, '🔊');
  b.addEventListener('click', () => speak(text, lang, b));
  return b;
}

// ---- Status
async function loadHealth() {
  const box = $('status');
  try {
    const h = state.health = await getJson('/health');
    const voice = h.sarvam ? 'Voice (Sarvam): key set' : 'Voice (Sarvam): key not set';
    const ai = h.claude ? 'AI (Claude Haiku): key set' : 'AI (Claude Haiku): key not set';
    box.className = 'status ' + (h.sarvam && h.claude ? 'ok' : 'warn');
    box.textContent = `Server running (v${h.version}). ${voice}. ${ai}. The library and friends work without keys.`;
  } catch {
    box.className = 'status warn';
    box.textContent = 'The server did not answer /health.';
  }
  renderTalk();
}

function renderTalk() {
  const h = state.health;
  const msg = $('talk-msg');
  const btn = $('talk-btn');
  btn.onclick = () => {
    if (!h) msg.textContent = 'The server is not answering, so talking is off.';
    else if (!h.sarvam || !h.claude) {
      const keys = [!h.sarvam && 'SARVAM_API_KEY', !h.claude && 'ANTHROPIC_API_KEY'].filter(Boolean);
      msg.textContent = `Key not set: ${keys.join(' and ')} ${keys.length > 1 ? 'are' : 'is'} empty on this server, so voice talk is off here. `
        + 'Add the keys to .env (see .env.example) and restart. Everything else on this page works without keys.';
    } else {
      msg.textContent = 'Keys are set on this server. Voice talk runs in the Chikuu phone app, which pairs with this server.';
    }
  };
  msg.textContent = h && h.sarvam && h.claude ? '' : 'Voice talk needs the Sarvam and Claude keys on the server.';
}

// ---- Friends
function setupFriends() {
  for (const b of document.querySelectorAll('[data-friend]')) {
    b.addEventListener('click', () => {
      for (const o of document.querySelectorAll('[data-friend]')) {
        o.classList.toggle('on', o === b);
        o.setAttribute('aria-selected', String(o === b));
      }
      $('friend-frame').src = `/friends/${b.dataset.friend}.html`;
      $('friend-note').textContent = FRIEND_NOTES[b.dataset.friend];
    });
  }
}

// ---- Library list
function topicTitle(t) {
  return pick(t.title).text || t.id;
}
function hostName(id) {
  return NAMES[id] ? pick(NAMES[id]).text : id;
}

function renderAreas() {
  const box = $('areas');
  box.replaceChildren();
  const areas = [{ id: '', name: 'All' }, ...state.manifest.areas];
  for (const a of areas) {
    const n = a.id ? state.manifest.topics.filter((t) => t.area === a.id).length : state.manifest.topics.length;
    box.append(el('button', {
      class: 'chip' + (state.area === a.id ? ' on' : ''),
      onclick: () => { state.area = a.id; renderAreas(); renderTopics(); },
    }, `${a.name} `, el('small', {}, n)));
  }
}

function matches(t) {
  if (state.area && t.area !== state.area) return false;
  if (state.age && !(t.ages[0] <= +state.age && +state.age <= t.ages[1])) return false;
  if (state.q && !topicTitle(t).toLowerCase().includes(state.q) && !t.id.includes(state.q)) return false;
  return true;
}

function renderTopics() {
  const box = $('topics');
  box.replaceChildren();
  const list = state.manifest.topics.filter(matches);
  if (!list.length) box.append(el('p', { class: 'sub' }, 'No topic matches. Try another area or age.'));
  const areaName = Object.fromEntries(state.manifest.areas.map((a) => [a.id, a.name]));
  for (const t of list) {
    const inLang = t.languages.includes(state.lang);
    box.append(el('button', { class: 'card', onclick: () => openTopic(t) },
      el('span', { class: 'area' }, areaName[t.area] || t.area),
      el('b', {}, topicTitle(t)),
      el('span', { class: 'meta' }, `Ages ${t.ages[0]}–${t.ages[1]} · with ${hostName(t.host)}`),
      el('span', { class: 'meta' }, [
        t.counts.lessons && `${t.counts.lessons} lessons`,
        t.counts.stories && `${t.counts.stories} stories`,
        `${t.counts.entries} items`,
      ].filter(Boolean).join(' · ')),
      inLang ? null : el('span', { class: 'tag' }, 'English for now')));
  }
}

// ---- One topic
function picture(id) {
  if (!id) return null;
  const img = el('img', { src: `/library/images/real/${encodeURIComponent(id)}.webp`, alt: id.replace(/-/g, ' '),
    loading: 'lazy' });
  img.addEventListener('error', () => img.replaceWith(el('div', { class: 'nopic' }, id.replace(/-/g, ' '))));
  return img;
}

function entryView(e) {
  const main = pick(e.text);
  const parts = [el('span', { class: 'kind' }, KIND_LABEL[e.kind] || e.kind)];
  if (e.kind === 'CHILD-ASKS') {
    const q = pick(e.q);
    const a = pick(e.a);
    parts.push(el('p', { class: 'line' }, el('b', {}, 'Q: '), q.text, speakButton(q.text, q.lang)));
    parts.push(el('p', { class: 'line' }, el('b', {}, 'A: '), a.text, speakButton(a.text, a.lang)));
  } else if (main.text) {
    parts.push(el('p', { class: 'line' }, main.text, speakButton(main.text, main.lang)));
  }
  if (e.kind === 'ASK') {
    if (e.options) parts.push(el('p', { class: 'opts' }, 'Choices: ', e.options.map((o) => pick(o).text).join(' · ')));
    if (e.answer != null) parts.push(el('p', { class: 'ans' }, 'Answer: ', pick(e.answer).text));
  }
  if (e.kind === 'ITEM' && e.accept) {
    const acc = e.accept[state.lang] || e.accept.en;
    if (acc) parts.push(el('p', { class: 'opts' }, 'Accepts: ', acc.slice(0, 6).join(', ')));
  }
  return el('div', { class: 'entry k-' + e.kind.toLowerCase() }, picture(e.image), el('div', {}, parts));
}

async function openTopic(t) {
  $('library').hidden = true;
  $('topic').hidden = false;
  const body = $('topic-body');
  body.replaceChildren(el('p', { class: 'sub' }, 'Opening…'));
  window.scrollTo({ top: $('topic').offsetTop - 70, behavior: 'smooth' });
  try {
    const pack = await getJson('/library/' + t.url);
    const blocks = pack.blocks.map((b, i) => el('details', { class: 'block', open: i < 2 },
      el('summary', {}, el('span', { class: 'btype' }, b.type), pick(b.title).text || `Part ${i + 1}`,
        el('small', {}, ` ${b.entries.length} items`)),
      el('div', { class: 'entries' }, b.entries.map(entryView))));
    body.replaceChildren(
      el('h2', {}, topicTitle(t)),
      el('p', { class: 'sub' }, pack.goal || ''),
      el('p', { class: 'meta' }, `Ages ${t.ages[0]}–${t.ages[1]} · host ${hostName(t.host)} · languages: `
        + t.languages.join(', ') + (pack.activities ? ` · activities: ${pack.activities.join(', ')}` : '')),
      ...blocks);
  } catch (err) {
    body.replaceChildren(el('p', { class: 'status warn' }, `Could not open this topic (${err.message}).`));
  }
}

function closeTopic() {
  $('topic').hidden = true;
  $('library').hidden = false;
  window.scrollTo({ top: $('library').offsetTop - 70 });
}

async function loadLibrary() {
  try {
    state.manifest = await getJson('/library/manifest.json');
    $('f-topics').textContent = state.manifest.topics.length;
    $('f-areas').textContent = state.manifest.areas.length;
    renderAreas();
    renderTopics();
  } catch (err) {
    $('topics').replaceChildren(el('p', { class: 'status warn' },
      `The library is not built on this server (${err.message}). Run: python studio/library_build.py`));
  }
}

async function checkTv() {
  try {
    const r = await fetch('/tv/', { method: 'HEAD' });
    if (r.ok) {
      $('tv-link').replaceChildren('The TV app runs in a browser too: ', el('a', { href: '/tv/' }, 'open the TV stage'),
        ' and pair it from the phone with the code it shows.');
    }
  } catch { /* no TV build here */ }
}

function setLang(lang) {
  state.lang = lang;
  saveLang(lang);
  document.documentElement.lang = lang;
  $('hello').textContent = HELLO[lang];
  if (state.manifest) renderTopics();
}

function init() {
  const sel = $('lang');
  sel.value = readLang();
  setLang(sel.value);
  sel.addEventListener('change', () => setLang(sel.value));
  $('age').addEventListener('change', (e) => { state.age = e.target.value; renderTopics(); });
  $('search').addEventListener('input', (e) => { state.q = e.target.value.trim().toLowerCase(); renderTopics(); });
  $('back').addEventListener('click', closeTopic);
  if ('speechSynthesis' in window) speechSynthesis.getVoices();   // starts loading the voice list
  setupFriends();
  loadHealth();
  loadLibrary();
  checkTv();
}

init();
