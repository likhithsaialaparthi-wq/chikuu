// Telugu and Devanagari -> ASCII roman (LLD 7.3). Runs on the phone, no network.
//
// Output is lower-case roman, except two marker letters for the vowel letters
// ఐ/ऐ and ఔ/औ: [aiMark] and [auMark]. The phonetic key turns them into e / o,
// while Latin "ai"/"au" typed by a recogniser are never merged (LLD 7.4 step 4).
// Use [displayRoman] to turn the markers back into "ai"/"au" for people.

const String aiMark = 'æ';
const String auMark = 'œ';

String displayRoman(String s) => s.replaceAll(aiMark, 'ai').replaceAll(auMark, 'au');

enum _Script { te, hi }

bool isTelugu(int c) => c >= 0x0C00 && c <= 0x0C7F;
bool isDevanagari(int c) => c >= 0x0900 && c <= 0x097F;

// ---- tables ---------------------------------------------------------------

const Map<int, String> _teVowels = {
  0x0C05: 'a', 0x0C06: 'aa', 0x0C07: 'i', 0x0C08: 'ii', 0x0C09: 'u', 0x0C0A: 'uu',
  0x0C0B: 'ru', 0x0C0C: 'lu', 0x0C0E: 'e', 0x0C0F: 'ee', 0x0C10: aiMark, 0x0C12: 'o',
  0x0C13: 'oo', 0x0C14: auMark, 0x0C60: 'ruu',
};
const Map<int, String> _teCons = {
  0x0C15: 'k', 0x0C16: 'kh', 0x0C17: 'g', 0x0C18: 'gh', 0x0C19: 'n',
  0x0C1A: 'ch', 0x0C1B: 'chh', 0x0C1C: 'j', 0x0C1D: 'jh', 0x0C1E: 'n',
  0x0C1F: 't', 0x0C20: 'th', 0x0C21: 'd', 0x0C22: 'dh', 0x0C23: 'n',
  0x0C24: 't', 0x0C25: 'th', 0x0C26: 'd', 0x0C27: 'dh', 0x0C28: 'n', 0x0C29: 'n',
  0x0C2A: 'p', 0x0C2B: 'ph', 0x0C2C: 'b', 0x0C2D: 'bh', 0x0C2E: 'm',
  0x0C2F: 'y', 0x0C30: 'r', 0x0C31: 'r', 0x0C32: 'l', 0x0C33: 'l', 0x0C34: 'l',
  0x0C35: 'v', 0x0C36: 'sh', 0x0C37: 'sh', 0x0C38: 's', 0x0C39: 'h',
};
const Map<int, String> _teSigns = {
  0x0C3E: 'aa', 0x0C3F: 'i', 0x0C40: 'ii', 0x0C41: 'u', 0x0C42: 'uu', 0x0C43: 'ru',
  0x0C44: 'ruu', 0x0C46: 'e', 0x0C47: 'ee', 0x0C48: aiMark, 0x0C4A: 'o', 0x0C4B: 'oo',
  0x0C4C: auMark,
};

const Map<int, String> _hiVowels = {
  0x0905: 'a', 0x0906: 'aa', 0x0907: 'i', 0x0908: 'ii', 0x0909: 'u', 0x090A: 'uu',
  0x090B: 'ri', 0x090D: 'e', 0x090E: 'e', 0x090F: 'e', 0x0910: aiMark, 0x0911: 'o',
  0x0912: 'o', 0x0913: 'o', 0x0914: auMark, 0x0960: 'rii',
};
const Map<int, String> _hiCons = {
  0x0915: 'k', 0x0916: 'kh', 0x0917: 'g', 0x0918: 'gh', 0x0919: 'n',
  0x091A: 'ch', 0x091B: 'chh', 0x091C: 'j', 0x091D: 'jh', 0x091E: 'n',
  0x091F: 't', 0x0920: 'th', 0x0921: 'd', 0x0922: 'dh', 0x0923: 'n',
  0x0924: 't', 0x0925: 'th', 0x0926: 'd', 0x0927: 'dh', 0x0928: 'n', 0x0929: 'n',
  0x092A: 'p', 0x092B: 'ph', 0x092C: 'b', 0x092D: 'bh', 0x092E: 'm',
  0x092F: 'y', 0x0930: 'r', 0x0931: 'r', 0x0932: 'l', 0x0933: 'l', 0x0934: 'l',
  0x0935: 'v', 0x0936: 'sh', 0x0937: 'sh', 0x0938: 's', 0x0939: 'h',
  // precomposed nukta letters
  0x0958: 'k', 0x0959: 'kh', 0x095A: 'g', 0x095B: 'j', 0x095C: 'r', 0x095D: 'r',
  0x095E: 'f', 0x095F: 'y',
};
const Map<int, String> _hiSigns = {
  0x093E: 'aa', 0x093F: 'i', 0x0940: 'ii', 0x0941: 'u', 0x0942: 'uu', 0x0943: 'ri',
  0x0944: 'rii', 0x0945: 'e', 0x0946: 'e', 0x0947: 'e', 0x0948: aiMark, 0x0949: 'o',
  0x094A: 'o', 0x094B: 'o', 0x094C: auMark,
};
// nukta (U+093C) applied to a base consonant
const Map<int, String> _hiNukta = {
  0x0915: 'k', 0x0916: 'kh', 0x0917: 'g', 0x091C: 'j', 0x0921: 'r', 0x0922: 'r',
  0x092B: 'f', 0x092F: 'y',
};

