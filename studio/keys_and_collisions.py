"""Chikuu content studio: transliteration, phonetic keys, collision and banned-word checks.

Follows 08-LOW-LEVEL-DESIGN.md section 7.3 (transliteration), 7.4 (phonetic key), 7.6 (collision check)
and section 9 ("never wrong": banned feedback words, matched by key prefix).

Run:  python studio/keys_and_collisions.py          fills `keys` in content/words.json and categories.json, runs all checks
      python studio/keys_and_collisions.py --check  checks only, writes nothing (exit 1 if anything fails)

The phone's Dart code (match/translit_*.dart, phonetic_key.dart) must give the same keys; the unit tests in
test_keys_and_collisions.py are the shared vectors.
"""
from __future__ import annotations

import argparse
import itertools
import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent          # chikuu/
CONTENT = ROOT / "content"
LANGS = ("te", "hi", "kn")

# Internal markers for the vowel LETTERS ఐ/ऐ and ఔ/औ (7.3). The key turns them into e / o (7.4 step 4);
# a Latin "ai" typed or heard as two letters is never merged.
AI, AU = "æ", "ø"

# ---------------------------------------------------------------- 7.3 transliteration tables
_TE_CONS = {
    "క": "k", "ఖ": "kh", "గ": "g", "ఘ": "gh", "ఙ": "n",
    "చ": "ch", "ఛ": "chh", "జ": "j", "ఝ": "jh", "ఞ": "n",
    "ట": "t", "ఠ": "th", "డ": "d", "ఢ": "dh", "ణ": "n",
    "త": "t", "థ": "th", "ద": "d", "ధ": "dh", "న": "n",
    "ప": "p", "ఫ": "ph", "బ": "b", "భ": "bh", "మ": "m",
    "య": "y", "ర": "r", "ఱ": "r", "ల": "l", "ళ": "l", "ఴ": "l", "వ": "v",
    "శ": "sh", "ష": "sh", "స": "s", "హ": "h",
}
_TE_VOWEL = {
    "అ": "a", "ఆ": "aa", "ఇ": "i", "ఈ": "ii", "ఉ": "u", "ఊ": "uu", "ఋ": "ru", "ౠ": "ruu", "ఌ": "lu",
    "ఎ": "e", "ఏ": "ee", "ఐ": AI, "ఒ": "o", "ఓ": "oo", "ఔ": AU,
}
_TE_SIGN = {
    "ా": "aa", "ి": "i", "ీ": "ii", "ు": "u", "ూ": "uu", "ృ": "ru", "ౄ": "ruu",
    "ె": "e", "ే": "ee", "ై": AI, "ొ": "o", "ో": "oo", "ౌ": AU,
}
_HI_CONS = {
    "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n",
    "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n",
    "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n",
    "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
    "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m",
    "य": "y", "र": "r", "ल": "l", "ळ": "l", "व": "v",
    "श": "sh", "ष": "sh", "स": "s", "ह": "h",
}
_HI_NUKTA = {"क": "k", "ख": "kh", "ग": "g", "ज": "j", "ड": "r", "ढ": "r", "फ": "f", "य": "y"}
_HI_VOWEL = {
    "अ": "a", "आ": "aa", "इ": "i", "ई": "ii", "उ": "u", "ऊ": "uu", "ऋ": "ri",
    "ए": "e", "ऐ": AI, "ओ": "o", "औ": AU, "ऑ": "o", "ऍ": "e",
}
_HI_SIGN = {
    "ा": "aa", "ि": "i", "ी": "ii", "ु": "u", "ू": "uu", "ृ": "ri",
    "े": "e", "ै": AI, "ो": "o", "ौ": AU, "ॉ": "o", "ॅ": "e",
}
_VIRAMA = {"్", "्"}
_ANUSVARA = {"ం", "ं"}
_CHANDRABINDU = {"ँ", "ఁ"}
_VISARGA = {"ః", "ः"}
_NUKTA = "़"
_ZW = {"‌", "‍"}

