// Scripted fake-provider sessions that hit every row of the LLD 8.3 table,
// plus stale turnId / stale epoch cases, pause during playback, link loss
// during listening, and the mic-gate rules of LLD 5.
import 'dart:async';
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'words.dart';

/// Every row of LLD 8.3 ("*active*" rows are checked by event + target).
const requiredRows = {
  'idle/startTapped/consent',
  'idle/startTapped/plan',
  'consent/consentAccepted/plan',
  'plan/planConfirmed/connecting',
  'connecting/tvReady/greeting',
  'connecting/tvTimeout/connecting',
  'connecting/playOnPhoneOnly/greeting',
  'greeting/linesDone/wordPrompt',
  'wordPrompt/linesDone/listening',
  'listening/partialHigh/evaluating',
  'listening/final/evaluating',
  'listening/onset5s/listening',
  'listening/onset10s/listening',
  'listening/onset20s/feedback',
  'listening/skipTapped/feedback',
  'listening/speechError/listening',
  'listening/speechError/evaluating',
  'listening/speechError/choice',
  'evaluating/band/feedback',
  'evaluating/band/confirm',
  'evaluating/band/choice',
  'evaluating/band/wordPrompt',
  'confirm/yes/feedback',
  'confirm/no/wordPrompt',
  'confirm/tapOther/wordPrompt',
  'confirm/confirmTimeout/wordPrompt',
  'choice/tapCorrect/feedback',
  'choice/tapOther/feedback',
  'choice/choiceTimeout/feedback',
  'feedback/linesDone/wordPrompt',
  'feedback/linesDone/summary',
  'summary/linesDone/goodnight',
  'goodnight/linesDone/idle',
  '*/pauseTapped/paused',
  'paused/resumeTapped/wordPrompt',
  '*/tvLost2min/summary',
};

final hitRows = <String>{};

class FakePorts extends SessionPorts {
  final List<FakeSpeechProvider> providers;
  FakePorts(this.providers);
  final List<List<LineReq>> said = [];
  final List<Packet> tv = [];
  final List<Completer<void>> _pending = [];
  int stops = 0;
  int micViolations = 0;
  SessionReport? saved;
  bool consentSaved = false;
  int lineMs = 1000;

  @override
  Future<void> say(List<LineReq> lines) {
    // LLD 5: listen() is never active during VoiceOut.play()
    if (providers.any((p) => p.listening)) micViolations++;
    said.add(lines);
    final c = Completer<void>();
    _pending.add(c);
    Timer(Duration(milliseconds: lineMs * lines.length), () {
      if (!c.isCompleted) c.complete();
    });
    return c.future;
  }

  @override
  void stopVoice() {
    stops++;
    for (final c in _pending) {
      if (!c.isCompleted) c.complete();
    }
  }

  @override
  void sendTv(Packet p) => tv.add(p);

  @override
  Future<void> saveConsent() async => consentSaved = true;

  @override
  Future<void> saveReport(SessionReport r) async => saved = r;

  List<LineKind> get kinds => [for (final l in said) for (final x in l) x.kind];
  List<T> tvOf<T>() => tv.whereType<T>().toList();
}

class Rig {
  final FakeAsync fa;
  final FakeSpeechProvider sp;
  final FakeSpeechProvider sp2;
  final FakePorts ports;
  final SessionMachine m;
  Rig._(this.fa, this.sp, this.sp2, this.ports, this.m);

  factory Rig(FakeAsync fa, {bool consent = true, bool twoProviders = false}) {
    final sp = FakeSpeechProvider(id: 'sarvam');
    final sp2 = FakeSpeechProvider(id: 'device');
    final provs = twoProviders ? [sp, sp2] : [sp];
    final ports = FakePorts(provs);
    final m = SessionMachine(
      ports: ports,
      providers: provs,
      nowMs: () => fa.elapsed.inMilliseconds,
      random: Random(1),
      hasConsent: consent,
    );
    return Rig._(fa, sp, sp2, ports, m);
  }

  SState get s => m.state;
  void t(int ms) => fa.elapse(Duration(milliseconds: ms));

  void toListening({List<Word>? words, AgeBand age = AgeBand.a6to8, int minutes = 15, String lang = 'te-IN'}) {
    m.startTapped();
    if (s == SState.consent) m.consentAccepted();
    m.planConfirmed(SessionPlan(words: words ?? fiveFruits, minutes: minutes, lang: lang, age: age));
    m.tvReady();
    t(1000); // greeting
    expect(s, SState.wordPrompt);
    t(1000); // prompt
    expect(s, SState.listening);
  }

