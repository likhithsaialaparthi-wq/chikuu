import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'words.dart';

Band band(String heard, Word target, List<Word> session, String lang,
    {AgeBand age = AgeBand.a6to8, double? conf}) {
  return match(
    alts: [Alt(heard, conf)],
    target: target,
    sessionWords: session,
    age: age,
    lang: lang,
  ).band;
}

void main() {
  group('transliteration (LLD 7.3)', () {
    test('Telugu', () {
      expect(translit('ఏనుగు'), 'eenugu');
      expect(translit('ఎలిఫెంట్'), 'eliphent');
      expect(translit('పిల్లి'), 'pilli');
      expect(translit('మామిడి'), 'maamidi');
      expect(translit('కుక్క'), 'kukka');
      expect(displayRoman(translit('ఐదు')), 'aidu');
    });
    test('Devanagari: final schwa dropped, anusvara, nukta', () {
      expect(translit('हाथी'), 'haathii');
      expect(translit('बंदर'), 'bandar');
      expect(translit('गाय'), 'gaay');
      expect(translit('मछली'), 'machhalii');
      expect(translitVariants('मछली'), ['machhalii', 'machhlii']);
      expect(translit('पंप'), 'pamp'); // anusvara before p -> m
      expect(translit('सड़क'), 'sarak'); // ड़ with combining nukta
      expect(translit('ज़'), 'j');
      expect(translit('फ़'), 'f');
      expect(translit('ऑफिस'), 'ophis');
      expect(translit('हँस'), 'hans'); // chandrabindu -> n
    });
    test('Latin passes through', () {
      expect(translit('enugu'), 'enugu');
    });
  });

  group('phonetic key (LLD 7.4)', () {
    test('rules in order', () {
      expect(phoneticKey('cat'), 'kat');
      expect(phoneticKey('machli'), 'macli');
      expect(phoneticKey('haathi'), 'hati');
      expect(phoneticKey('hathi'), 'hati');
      expect(phoneticKey('yenugu'), 'enugu');
      expect(phoneticKey('eenugu'), 'enugu');
      expect(phoneticKey('kukka'), 'kuk'); // kuka -> final a dropped (4 letters)
      expect(phoneticKey('gaay'), 'ga');
      expect(phoneticKey('gai'), 'gai'); // Latin vowel pairs never merge
      expect(phoneticKey(translit('ఐదు')), 'edu'); // ai letter -> e
      expect(phoneticKey('elephant'), 'elefant');
      expect(phoneticKey('shaadi'), 'sadi');
      expect(phoneticKey('kela'), 'kel'); // final a dropped when > 3 letters
      expect(phoneticKey('ama'), 'ama'); // ... but not at 3
      expect(phoneticKey('box'), 'boks');
      expect(phoneticKey('water'), 'vater');
    });
  });

  group('LLD 7.5 test vectors', () {
    final teAnimals = [elephant, cat, dog, monkey, cow];
    final hiAnimals = [elephant, fish, monkey, cow, cat];

    test('enugu / ఏనుగు / enugulu -> high', () {
      for (final h in ['enugu', 'ఏనుగు', 'enugulu']) {
        expect(band(h, elephant, teAnimals, 'te-IN'), Band.high, reason: h);
      }
    });
    test('elephant ante enugu (both scripts) -> high', () {
      expect(band('elephant ante enugu', elephant, teAnimals, 'te-IN'), Band.high);
      expect(band('ఎలిఫెంట్ అంటే ఏనుగు', elephant, teAnimals, 'te-IN'), Band.high);
    });
    test('e nu gu -> high (3-token span)', () {
      expect(band('e nu gu', elephant, teAnimals, 'te-IN'), Band.high);
    });
    test('yenugu -> high', () {
      expect(band('yenugu', elephant, teAnimals, 'te-IN'), Band.high);
    });
    test('enuku, age 6-8 -> medium', () {
      expect(band('enuku', elephant, teAnimals, 'te-IN', age: AgeBand.a6to8), Band.medium);
    });
    test('haathi / hathi / हाथी -> high', () {
      for (final h in ['haathi', 'hathi', 'हाथी']) {
        expect(band(h, elephant, hiAnimals, 'hi-IN'), Band.high, reason: h);
      }
    });
    test('machli / मछली -> high (medial-schwa key)', () {
      for (final h in ['machli', 'मछली']) {
        expect(band(h, fish, hiAnimals, 'hi-IN'), Band.high, reason: h);
      }
    });
    test('bandar / बंदर -> high', () {
      for (final h in ['bandar', 'बंदर']) {
        expect(band(h, monkey, hiAnimals, 'hi-IN'), Band.high, reason: h);
      }
    });
    test('gai / गाय -> high', () {
      for (final h in ['gai', 'गाय']) {
        expect(band(h, cow, hiAnimals, 'hi-IN'), Band.high, reason: h);
      }
    });
    test('cat (en) -> high', () {
      expect(band('cat', cat, [cat, dog, elephant], 'en-IN'), Band.high);
    });
    test('pilli, cat te with dog -> high', () {
      expect(band('pilli', cat, [cat, dog], 'te-IN'), Band.high);
    });
    test('kukka, cat te with dog -> none (collision)', () {
      expect(band('kukka', cat, [cat, dog], 'te-IN'), Band.none);
    });
    test('amma idi, mango te age 3-5 -> not medium', () {
      expect(band('amma idi', mango, [mango, banana, apple], 'te-IN', age: AgeBand.a3to5),
          isNot(Band.medium));
    });
    test('mamidi pandu -> high', () {
      expect(band('mamidi pandu', mango, [mango, banana, apple], 'te-IN'), Band.high);
    });
    test('empty -> empty', () {
      expect(band('', elephant, teAnimals, 'te-IN'), Band.empty);
      expect(band('  ...  ', elephant, teAnimals, 'te-IN'), Band.empty);
    });
    test('more than 4 tokens, no exact key -> none', () {
      expect(band('I want to go to the park now please', elephant, teAnimals, 'te-IN'), Band.none);
    });
  });

  group('other rules', () {
    test('more than 4 tokens with an exact key -> high', () {
      expect(band('I think it is the enugu here', elephant, [elephant], 'te-IN'), Band.high);
    });
    test('confidence below 0.4 turns high into medium', () {
      expect(band('enugu', elephant, [elephant], 'te-IN', conf: 0.3), Band.medium);
      expect(band('enugu', elephant, [elephant], 'te-IN', conf: 0.9), Band.high);
    });
    test('age 3-5 medium needs first letter and L >= 5', () {
      // enuku vs enugu: first letter e, L 5 -> stays medium for 3-5
      expect(band('enuku', elephant, [elephant], 'te-IN', age: AgeBand.a3to5), Band.medium);
      // anugu: first letter differs -> close
      expect(band('anugu', elephant, [elephant], 'te-IN', age: AgeBand.a3to5), Band.close);
    });
    test('close band at allowed + 1', () {
      // enugu L=5 allowed 2; 3 edits -> close
      expect(band('inuka', elephant, [elephant], 'te-IN'), Band.close);
    });
    test('best alt wins across alternatives', () {
      final r = match(
          alts: const [Alt('banana'), Alt('enugu')],
          target: elephant,
          sessionWords: [elephant],
          age: AgeBand.a6to8,
          lang: 'te');
      expect(r.band, Band.high);
    });
    test('alias keys', () {
      expect(aliasKeys('मछली'), {'macali', 'macli'});
      expect(aliasKeys('mamidi pandu'), {'mamidipandu'});
    });
    test('collision check finds near pairs', () {
      expect(collisionCheck([cat, dog, elephant], 'te'), isEmpty);
      expect(collisionCheck([cat, cat2], 'te'), isNotEmpty);
    });
    test('yes words', () {
      expect(isYes(const [Alt('avunu')]), isTrue);
      expect(isYes(const [Alt('haan')]), isTrue);
      expect(isYes(const [Alt('kukka')]), isFalse);
    });
  });
}

final cat2 = Word(id: 'cat2', langs: {
  'te': const WordLang(roman: 'pili', aliases: ['pili'])
});