// ---- units ----------------------------------------------------------------

sealed class _U {}

class _Cons extends _U {
  String roman;
  String? vowel; // explicit vowel sign; '' after a virama
  int base;
  _Cons(this.roman, this.base);
  bool get inherent => vowel == null;
}

class _Vowel extends _U {
  final String roman;
  _Vowel(this.roman);
}

class _Anusvara extends _U {}

class _Raw extends _U {
  final String text;
  _Raw(this.text);
}

List<_U> _parse(String s, _Script script) {
  final vowels = script == _Script.te ? _teVowels : _hiVowels;
  final cons = script == _Script.te ? _teCons : _hiCons;
  final signs = script == _Script.te ? _teSigns : _hiSigns;
  final virama = script == _Script.te ? 0x0C4D : 0x094D;
  final anusvara = script == _Script.te ? 0x0C02 : 0x0902;
  final chandra = script == _Script.te ? 0x0C01 : 0x0901;
  final visarga = script == _Script.te ? 0x0C03 : 0x0903;

  final out = <_U>[];
  final cps = s.runes.toList();
  for (var i = 0; i < cps.length; i++) {
    final c = cps[i];
    final last = out.isEmpty ? null : out.last;
    if (cons.containsKey(c)) {
      out.add(_Cons(cons[c]!, c));
    } else if (signs.containsKey(c)) {
      var v = signs[c]!;
      // decomposed Telugu ai: ె + ౖ
      if (c == 0x0C46 && i + 1 < cps.length && cps[i + 1] == 0x0C56) {
        v = aiMark;
        i++;
      }
      if (last is _Cons && last.vowel == null) {
        last.vowel = v;
      } else {
        out.add(_Vowel(v));
      }
    } else if (c == virama) {
      if (last is _Cons) last.vowel = '';
    } else if (vowels.containsKey(c)) {
      out.add(_Vowel(vowels[c]!));
    } else if (c == anusvara) {
      out.add(_Anusvara());
    } else if (c == chandra) {
      out.add(_Raw('n'));
    } else if (c == visarga) {
      // dropped
    } else if (c == 0x093C) {
      // nukta
      if (last is _Cons && _hiNukta.containsKey(last.base)) last.roman = _hiNukta[last.base]!;
    } else if (script == _Script.hi && c == 0x0972) {
      out.add(_Vowel('o')); // ॲ
    } else if (isTelugu(c) || isDevanagari(c)) {
      // length marks, digits, signs we do not need: ignore
    } else {
      out.add(_Raw(String.fromCharCode(c)));
    }
  }
  return out;
}

bool _endsInVowel(_U u, {required bool finalDropped}) {
  if (u is _Vowel) return true;
  if (u is _Cons) {
    if (u.vowel == null) return !finalDropped;
    return u.vowel!.isNotEmpty;
  }
  return false;
}

String _render(List<_U> units, _Script script, {required bool dropMedialSchwa}) {
  final b = StringBuffer();
  final lastConsIdx = units.lastIndexWhere((u) => u is _Cons);
  final lastIdx = units.length - 1;
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    switch (u) {
      case _Cons():
        b.write(u.roman);
        if (u.vowel != null) {
          b.write(u.vowel);
        } else {
          final isFinal = i == lastIdx || (i == lastConsIdx && i == lastIdx);
          if (script == _Script.hi && isFinal) {
            // Devanagari: word-final inherent a is dropped
          } else if (script == _Script.hi && dropMedialSchwa && i > 0 && i < lastIdx) {
            // VC[a]CV -> VCCV
            final prev = units[i - 1];
            final next = units[i + 1];
            final prevV = _endsInVowel(prev, finalDropped: false);
            final nextCV = next is _Cons && next.vowel != null && next.vowel!.isNotEmpty;
            if (!(prevV && nextCV)) b.write('a');
          } else {
            b.write('a');
          }
        }
      case _Vowel():
        b.write(u.roman);
      case _Anusvara():
        final next = i + 1 < units.length ? units[i + 1] : null;
        final labial = next is _Cons && 'pbm'.contains(next.roman[0]);
        b.write(labial ? 'm' : 'n');
      case _Raw():
        b.write(u.text);
    }
  }
  return b.toString();
}

_Script? _scriptOf(String token) {
  for (final c in token.runes) {
    if (isTelugu(c)) return _Script.te;
    if (isDevanagari(c)) return _Script.hi;
  }
  return null;
}

/// Transliterates one token. Latin tokens pass through unchanged.
String translit(String token) => translitVariants(token).first;

/// The main transliteration first; for Devanagari, also the variant with medial
/// schwas dropped when it differs (मछली -> machhalii, machhlii). Used for alias keys.
List<String> translitVariants(String token) {
  final script = _scriptOf(token);
  if (script == null) return [token];
  final units = _parse(token, script);
  final main = _render(units, script, dropMedialSchwa: false);
  if (script == _Script.te) return [main];
  final medial = _render(units, script, dropMedialSchwa: true);
  return medial == main ? [main] : [main, medial];
}