  /// Hold-to-talk: wait for the gate, press, hold, release with [text] as Final.
  void say(String text, {FakeSpeechProvider? via}) {
    t(600);
    m.buttonDown();
    t(700);
    (via ?? sp).nextUtterance = text;
    m.buttonUp();
  }

  void done() {
    hitRows.addAll(m.rows);
    for (final r in m.rows) {
      final parts = r.split('/');
      if (parts[1] == 'pauseTapped' || parts[1] == 'tvLost2min') {
        hitRows.add('*/${parts[1]}/${parts[2]}');
      }
    }
    expect(ports.micViolations, 0, reason: 'mic was open while a line played');
  }
}

void main() {
  test('consent first when there is none; straight to plan otherwise', () {
    fakeAsync((fa) {
      final r = Rig(fa, consent: false);
      r.m.startTapped();
      expect(r.s, SState.consent);
      r.m.consentAccepted();
      expect(r.s, SState.plan);
      expect(r.ports.consentSaved, isTrue);
      r.done();
      final r2 = Rig(fa, consent: true);
      r2.m.startTapped();
      expect(r2.s, SState.plan);
      r2.done();
    });
  });

  test('happy path: 5 words, all high, summary, goodnight, idle', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      for (var i = 0; i < 5; i++) {
        expect(r.s, SState.listening);
        expect(r.m.currentWord!.id, fiveFruits[i].id);
        final alias = fiveFruits[i].aliasesFor('te').first;
        r.say(alias);
        expect(r.s, SState.feedback);
        r.t(1000); // cheer
        if (i < 4) {
          expect(r.s, SState.wordPrompt);
          r.t(1000);
        }
      }
      expect(r.s, SState.summary);
      r.t(1000);
      expect(r.s, SState.goodnight);
      r.t(1000);
      expect(r.s, SState.idle);
      final rep = r.ports.saved!;
      expect(rep.learned.length, 5);
      expect(rep.needsPractice, isEmpty);
      expect(rep.attempts, 5);
      expect(rep.endReason, 'done');
      expect(rep.text(), contains('Words learned:'));
      expect(rep.toExportJson('s1')['words'], hasLength(5));
      // the TV got the stage and the cards
      expect(r.ports.tvOf<Scene>().map((s) => s.scene), containsAll([SceneName.tvRoom, SceneName.summary, SceneName.goodnight]));
      expect(r.ports.tvOf<Card>().where((c) => c.show == 'mango'), isNotEmpty);
      expect(r.ports.tvOf<React>().where((x) => x.kind == ReactKind.cheer).length, 5);
      expect(r.ports.tvOf<End>().single.reason, 'done');
      expect(r.ports.tvOf<Listen>().where((l) => l.on), isNotEmpty);
      r.done();
    });
  });

  test('TV timeout shows help; play on phone only', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.m.startTapped();
      r.m.planConfirmed(SessionPlan(words: fiveFruits, minutes: 15, lang: 'te-IN', age: AgeBand.a6to8));
      r.t(30000);
      expect(r.s, SState.connecting);
      expect(r.m.view.showTvHelp, isTrue);
      r.m.playOnPhoneOnly();
      expect(r.s, SState.greeting);
      r.t(1000);
      expect(r.s, SState.wordPrompt);
      r.t(1000);
      expect(r.s, SState.listening); // not held: phone-only mode
      r.done();
    });
  });

  test('early accept on a high partial cancels; the late Final is dropped by turnId', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(words: [elephant, cat, dog]);
      r.t(600);
      r.m.buttonDown();
      final oldTurn = r.sp.current!.turnId;
      r.sp.emitPartial('enugu');
      expect(r.s, SState.feedback);
      expect(r.sp.cancels, 1);
      expect(r.m.rows, contains('listening/partialHigh/evaluating'));
      expect(r.m.progress.first.result, WordResult.learned);
      // next word (cat): a late Final from the OLD turn arrives on the new stream
      r.t(2000);
      expect(r.s, SState.listening);
      r.sp.emitStale(SpeechFinal(oldTurn, const [Alt('pilli')]));
      expect(r.s, SState.listening); // dropped by turnId
      expect(r.m.progress[1].tries, 0);
      r.done();
    });
  });

  test('stale turnId events are dropped', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.sp.emitStale(const SpeechFinal('t-old', [Alt('mamidi')]));
      expect(r.s, SState.listening);
      r.done();
    });
  });

  test('onset timers: 5 s take your time, 10 s skip shown, 20 s auto-skip', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      final firstTurn = r.sp.current!.turnId;
      r.t(5000);
      expect(r.ports.kinds.last, LineKind.takeYourTime);
      expect(r.sp.listening, isFalse); // cancelled while the line plays
      r.t(1000);
      expect(r.sp.current!.turnId, isNot(firstTurn)); // a NEW listen
      r.t(4000);
      expect(r.m.view.showSkip, isTrue);
      expect(r.ports.kinds.last, LineKind.tryAnother);
      r.t(10000);
      expect(r.s, SState.feedback);
      expect(r.m.progress.first.result, WordResult.skipped);
      expect(r.m.rows, containsAll(['listening/onset5s/listening', 'listening/onset10s/listening', 'listening/onset20s/feedback']));
      r.done();
    });
  });

  test('onset5s is suppressed while the button is down; onset timers stop at SpeechStart', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.t(600);
      r.m.buttonDown();
      r.t(6000); // held past 5 s
      expect(r.ports.kinds.where((k) => k == LineKind.takeYourTime), isEmpty);
      r.t(14000); // past 20 s: no auto-skip, but the 8 s max utterance finished it
      expect(r.sp.finishes, greaterThanOrEqualTo(1));
      expect(r.m.rows.where((x) => x.contains('onset')), isEmpty);
      r.done();
    });
  });

  test('skip tapped', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.m.skipTapped();
      expect(r.s, SState.feedback);
      expect(r.m.progress.first.result, WordResult.skipped);
      r.done();
    });
  });

  test('speech errors: switch provider; noSpeech -> empty; none left -> choice', () {
    fakeAsync((fa) {
      final r = Rig(fa, twoProviders: true);
      r.toListening();
      r.sp.emitError(SpeechErrorKind.server); // sarvam dead for the session
      expect(r.s, SState.listening);
      expect(r.ports.kinds.last, LineKind.sayOnceMore);
      r.t(1000);
      expect(r.sp2.listening, isTrue);
      expect(r.sp.listening, isFalse);
      // nothing heard -> empty -> "I couldn't hear you" (not a try)
      r.sp2.emitError(SpeechErrorKind.noSpeech);
      expect(r.m.rows, contains('listening/speechError/evaluating'));
      expect(r.s, SState.wordPrompt);
      expect(r.m.progress.first.tries, 0);
      r.t(2000);
      expect(r.s, SState.listening);
      expect(r.sp2.listening, isTrue); // sarvam stays dead
      r.sp2.emitError(SpeechErrorKind.auth); // last provider dead
      expect(r.s, SState.choice);
      expect(r.m.rows, contains('listening/speechError/choice'));
      r.done();
    });
  });

  test('aborted errors are ignored; rateLimit switches for this turn only', () {
    fakeAsync((fa) {
      final r = Rig(fa, twoProviders: true);
      r.toListening();
      r.sp.emitError(SpeechErrorKind.aborted);
      expect(r.s, SState.listening);
      expect(r.m.rows.last, 'wordPrompt/linesDone/listening');
      r.m.skipTapped(); // wordPrompt for the next word below re-picks
      r.t(2000);
      expect(r.s, SState.listening);
      r.sp.emitError(SpeechErrorKind.rateLimit);
      r.t(1000);
      expect(r.sp2.listening, isTrue);
      r.say(fiveFruits[1].aliasesFor('te').first, via: r.sp2);
      expect(r.s, SState.feedback);
      r.t(1000); // next word: sarvam is used again
      r.t(1000);
      expect(r.sp.listening, isTrue);
      r.done();
    });
  });

  test('empty twice -> choice; tap correct -> helped', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.say('');
      expect(r.s, SState.wordPrompt);
      expect(r.ports.kinds.last, LineKind.promptShort);
      expect(r.ports.kinds[r.ports.kinds.length - 2], LineKind.emptyRetry);
      r.t(2000);
      r.say('');
      expect(r.s, SState.choice);
      expect(r.m.rows, contains('evaluating/band/choice'));
      final card = r.ports.tvOf<Card>().last;
      expect(card.mode, 'two');
      expect(card.choices, contains('mango'));
      r.m.tapChoice('mango');
      expect(r.s, SState.feedback);
      expect(r.m.progress.first.result, WordResult.helped);
      expect(r.m.progress.first.needsPractice, isTrue);
      r.done();
    });
  });

  test('choice: tap other -> notYet; timeout -> notYet', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.say('');
      r.t(2000);
      r.say('');
      r.m.tapChoice('banana');
      expect(r.m.progress.first.result, WordResult.notYet);
      expect(r.ports.kinds.last, LineKind.choiceShow);
      r.t(2000); // next word
      r.say('');
      r.t(2000);
      r.say('');
      expect(r.s, SState.choice);
      r.t(15000);
      expect(r.s, SState.feedback);
      expect(r.m.progress[1].result, WordResult.notYet);
      expect(r.m.rows, containsAll(['choice/tapOther/feedback', 'choice/choiceTimeout/feedback']));
      r.done();
    });
  });

  test('three misses -> good try, notYet, needs practice', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(words: [elephant, cat, dog]);
      r.say('banana');
      expect(r.s, SState.wordPrompt);
      expect(r.ports.kinds.reversed.take(2).toList(), [LineKind.promptShort, LineKind.miss]);
      r.t(2000);
      r.say('banana');
      r.t(2000);
      r.say('banana');
      expect(r.s, SState.feedback);
      expect(r.ports.kinds.last, LineKind.goodTry);
      final p = r.m.progress.first;
      expect((p.tries, p.misses, p.result), (3, 3, WordResult.notYet));
      expect(p.needsPractice, isTrue);
      expect(r.m.rows, contains('evaluating/band/wordPrompt'));
      r.done();
    });
  });

  test('age 6-8 medium -> confirm; yes by button and by voice', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(words: [elephant, cat, dog]);
      r.say('enuku');
      expect(r.s, SState.confirm);
      expect(r.ports.kinds.last, LineKind.confirmAsk);
      r.m.confirmAnswer(true);
      expect(r.s, SState.feedback);
      expect(r.m.progress.first.result, WordResult.learned);
      r.t(1000);
      r.t(1000);
      // second word (cat): medium, then a spoken "avunu"
      r.say('pilu'); // pilu vs pili: 1 edit, L 4 -> medium
      expect(r.s, SState.confirm);
      r.t(1000); // ask line
      r.t(600);
      r.m.confirmButtonDown();
      r.t(500);
      r.sp.nextUtterance = 'avunu';
      r.m.confirmButtonUp();
      expect(r.s, SState.feedback);
      expect(r.m.rows.where((x) => x == 'confirm/yes/feedback').length, 2);
      r.done();
    });
  });

  test('confirm: no, tap other, timeout', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(words: [elephant, cat, dog]);
      r.say('enuku');
      r.m.confirmAnswer(false);
      expect(r.s, SState.wordPrompt);
      expect(r.m.progress.first.misses, 1);
      r.t(2000);
      r.say('enuku');
      r.m.tapChoice('cat');
      expect(r.s, SState.wordPrompt);
      expect(r.m.progress.first.misses, 2);
      r.t(2000);
      r.say('enuku');
      expect(r.s, SState.confirm);
      final triesBefore = r.m.progress.first.tries;
      r.t(8000);
      expect(r.s, SState.wordPrompt);
      expect(r.m.progress.first.tries, triesBefore); // not a try
      expect(r.m.rows, containsAll(['confirm/no/wordPrompt', 'confirm/tapOther/wordPrompt', 'confirm/confirmTimeout/wordPrompt']));
      r.done();
    });
  });

  test('stale epoch: a confirm timer from a finished confirm never fires', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(words: [elephant, cat, dog]);
      r.say('enuku');
      r.m.confirmAnswer(true);
      r.t(1000); // feedback
      r.t(1000); // next prompt -> listening
      r.say('enuku'); // wrong word for cat -> miss... keep going for 8 s
      r.t(9000);
      expect(r.m.rows.where((x) => x.contains('confirmTimeout')), isEmpty);
      r.done();
    });
  });

  test('the lesson title goes to the TV with each scene and in the snapshot', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.m.startTapped();
      r.m.planConfirmed(SessionPlan(words: fiveFruits, minutes: 15, lang: 'te-IN', age: AgeBand.a6to8, title: 'Fruits'));
      r.m.tvReady();
      r.t(1000);
      final scenes = r.ports.tvOf<Scene>();
      expect(scenes, isNotEmpty);
      expect(scenes.every((s) => s.title == 'Fruits'), isTrue);
      expect(r.m.snapshot().title, 'Fruits');
      r.done();
    });
  });

  test('pause during playback: voice stops, a stale linesDone does not advance; resume', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.m.startTapped();
      r.m.planConfirmed(SessionPlan(words: fiveFruits, minutes: 15, lang: 'te-IN', age: AgeBand.a6to8));
      r.m.tvReady();
      r.t(1000);
      expect(r.s, SState.wordPrompt);
      r.t(300); // mid-prompt
      r.m.pauseTapped();
      expect(r.s, SState.paused);
      expect(r.ports.stops, 1);
      expect(r.ports.tvOf<Pause>(), hasLength(1));
      r.t(5000);
      expect(r.s, SState.paused); // the stopped line did not move us on
      r.m.resumeTapped();
      expect(r.s, SState.wordPrompt);
      expect(r.m.currentWord!.id, 'mango');
      expect(r.ports.tvOf<Resume>(), hasLength(1));
      r.t(1000);
      expect(r.s, SState.listening);
      r.done();
    });
  });

  test('pause during listening cancels the listen; resume goes to the next word if recorded', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.m.pauseTapped();
      expect(r.sp.listening, isFalse);
      r.t(30000); // frozen: no onset timers fire
      expect(r.m.rows.where((x) => x.contains('onset')), isEmpty);
      r.m.resumeTapped();
      expect(r.m.currentWord!.id, 'mango');
      r.t(1000);
      r.say('mamidi');
      expect(r.s, SState.feedback);
      r.m.pauseTapped(); // result recorded
      r.m.resumeTapped();
      expect(r.m.currentWord!.id, 'banana');
      r.done();
    });
  });

  test('link loss during listening: finish the turn, hold, snapshot on return', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.m.setTvLinked(false);
      expect(r.s, SState.listening); // the turn goes on
      r.say('mamidi');
      expect(r.s, SState.feedback);
      r.t(1000);
      expect(r.s, SState.wordPrompt);
      expect(r.m.view.waitingForTv, isTrue);
      final saidBefore = r.ports.said.length;
      r.t(5000);
      expect(r.ports.said.length, saidBefore); // no new lines while held
      r.m.setTvLinked(true);
      expect(r.ports.tvOf<Snapshot>(), hasLength(1));
      r.t(1000);
      expect(r.s, SState.listening);
      r.done();
    });
  });

  test('TV lost for 2 minutes -> summary on the phone only', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening();
      r.m.setTvLinked(false);
      r.m.skipTapped();
      r.t(1000);
      expect(r.s, SState.wordPrompt); // held
      r.t(120000);
      expect(r.s, isIn([SState.summary, SState.goodnight, SState.idle]));
      expect(r.m.rows, contains('wordPrompt/tvLost2min/summary'));
      expect(r.m.view.phoneOnly, isTrue);
      r.done();
    });
  });

  test('time limit is checked at turn boundaries: "Time to rest!"', () {
    fakeAsync((fa) {
      final r = Rig(fa);
      r.toListening(minutes: 1);
      // nobody speaks: each word auto-skips at 20 s; the minute runs out on word 3
      for (var i = 0; i < 200 && r.s != SState.summary; i++) {
        r.t(500);
      }
      expect(r.s, SState.summary);
      expect(r.m.progress[2].result, WordResult.skipped); // word 3 finished, not cut off
      expect(r.m.progress[3].result, isNull);
      expect(r.ports.kinds, contains(LineKind.timeToRest));
      r.t(3000);
      expect(r.ports.saved!.endReason, 'timeUp');
      r.done();
    });
  });

  group('mic gate (LLD 5)', () {
    test('press before the gate opens wobbles and is ignored, even after it opens', () {
      fakeAsync((fa) {
        final r = Rig(fa);
        r.toListening();
        r.m.buttonDown(); // gate opens 500 ms after the line
        expect(r.m.view.wobble, 1);
        expect(r.sp.begins, 0);
        r.t(800); // finger still down from before
        r.sp.nextUtterance = 'mamidi';
        r.m.buttonUp();
        expect(r.s, SState.listening); // that release did nothing
        expect(r.sp.finishes, 0);
        r.done();
      });
    });

    test('press while a line plays wobbles', () {
      fakeAsync((fa) {
        final r = Rig(fa);
        r.m.startTapped();
        r.m.planConfirmed(SessionPlan(words: fiveFruits, minutes: 15, lang: 'te-IN', age: AgeBand.a6to8));
        r.m.tvReady();
        r.t(500);
        r.m.buttonDown();
        expect(r.m.view.wobble, 1);
        r.done();
      });
    });

    test('presses under 300 ms are ignored: no event, not a try', () {
      fakeAsync((fa) {
        final r = Rig(fa);
        r.toListening();
        r.t(600);
        final turn = r.sp.current!.turnId;
        r.m.buttonDown();
        r.t(200);
        r.sp.nextUtterance = 'banana';
        r.m.buttonUp();
        expect(r.s, SState.listening);
        expect(r.m.progress.first.tries, 0);
        expect(r.sp.current!.turnId, isNot(turn)); // a fresh listen
        expect(r.sp.finishes, 0);
        r.done();
      });
    });
  });

  test('coverage: every row of LLD 8.3 was hit', () {
    final missing = requiredRows.difference(hitRows);
    expect(missing, isEmpty, reason: 'rows never hit: $missing');
  });
}
