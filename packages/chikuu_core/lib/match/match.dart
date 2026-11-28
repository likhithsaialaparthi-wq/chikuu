// Word matching (LLD 7.1, 7.2).
import 'dart:math';

import '../content/word.dart';
import 'phonetic_key.dart';
import 'translit.dart';

class Alt {
  final String text;
  final double? conf;
  const Alt(this.text, [this.conf]);
  @override
  String toString() => 'Alt($text${conf == null ? '' : ', $conf'})';
}

enum Band { high, medium, close, none, empty }

class MatchResult {
  final Band band;
  final String? heardSpan; // the roman span that gave the best match
  final int distance;
  const MatchResult(this.band, {this.heardSpan, this.distance = 0});
  @override
  String toString() => 'MatchResult($band, span=$heardSpan, d=$distance)';
}

// ---- normalising ------------------------------------------------------------

bool _isLetter(int c) =>
    (c >= 0x61 && c <= 0x7A) || // a-z (after lower-casing)
    ((isTelugu(c) || isDevanagari(c)) && !_isIndicDigitOrPunct(c));

bool _isIndicDigitOrPunct(int c) =>
    (c >= 0x0C66 && c <= 0x0C6F) || // Telugu digits
    (c >= 0x0966 && c <= 0x096F) || // Devanagari digits
    c == 0x0964 || c == 0x0965 || c == 0x0970; // danda, double danda, abbreviation

/// LLD 7.2 step 1: lower case, strip punctuation and digits, collapse spaces.
/// (Dart has no NFC; the transliterator accepts both composed and decomposed
/// nukta letters and the decomposed Telugu ai sign, which covers what
/// recognisers send.)
String normalise(String s) {
  final lower = s.toLowerCase();
  final b = StringBuffer();
  for (final c in lower.runes) {
    b.write(_isLetter(c) ? String.fromCharCode(c) : ' ');
  }
  return b.toString().trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).join(' ');
}

List<String> tokenise(String s) {
  final n = normalise(s);
  return n.isEmpty ? const [] : n.split(' ');
}

/// Key of one heard token (main transliteration only).
String tokenKey(String token) => phoneticKey(translit(token));

/// All keys of an alias (multi-word aliases are joined without spaces). A
/// Devanagari alias also gets its medial-schwa-dropped key (LLD 7.3).
Set<String> aliasKeys(String alias) {
  final toks = tokenise(alias);
  if (toks.isEmpty) return const {};
  var acc = <String>{''};
  for (final t in toks) {
    final ks = translitVariants(t).map(phoneticKey).toSet();
    acc = {for (final a in acc) for (final k in ks) a + k};
  }
  return acc;
}

int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = min(min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
    }
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// Allowed edits for an alias key of length L (LLD 7.2 step 6).
int allowedFor(int l) => l <= 3 ? 0 : (0.4 * l).floor();

/// Precomputed alias keys for words in a session language.
class KeyIndex {
  final String lang;
  final Map<String, Set<String>> _keys = {};
  KeyIndex(this.lang);
  Set<String> keysOf(Word w) =>
      _keys.putIfAbsent(w.id, () => {for (final a in w.aliasesFor(lang)) ...aliasKeys(a)});
}

class _Span {
  final String key; // tokens' keys joined; the '|' separator is deleted for comparing
  final bool single;
  _Span(this.key, this.single);
}

List<_Span> _spans(List<String> keys) {
  final n = keys.length;
  final out = <_Span>[];
  for (var len = 1; len <= 3; len++) {
    for (var i = 0; i + len <= n; i++) {
      out.add(_Span(keys.sublist(i, i + len).join(), len == 1));
    }
  }
  if (n == 4) out.add(_Span(keys.join(), false));
  return out;
}

class _Best {
  final int d;
  final int allowed;
  final int aliasLen;
  final String aliasKey;
  final _Span span;
  final Alt alt;
  _Best(this.d, this.allowed, this.aliasLen, this.aliasKey, this.span, this.alt);
  bool betterThan(_Best? o) =>
      o == null || d < o.d || (d == o.d && allowed > o.allowed);
}

/// LLD 7.2. [lang] is the session language ('te' | 'hi' | 'en' or 'te-IN'...).
MatchResult match({
  required List<Alt> alts,
  required Word target,
  required List<Word> sessionWords,
  required AgeBand age,
  required String lang,
  KeyIndex? index,
}) {
  final idx = index ?? KeyIndex(shortLang(lang));
  final targetKeys = idx.keysOf(target);
  _Best? best;
  var anyTokens = false;

  for (final alt in alts) {
    final toks = tokenise(alt.text);
    if (toks.isEmpty) continue;
    anyTokens = true;
    final keys = toks.map(tokenKey).toList();
    final spans = toks.length > 4
        ? [for (final k in keys) _Span(k, true)]
        : _spans(keys);
    for (final sp in spans) {
      for (final ak in targetKeys) {
        final d = levenshtein(sp.key, ak);
        if (toks.length > 4 && d != 0) continue; // step 5: exact single-token only
        final cand = _Best(d, allowedFor(ak.length), ak.length, ak, sp, alt);
        if (cand.betterThan(best)) best = cand;
      }
    }
  }

  if (!anyTokens) return const MatchResult(Band.empty);
  if (best == null) return const MatchResult(Band.none, distance: 999);

  final b = best;
  Band band;
  if (b.d == 0) {
    band = Band.high;
  } else if (b.d <= b.allowed) {
    band = Band.medium;
  } else if (b.d <= b.allowed + 1) {
    band = Band.close;
  } else {
    band = Band.none;
  }

  // step 8: age 3-5 guard
  if (band == Band.medium && age == AgeBand.a3to5) {
    final firstOk = b.span.key.isNotEmpty && b.aliasKey.isNotEmpty && b.span.key[0] == b.aliasKey[0];
    if (!(b.aliasLen >= 5 && firstOk)) band = Band.close;
  }

  // step 9: collision guard, same span; a tie goes to the target
  if (band != Band.none) {
    for (final w in sessionWords) {
      if (w.id == target.id) continue;
      for (final k in idx.keysOf(w)) {
        if (levenshtein(b.span.key, k) < b.d) {
          return MatchResult(Band.none, heardSpan: b.span.key, distance: b.d);
        }
      }
    }
  }

  // step 10: low recogniser confidence
  if (band == Band.high && b.alt.conf != null && b.alt.conf! < 0.4) band = Band.medium;

  return MatchResult(band, heardSpan: b.span.key, distance: b.d);
}

/// Build-time style check (LLD 7.6): pairs of words whose alias keys are
/// within `allowed + 1` of each other. Returns human-readable problems.
List<String> collisionCheck(List<Word> words, String lang) {
  final idx = KeyIndex(shortLang(lang));
  final problems = <String>[];
  for (var i = 0; i < words.length; i++) {
    for (var j = i + 1; j < words.length; j++) {
      for (final a in idx.keysOf(words[i])) {
        for (final b in idx.keysOf(words[j])) {
          final allowed = allowedFor(max(a.length, b.length));
          if (levenshtein(a, b) <= allowed + 1) {
            problems.add('${words[i].id}/${words[j].id}: $a ~ $b');
          }
        }
      }
    }
  }
  return problems;
}
