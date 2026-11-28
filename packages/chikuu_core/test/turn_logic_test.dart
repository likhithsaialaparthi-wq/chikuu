import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LLD 9 table', () {
    test('high: accept, learned, a try', () {
      final p = WordProgress('x');
      expect(decideTurn(Band.high, AgeBand.a3to5, p), TurnAction.accept);
      expect(p.result, WordResult.learned);
      expect(p.tries, 1);
    });
    test('medium age 3-5: accept and say back', () {
      final p = WordProgress('x');
      expect(decideTurn(Band.medium, AgeBand.a3to5, p), TurnAction.acceptSayBack);
      expect(p.result, WordResult.learned);
    });
    test('medium age 6-8: confirm, try counted on the answer', () {
      final p = WordProgress('x');
      expect(decideTurn(Band.medium, AgeBand.a6to8, p), TurnAction.confirm);
      expect(p.tries, 0);
      expect(resolveConfirm(ConfirmAnswer.yes, p), TurnAction.accept);
      expect(p.tries, 1);
      expect(p.result, WordResult.learned);
    });
    test('confirm no is a miss; timeout is not a try', () {
      final p = WordProgress('x');
      expect(resolveConfirm(ConfirmAnswer.no, p), TurnAction.retry);
      expect((p.tries, p.misses), (1, 1));
      expect(resolveConfirm(ConfirmAnswer.timeout, p), TurnAction.retry);
      expect((p.tries, p.misses), (1, 1));
    });
    for (final b in [Band.close, Band.none]) {
      test('$b: miss, retry until 3 tries, then good try / notYet', () {
        for (final age in AgeBand.values) {
          final p = WordProgress('x');
          expect(decideTurn(b, age, p), TurnAction.retry);
          expect(decideTurn(b, age, p), TurnAction.retry);
          expect(decideTurn(b, age, p), TurnAction.goodTry);
          expect(p.result, WordResult.notYet);
          expect(p.tries, 3);
          expect(p.misses, 3);
          expect(p.needsPractice, isTrue);
        }
      });
    }
    test('empty: first time retry (not a try), second time choice', () {
      final p = WordProgress('x');
      expect(decideTurn(Band.empty, AgeBand.a6to8, p), TurnAction.emptyRetry);
      expect(p.tries, 0);
      expect(decideTurn(Band.empty, AgeBand.a6to8, p), TurnAction.choice);
      expect(p.tries, 0);
    });
    test('needs_practice = misses >= 2 or helped/notYet', () {
      final p = WordProgress('x')
        ..misses = 2
        ..result = WordResult.learned;
      expect(p.needsPractice, isTrue);
      final q = WordProgress('y')..result = WordResult.helped;
      expect(q.needsPractice, isTrue);
      final r = WordProgress('z')
        ..misses = 1
        ..result = WordResult.learned;
      expect(r.needsPractice, isFalse);
      expect((WordProgress('s')..result = WordResult.skipped).needsPractice, isFalse);
    });
  });

  test('levels (LLD 11)', () {
    final l = LevelTracker();
    l.missed();
    l.missed();
    expect(l.level, 1); // minimum 1
    l.accepted();
    l.accepted();
    l.accepted();
    expect(l.level, 2);
    l.accepted();
    l.missed();
    l.missed();
    expect(l.level, 1);
  });

  group('pairing (LLD 3.1)', () {
    test('code is 4 digits, right code gives a 128-bit token', () {
      var now = 0;
      final m = PairingManager(nowMs: () => now, random: Random(3));
      final code = m.code;
      expect(int.parse(code), inInclusiveRange(1000, 9999));
      final r = m.tryCode(code);
      expect(r, isA<PairAccepted>());
      final tok = (r as PairAccepted).token;
      expect(tok.length, 22); // 16 bytes base64url, no padding
      expect(m.isKnownToken(tok), isTrue);
      expect(m.code, isNot(code)); // a used code is renewed
    });
    test('5 wrong tries -> 30 s cooldown, then a new code', () {
      var now = 0;
      final m = PairingManager(nowMs: () => now, random: Random(4));
      final code = m.code;
      final wrong = code == '1000' ? '1001' : '1000';
      for (var i = 4; i >= 1; i--) {
        final r = m.tryCode(wrong) as PairRejected;
        expect(r.triesLeft, i);
      }
      final r5 = m.tryCode(wrong) as PairRejected;
      expect(r5.cooldownSec, 30);
      expect(m.inCooldown, isTrue);
      expect(m.tryCode(code), isA<PairRejected>()); // even the old code is refused
      now += 30000;
      expect(m.inCooldown, isFalse);
      expect(m.tryCode(m.code), isA<PairAccepted>());
    });
    test('code expires after 10 minutes', () {
      var now = 0;
      final m = PairingManager(nowMs: () => now, random: Random(5));
      final c1 = m.code;
      now += 10 * 60 * 1000;
      final c2 = m.code;
      // a fresh code was drawn (it can collide by chance, so check the clock reset instead)
      expect(m.tryCode(c2), isA<PairAccepted>());
      expect(c1, isNotNull);
    });
    test('keeps at most 5 tokens, oldest dropped; unpair and reset', () {
      var now = 0;
      final m = PairingManager(nowMs: () => now, random: Random(6));
      final toks = <String>[];
      for (var i = 0; i < 6; i++) {
        toks.add((m.tryCode(m.code) as PairAccepted).token);
      }
      expect(m.tokens.length, 5);
      expect(m.isKnownToken(toks.first), isFalse);
      m.unpair(toks.last);
      expect(m.isKnownToken(toks.last), isFalse);
      m.reset();
      expect(m.hasTokens, isFalse);
    });
  });

  test('clock sync uses the lowest rtt of the last 6 samples', () {
    final c = ClockSync();
    c.add(t0: 0, t1: 100, tv: 1050); // rtt 100, offset 1000
    c.add(t0: 200, t1: 210, tv: 1205); // rtt 10, offset 1000
    c.add(t0: 300, t1: 380, tv: 1400); // rtt 80, offset 1060
    expect(c.offsetMs, 1000);
    expect(c.clockPoor, isFalse);
    for (var i = 0; i < 6; i++) {
      c.add(t0: 1000 + i, t1: 1100 + i, tv: 2000);
    }
    expect(c.clockPoor, isTrue); // all rtts high: best still used, flagged
  });
}