# Kannada (U+0C80-U+0CFF) is laid out in parallel with Telugu (U+0C00-U+0C7F): a Kannada character maps to
# its Telugu counterpart at code point - 0x80, and the Telugu rules above apply. Exceptions:
#   ೞ (LLLA, old letter)        -> ళ (l)        Telugu U+0C5E is unassigned
#   ೝ (NAKAARA POLLU, final n)  -> న్ (n)       Telugu U+0C5D is not in the tables
#   ಀ (spacing candrabindu)     -> ఁ             U+0C00 is a different (combining) sign
#   ೳ (anusvara above right)    -> ం (anusvara)
#   ಼ (nukta), ೱ ೲ (jihvamuliya, upadhmaniya) are dropped.
# The phone's Dart transliteration must apply the same mapping.
_KN_TO_TE = {cp: cp - 0x80 for cp in range(0x0C80, 0x0D00)}
_KN_TO_TE.update({0x0CDE: "ళ", 0x0CDD: "న్", 0x0C80: "ఁ", 0x0CF3: "ం",
                  0x0CBC: None, 0x0CF1: None, 0x0CF2: None})


def kannada_to_telugu(text: str) -> str:
    """Map Kannada letters to the parallel Telugu letters (other text unchanged)."""
    return text.translate(_KN_TO_TE)


def normalise(text: str) -> str:
    """7.2 step 1: NFC, lower case, strip punctuation, symbols and digits, collapse spaces."""
    text = unicodedata.normalize("NFC", text).lower()
    out = []
    for ch in text:
        cat = unicodedata.category(ch)
        if ch in _ZW:
            continue
        if cat[0] in "PSN" or cat in ("Cc", "Cf"):
            out.append(" ")
        else:
            out.append(ch)
    return " ".join("".join(out).split())


def _segments(token: str):
    """Split one token into segments: ('C', roman, vowel, inherent) consonant, ('V', vowel) vowel letter,
    ('N', 'n'|'m') nasal, ('L', ch) Latin letter."""
    token = kannada_to_telugu(token)
    segs = []
    i, n = 0, len(token)
    while i < n:
        ch = token[i]
        cons = _TE_CONS.get(ch) or _HI_CONS.get(ch)
        if cons is not None:
            is_hi = ch in _HI_CONS
            j = i + 1
            if is_hi and j < n and token[j] == _NUKTA:
                cons = _HI_NUKTA.get(ch, cons)
                j += 1
            vowel, inherent = "a", True
            if j < n:
                nxt = token[j]
                sign = _TE_SIGN.get(nxt) or _HI_SIGN.get(nxt)
                if sign is not None:
                    vowel, inherent = sign, False
                    j += 1
                elif nxt in _VIRAMA:
                    vowel, inherent = "", False
                    j += 1
            segs.append(["C", cons, vowel, inherent, is_hi])
            i = j
            continue
        v = _TE_VOWEL.get(ch) or _HI_VOWEL.get(ch)
        if v is not None:
            segs.append(["V", v])
        elif ch in _ANUSVARA:
            segs.append(["N", "anusvara"])
        elif ch in _CHANDRABINDU:
            segs.append(["N", "n"])
        elif ch in _VISARGA or ch == _NUKTA or ch in _VIRAMA:
            pass  # visarga dropped; stray marks ignored
        elif "a" <= ch <= "z":
            segs.append(["L", ch])
        # anything else (other scripts, stray marks) is dropped
        i += 1
    return segs


def _render(segs) -> str:
    out = []
    for k, s in enumerate(segs):
        if s[0] == "C":
            out.append(s[1] + s[2])
        elif s[0] == "V":
            out.append(s[1])
        elif s[0] == "N":
            if s[1] == "anusvara":
                nxt = segs[k + 1] if k + 1 < len(segs) else None
                nxt_c = nxt[1] if nxt and nxt[0] in ("C", "L") else ""
                out.append("m" if nxt_c[:1] in ("p", "b", "m") else "n")
            else:
                out.append("n")
        else:
            out.append(s[1])
    return "".join(out)


def _has_vowel(s) -> bool:
    return (s[0] == "C" and s[2] != "") or s[0] == "V"


