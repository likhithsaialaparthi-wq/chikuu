// Phonetic key (LLD 7.4), applied to ONE roman token, in this order.
import 'translit.dart';

String phoneticKey(String token) {
  var s = token.toLowerCase();
  // 1. ch -> C, c -> k, C -> c
  s = s.replaceAll('ch', 'C').replaceAll('c', 'k').replaceAll('C', 'c');
  // 2. ph -> f; drop h after k g c j t d p b (aspiration)
  s = s.replaceAll('ph', 'f').replaceAllMapped(RegExp('([kgcjtdpb])h'), (m) => m[1]!);
  // 3. sh -> s; z -> j; w -> v; q -> k; x -> ks
  s = s
      .replaceAll('sh', 's')
      .replaceAll('z', 'j')
      .replaceAll('w', 'v')
      .replaceAll('q', 'k')
      .replaceAll('x', 'ks');
  // 4. long vowels; letter-pairs ai/au from transliteration -> e/o
  s = s
      .replaceAll('aa', 'a')
      .replaceAll('ii', 'i')
      .replaceAll('ee', 'e')
      .replaceAll('uu', 'u')
      .replaceAll('oo', 'o')
      .replaceAll(aiMark, 'e')
      .replaceAll(auMark, 'o');
  // 5. double letters -> single
  s = s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  // 6. word-initial ye -> e
  if (s.startsWith('ye')) s = s.substring(1);
  // 7. drop a final y after a vowel; drop a final a if longer than 3 letters
  if (s.length >= 2 && s.endsWith('y') && 'aeiou'.contains(s[s.length - 2])) {
    s = s.substring(0, s.length - 1);
  }
  if (s.length > 3 && s.endsWith('a')) s = s.substring(0, s.length - 1);
  return s;
}
