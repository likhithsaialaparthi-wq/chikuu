// Live talk safety checks (talk.mjs): scrub nicknames and personal details, the distress and topics lists, the
// reply checks, and the approved fixed lines. Word lists: server/data/talk_blocklist.json; lines: talk_lines.json.
import { readFileSync } from 'node:fs';

const readData = (name) => JSON.parse(readFileSync(new URL(`../data/${name}`, import.meta.url), 'utf8'));
export const BLOCKLIST = readData('talk_blocklist.json');
export const LINES = readData('talk_lines.json');

export const MAX_REPLY_CHARS = 160;
export const MAX_REPLY_SENTENCES = 2;

const LETTER = '[\\p{L}\\p{M}\\p{N}]';
const NOT_AFTER_LETTER = `(?<!${LETTER})`;
const EN_ENDING = "(?:s|es|ed|ing|er|'s)?";
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const norm = (s) => String(s).normalize('NFC');
const body = (term) => esc(norm(term).trim()).replace(/\s+/g, '\\s+');

/** A term as a regex: whole word (+ English ending) for Latin letters; start of a word for other scripts. */
function termPattern(term) {
  if (/^[\x20-\x7e]+$/.test(term)) return `${NOT_AFTER_LETTER}${body(term)}${EN_ENDING}(?!${LETTER})`;
  return `${NOT_AFTER_LETTER}${body(term)}`;
}

const anyOf = (terms) => new RegExp(terms.map(termPattern).join('|'), 'iu');
const allLangs = (byLang) => Object.values(byLang).flat();

const DISTRESS = anyOf(allLangs(BLOCKLIST.distress));
const TOPICS = Object.entries(BLOCKLIST.topics).map(([topic, byLang]) => [topic, anyOf(allLangs(byLang))]);
const PII_LEAD = new RegExp(`(?:${allLangs(BLOCKLIST.pii_lead_ins).map(termPattern).join('|')})[^.!?।\\n]*`, 'giu');
const DIGITS = /(?:\p{Nd}[\s-]?){6,}/gu;
const EMAIL = /[^\s@]+@[^\s@]+\.[^\s@]+/gu;
const URL_LIKE = /(?:https?:\/\/|www\.)\S+/giu;

export const isDistress = (text) => DISTRESS.test(norm(text));

/** The first topic to avoid that the text mentions, or null. */
export function blockedTopic(text) {
  const t = norm(text);
  for (const [topic, re] of TOPICS) if (re.test(t)) return topic;
  return null;
}

/** Valid scrub strings: 2–40 characters after trimming. */
export function scrubPatterns(scrub) {
  return scrub.map((s) => norm(s).trim()).filter((s) => s.length >= 2)
    .map((s) => new RegExp(`${NOT_AFTER_LETTER}${body(s)}${LETTER}*`, 'giu'));
}

/** Removes the nickname spellings (with any ending), personal-detail lead-ins, digit runs, emails and links. */
export function scrubText(text, patterns) {
  let t = norm(text);
  for (const re of patterns) t = t.replace(re, ' ');
  t = t.replace(PII_LEAD, ' ').replace(EMAIL, ' ').replace(URL_LIKE, ' ').replace(DIGITS, ' ');
  return t.replace(/\s+/g, ' ').trim();
}

const sentences = (t) => t.split(/[.!?।॥]+/).map((s) => s.trim()).filter(Boolean).length;

/** Why a reply from Claude can't be spoken (null when it can). */
export function replyProblem(reply) {
  const t = norm(reply).trim();
  if (!t) return 'empty';
  if (t.length > MAX_REPLY_CHARS || sentences(t) > MAX_REPLY_SENTENCES) return 'too_long';
  if (isDistress(t) || blockedTopic(t)) return 'output_blocked';
  if (/[{}<>*#_\\[\]]/.test(t) || t.search(DIGITS) >= 0 || t.search(EMAIL) >= 0 || t.search(URL_LIKE) >= 0) {
    return 'output_blocked';
  }
  return null;
}

/** An approved line for this friend and language. */
export function approvedLine(lineId, friendId, lang) {
  return LINES.friends?.[friendId]?.[lineId]?.[lang] ?? LINES.default[lineId][lang];
}