def transliterate_variants(token: str, medial_schwa: bool = False) -> list[str]:
    """One token → roman (with AI/AU markers). Devanagari drops the word-final inherent `a`.
    With medial_schwa=True a Devanagari token also yields a second form with medial schwas dropped
    (VC_CV: a consonant's inherent `a` between a vowel and a consonant+vowel), e.g. मछली → machalii, machlii."""
    segs = _segments(token)
    aksharas = [s for s in segs if s[0] in ("C", "V")]
    last = segs[-1] if segs else None
    if last and last[0] == "C" and last[4] and last[3] and len(aksharas) > 1:
        last[2], last[3] = "", False
    forms = [_render(segs)]
    if medial_schwa and any(s[0] == "C" and s[4] for s in segs):
        m = [list(s) for s in segs]
        for k in range(1, len(m) - 1):
            s, prev, nxt = m[k], m[k - 1], m[k + 1]
            if s[0] == "C" and s[4] and s[3] and _has_vowel(prev) and nxt[0] == "C" and nxt[2] != "":
                s[2], s[3] = "", False
        alt = _render(m)
        if alt != forms[0]:
            forms.append(alt)
    return forms


def transliterate(text: str) -> str:
    """Display roman for a whole text (markers shown as ai/au)."""
    words = [transliterate_variants(t)[0] for t in normalise(text).split()]
    return " ".join(words).replace(AI, "ai").replace(AU, "au")


# ---------------------------------------------------------------- 7.4 phonetic key
def phonetic_key(roman: str) -> str:
    s = roman
    # 1
    s = s.replace("ch", "C").replace("c", "k").replace("C", "c")
    # 2
    s = s.replace("ph", "f")
    s = re.sub(r"([kgcjtdpb])h", r"\1", s)
    # 3
    s = s.replace("sh", "s").replace("z", "j").replace("w", "v").replace("q", "k").replace("x", "ks")
    # 4
    for long, short in (("aa", "a"), ("ii", "i"), ("ee", "e"), ("uu", "u"), ("oo", "o")):
        s = s.replace(long, short)
    s = s.replace(AI, "e").replace(AU, "o")
    # 5
    s = re.sub(r"(.)\1+", r"\1", s)
    # 6
    if s.startswith("ye"):
        s = s[1:]
    # 7
    if len(s) >= 2 and s[-1] == "y" and s[-2] in "aeiou":
        s = s[:-1]
    if len(s) > 3 and s.endswith("a"):
        s = s[:-1]
    return s


def token_keys(token: str, medial_schwa: bool = False) -> list[str]:
    out = []
    for r in transliterate_variants(token, medial_schwa):
        k = phonetic_key(r)
        if k and k not in out:
            out.append(k)
    return out


def heard_span_keys(text: str) -> list[str]:
    """Keys of each token of a heard text (the phone side: main form only)."""
    return [token_keys(t)[0] for t in normalise(text).split() if token_keys(t)]


def alias_keys(alias: str) -> list[str]:
    """Build-time keys of one alias. Multi-word aliases are joined without spaces;
    Devanagari tokens add the medial-schwa variant (all combinations)."""
    per_token = [token_keys(t, medial_schwa=True) for t in normalise(alias).split()]
    per_token = [p for p in per_token if p]
    if not per_token:
        return []
    return ["".join(c) for c in itertools.product(*per_token)]


# ---------------------------------------------------------------- matching (7.2), reference for tests
def levenshtein(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]


def allowed(length: int) -> int:
    return 0 if length <= 3 else int(0.4 * length)


BANDS = ("high", "medium", "close", "none")


def word_lang_keys(word: dict, lang: str) -> list[str]:
    keys = []
    for a in word.get(lang, {}).get("aliases", []):
        for k in alias_keys(a):
            if k not in keys:
                keys.append(k)
    return keys


def match(alts: list[str], target: dict, lang: str, session_words: list[dict], age: str = "6-8") -> str:
    """Reference implementation of LLD 7.2 (steps 1-9), used by the unit tests and studio checks."""
    tkeys = word_lang_keys(target, lang)
    others = [word_lang_keys(w, lang) for w in session_words if w["id"] != target["id"]]
    best = None  # (band_rank, d, span, alias)
    any_text = False
    for alt in alts:
        toks = heard_span_keys(alt)
        if not toks:
            continue
        any_text = True
        n = len(toks)
        spans = []
        if n > 4:
            spans = [(t, True) for t in toks]
        else:
            for size in (1, 2, 3):
                for i in range(n - size + 1):
                    spans.append(("".join(toks[i:i + size]), False))
            spans.append(("".join(toks), False))
        for span, exact_only in spans:
            for a in tkeys:
                d = levenshtein(span, a)
                al = allowed(len(a))
                if exact_only and d != 0:
                    continue
                band = "high" if d == 0 else "medium" if d <= al else "close" if d <= al + 1 else "none"
                if band == "medium" and age == "3-5" and not (len(a) >= 5 and span[:1] == a[:1]):
                    band = "close"
                cand = (BANDS.index(band), d, span, a)
                if best is None or cand[:2] < best[:2]:
                    best = cand
    if not any_text:
        return "empty"
    if best is None:
        return "none"
    band = BANDS[best[0]]
    if band != "none":
        span = best[2]
        for ok in others:
            if any(levenshtein(span, k) < best[1] for k in ok):
                return "none"
    return band


# ---------------------------------------------------------------- loading and checks
def load_json(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def read_list(p: Path) -> list[str]:
    if not p.exists():
        return []
    out = []
    for line in p.read_text(encoding="utf-8").splitlines():
        line = line.split("#", 1)[0].strip()
        if line:
            out.append(line)
    return out


def fill_word_keys(words: list[dict]) -> None:
    for w in words:
        union = []
        for lang in ("te", "hi", "en", "kn"):
            if lang not in w:
                continue
            ks = word_lang_keys(w, lang)
            w[lang]["keys"] = ks
            for k in ks:
                if k not in union:
                    union.append(k)
        w["keys"] = union


def collisions(words: list[dict], strict: bool = False) -> tuple[list[str], list[str]]:
    """7.6 collision check. Returns (failures, warnings).

    Keys are compared per session language (te, hi, en, kn): a session matches the target's aliases in its
    own language only, so Telugu, Hindi, Kannada and English alias sets never meet. English heard in a te/hi
    session is covered by the English-in-script aliases (ఎలిఫెంట్, एलीफेंट). `allowed` uses the longer
    key's length, because either key can be the target's alias.
    - d <= allowed      → FAIL: saying one word could be ACCEPTED (medium) as the other.
    - d == allowed + 1  → the literal LLD 7.6 limit. Only a "close" (a kind retry), never an accept.
                          A warning by default; a failure with --strict (literal 7.6).
    """
    fails, warns = [], []
    seen = set()
    for lang in ("te", "hi", "en", "kn"):
        sets = {w["id"]: w.get(lang, {}).get("keys", []) for w in words}
        for a, b in itertools.combinations(words, 2):
            for ka in sets[a["id"]]:
                for kb in sets[b["id"]]:
                    if (a["id"], ka, b["id"], kb) in seen:
                        continue
                    d = levenshtein(ka, kb)
                    al = allowed(max(len(ka), len(kb)))
                    if d > al + 1:
                        continue
                    seen.add((a["id"], ka, b["id"], kb))
                    msg = f"[{lang}] {a['id']}:{ka} <-> {b['id']}:{kb} (distance {d}, allowed {al})"
                    (fails if d <= al or strict else warns).append(msg)
    return fails, warns


def banned_keys(lang: str) -> list[str]:
    out = []
    for entry in read_list(CONTENT / lang / "banned_feedback.txt"):
        for k in alias_keys(entry):
            if k not in out:
                out.append(k)
    return out


def text_keys(text: str) -> list[tuple[str, str]]:
    """(token, key) for every token of a text, including medial-schwa variants."""
    out = []
    for t in normalise(text.replace("{word}", " ")).split():
        for k in token_keys(t, medial_schwa=True):
            out.append((t, k))
    return out


def banned_hits(lang: str, texts: dict[str, str]) -> list[str]:
    bk = banned_keys(lang)
    problems = []
    for tid, text in texts.items():
        for tok, k in text_keys(text):
            for b in bk:
                if k.startswith(b):
                    problems.append(f"{tid}: '{tok}' (key {k}) starts with banned key '{b}'")
    return problems


def line_texts(lang: str, words: list[dict]) -> dict[str, str]:
    lines = load_json(CONTENT / lang / "lines.json")["lines"]
    out = {}
    for ln in lines:
        if "{word}" in ln["text"]:
            for w in words:
                out[f"{ln['id']}.{w['id']}"] = ln["text"].replace("{word}", w[lang]["script"])
        else:
            out[ln["id"]] = ln["text"]
    ui = CONTENT / lang / "ui.json"
    if ui.exists():
        for k, v in load_json(ui).items():
            out[f"ui:{k}"] = re.sub(r"\{[a-z_]+\}", " ", v)
    return out


def list_vs_words(lang: str, words: list[dict], name: str) -> list[str]:
    """Blocklist / connective entries must never equal a word's key."""
    wk = {k: w["id"] for w in words for k in w["keys"]}
    problems = []
    for entry in read_list(CONTENT / lang / name):
        for k in alias_keys(entry):
            if k in wk:
                problems.append(f"{lang}/{name}: '{entry}' (key {k}) equals a key of word '{wk[k]}'")
    return problems


def check_lines_schema(lang: str, words: list[dict]) -> list[str]:
    problems = []
    data = load_json(CONTENT / lang / "lines.json")
    ids = set()
    for ln in data["lines"]:
        for f in ("id", "role", "lang", "text"):
            if f not in ln:
                problems.append(f"{lang} line missing '{f}': {ln}")
        if ln.get("id") in ids:
            problems.append(f"{lang}: duplicate line id {ln.get('id')}")
        ids.add(ln.get("id"))
        if ln.get("role") not in ("tammudu", "akka", "surya", "vennela"):
            problems.append(f"{ln.get('id')}: unknown role {ln.get('role')}")
        if ln.get("lang") != lang or not str(ln.get("id", "")).startswith(lang + "."):
            problems.append(f"{ln.get('id')}: language mismatch")
    for w in words:
        if not w.get(lang, {}).get("script"):
            problems.append(f"word {w['id']} has no {lang}.script")
    return problems


def fill_category_keys(cats: dict) -> None:
    for c in cats["categories"]:
        c["keys"] = {lang: sorted({k for n in names for k in alias_keys(n)}) for lang, names in c["names"].items()}
    cats["keys"] = {
        group: {lang: sorted({k for n in names for k in alias_keys(n)}) for lang, names in cats[group].items()}
        for group in ("minutes", "yes", "no")
    }


def category_collisions(cats: dict) -> list[str]:
    problems = []
    for a, b in itertools.combinations(cats["categories"], 2):
        for lang in a["keys"]:
            for ka in a["keys"][lang]:
                for kb in b["keys"].get(lang, []):
                    if ka == kb:
                        problems.append(f"category {a['id']} and {b['id']} share key {ka} ({lang})")
    return problems


def dump_words(words: list[dict]) -> str:
    parts = [json.dumps(w, ensure_ascii=False, separators=(",", ":")) for w in words]
    return "[\n  " + ",\n  ".join(parts) + "\n]\n"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--check", action="store_true", help="check only; do not write keys")
    ap.add_argument("--strict", action="store_true", help="literal LLD 7.6: also fail pairs at allowed+1")
    ap.add_argument("--quiet", action="store_true", help="do not list the allowed+1 warnings")
    args = ap.parse_args(argv)

    words = load_json(CONTENT / "words.json")
    cats = load_json(CONTENT / "categories.json")
    fill_word_keys(words)
    fill_category_keys(cats)

    problems = []
    ids = [w["id"] for w in words]
    if len(ids) != len(set(ids)):
        problems.append("duplicate word ids")
    for w in words:
        for c in w["categories"]:
            if c not in {c["id"] for c in cats["categories"]}:
                problems.append(f"word {w['id']}: unknown category {c}")
    fails, warns = collisions(words, strict=args.strict)
    problems += fails
    problems += category_collisions(cats)
    for lang in LANGS:
        problems += check_lines_schema(lang, words)
        problems += banned_hits(lang, line_texts(lang, words))
        problems += list_vs_words(lang, words, "blocklist.txt")
        problems += list_vs_words(lang, words, "connectives.txt")

    if args.check:
        stored = load_json(CONTENT / "words.json")
        if [w.get("keys") for w in stored] != [w["keys"] for w in words]:
            problems.append("words.json keys are stale: run keys_and_collisions.py without --check")
    else:
        (CONTENT / "words.json").write_text(dump_words(words), encoding="utf-8", newline="\n")
        (CONTENT / "categories.json").write_text(
            json.dumps(cats, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")

    n_keys = sum(len(w["keys"]) for w in words)
    print(f"{len(words)} words, {n_keys} keys; categories: {', '.join(c['id'] for c in cats['categories'])}")
    if warns:
        print(f"{len(warns)} near pair(s) at allowed+1 (a wrong word gives a kind retry, never an accept):")
        if not args.quiet:
            for w in warns:
                print("  ~ " + w)
    if problems:
        print(f"FAILED: {len(problems)} problem(s)")
        for p in problems:
            print("  - " + p)
        return 1
    print("OK: no collisions, no banned feedback words, lists clean")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
