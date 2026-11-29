// Session state machine (LLD 8). ALL transitions go through [SessionMachine._go],
// and every one is recorded as a row id "from/event/to" so tests can prove
// each row of the LLD 8.3 table is hit.
//
// The machine also plays the "director" role (who says which line) through
// [SessionPorts], and owns every timer (LLD 8.5).
import 'dart:async';
import 'dart:math';

import '../content/word.dart';
import '../match/match.dart';
import '../protocol/packets.dart';
import '../speech/speech.dart';
import 'turn_logic.dart';

enum SState {
  idle,
  consent,
  plan,
  connecting,
  greeting,
  wordPrompt,
  listening,
  evaluating,
  feedback,
  confirm,
  choice,
  summary,
  goodnight,
  paused,
}

const Set<SState> turnStates = {
  SState.wordPrompt,
  SState.listening,
  SState.evaluating,
  SState.feedback,
  SState.confirm,
  SState.choice,
};
const Set<SState> activeStates = {SState.greeting, ...turnStates};

/// Timer values (LLD 8.5). Overridable for rehearsals.
class SessionTimings {
  final Duration onsetPrompt, onsetSkip, onsetAutoSkip, maxUtterance, confirm, choice, tvTimeout, tvLost, gateTail, minPress;
  const SessionTimings({
    this.onsetPrompt = const Duration(seconds: 5),
    this.onsetSkip = const Duration(seconds: 10),
    this.onsetAutoSkip = const Duration(seconds: 20),
    this.maxUtterance = const Duration(seconds: 8),
    this.confirm = const Duration(seconds: 8),
    this.choice = const Duration(seconds: 15),
    this.tvTimeout = const Duration(seconds: 30),
    this.tvLost = const Duration(minutes: 2),
    this.gateTail = const Duration(milliseconds: 500),
    this.minPress = const Duration(milliseconds: 300),
  });
}

class SessionPlan {
  final List<Word> words;
  final int minutes;
  final String lang; // 'te-IN' | 'hi-IN' | 'en-IN'
  final AgeBand age;
  final List<String> categoryIds;

  /// What the lesson is about, for the TV's title band (null: the TV shows "Chikuu").
  final String? title;
  const SessionPlan({
    required this.words,
    required this.minutes,
    required this.lang,
    required this.age,
    this.categoryIds = const [],
    this.title,
  });
}

class AttemptLog {
  final String wordId;
  final int tryNo;
  final Band band;
  final String provider;
  final int tDecision;
  const AttemptLog(this.wordId, this.tryNo, this.band, this.provider, this.tDecision);
}

class SessionReport {
  final String lang;
  final int minutes;
  final int level;
  final List<WordProgress> words;
  final int attempts;
  final String endReason;
  const SessionReport({
    required this.lang,
    required this.minutes,
    required this.level,
    required this.words,
    required this.attempts,
    required this.endReason,
  });

  List<String> get learned =>
      [for (final w in words) if (w.result == WordResult.learned) w.wordId];
  List<String> get needsPractice => [for (final w in words) if (w.needsPractice) w.wordId];

  /// LLD 11 template (English default; the phone can pass ui.json strings).
  String text({String Function(String wordId)? name}) {
    final n = name ?? (String id) => id;
    final l = learned.map(n).join(', ');
    final p = needsPractice.map(n).join(', ');
    final b = StringBuffer()
      ..writeln('Today we played for $minutes minutes.')
      ..writeln(l.isEmpty ? 'Words learned: none yet, and that is okay.' : 'Words learned: $l.')
      ..writeln(p.isEmpty ? 'Words to practise together: none today!' : 'Words to practise together: $p.')
      ..writeln('Tries: $attempts. Level: $level.');
    if (needsPractice.isNotEmpty) {
      b.writeln('Idea: say "${n(needsPractice.first)}" together at dinner.');
    }
    return b.toString().trim();
  }

  Map<String, Object?> toExportJson(String sessionId) => {
        'session': sessionId,
        'lang': lang,
        'minutes': minutes,
        'level': level,
        'words': [for (final w in words) w.toJson()],
        'attempts': attempts,
      };
}

/// What the phone UI shows.
class SessionView {
  final SState state;
  final Word? word;
  final int wordIndex, wordCount;
  final bool showSkip, waitingForTv, showTvHelp, gateOpen, pressing, phoneOnly;
  final int wobble; // bumps each time a press is refused
  final List<Word>? choices;
  final Band? lastBand;
  final String? partialText;
  final SessionReport? report;
  const SessionView({
    required this.state,
    this.word,
    this.wordIndex = 0,
    this.wordCount = 0,
    this.showSkip = false,
    this.waitingForTv = false,
    this.showTvHelp = false,
    this.gateOpen = false,
    this.pressing = false,
    this.phoneOnly = false,
    this.wobble = 0,
    this.choices,
    this.lastBand,
    this.partialText,
    this.report,
  });
}

/// Side effects the machine asks for.
abstract class SessionPorts {
  /// Plays the lines in order (sending cues to the TV). Completes when all
  /// are done, or soon after [stopVoice].
  Future<void> say(List<LineReq> lines);
  void stopVoice();

  /// Sends a packet to the TV (dropped when not linked).
  void sendTv(Packet p);
  Future<void> saveConsent() async {}
  Future<void> saveReport(SessionReport r) async {}
}

class SessionMachine {
  final SessionPorts ports;
  final List<SpeechProvider> providers;
  final int Function() nowMs;
  final SessionTimings timings;
  final Random random;
  bool hasConsent;
  int dailyRemainingMin;
  final String actor;

  SessionMachine({
    required this.ports,
    required this.providers,
    required this.nowMs,
    this.timings = const SessionTimings(),
    Random? random,
    this.hasConsent = false,
    this.dailyRemainingMin = 60,
    this.actor = 'surya',
  }) : random = random ?? Random();

  // ---- state ----
  SState _state = SState.idle;
  SState get state => _state;
  int _epoch = 0; // bumped on every real transition
  int _onsetEpoch = 0; // onset timers: stop at SpeechStart, restart per word
  int _speakToken = 0; // bumped by stopVoice
  int _turnSeq = 0;
  String? _turnId;
  StreamSubscription<SpeechEvent>? _sub;
  SpeechProvider? _turnProvider;
  final Set<String> _deadProviders = {};
  final Set<String> _turnSkippedProviders = {};

  SessionPlan? _plan;
  SessionPlan? get plan => _plan;
  int _sessionStartMs = 0, _sessionEndMs = 0;
  int _index = 0;
  List<WordProgress> _progress = [];
  final LevelTracker level = LevelTracker();
  final List<AttemptLog> attempts = [];
  KeyIndex? _keys;

  bool tvLinked = false;
  bool _phoneOnly = false;
  void Function()? _heldAction;
  int _tvLostToken = 0;

  bool _showSkip = false, _showTvHelp = false, _speakingInListen = false;
  int _gateOpenAtMs = 1 << 62;
  int? _pressStartMs;
  int _wobble = 0;
  List<Word>? _choices;
  Band? _lastBand;
  String? _partial;
  SessionReport? _report;
  int _lastLevelSentMs = -1000;
  String _scene = SceneName.waiting;
  Card? _card;

  /// Every transition, as "from/event/to".
  final List<String> rows = [];

  final _views = StreamController<SessionView>.broadcast();
  Stream<SessionView> get views => _views.stream;
  SessionView get view => _makeView();

  Word? get currentWord =>
      (_plan != null && _index < _plan!.words.length) ? _plan!.words[_index] : null;
  WordProgress? get _cur => _index < _progress.length ? _progress[_index] : null;
  List<WordProgress> get progress => List.unmodifiable(_progress);

  // ---- public events ----------------------------------------------------

  void startTapped() {
    if (_state != SState.idle) return;
    _go(hasConsent ? SState.plan : SState.consent, 'startTapped');
  }

  void consentAccepted() {
    if (_state != SState.consent) return;
    hasConsent = true;
    unawaited(ports.saveConsent());
    _go(SState.plan, 'consentAccepted');
  }

  void planConfirmed(SessionPlan p) {
    if (_state != SState.plan || p.words.isEmpty) return;
    _plan = p;
    _keys = KeyIndex(shortLang(p.lang));
    _progress = [for (final w in p.words) WordProgress(w.id)];
    _index = 0;
    attempts.clear();
    _sessionStartMs = nowMs();
    _sessionEndMs = _sessionStartMs + min(p.minutes, dailyRemainingMin) * 60000;
    _phoneOnly = false;
    _showTvHelp = false;
    _go(SState.connecting, 'planConfirmed');
    final e = _epoch;
    Timer(timings.tvTimeout, () {
      if (e != _epoch || _state != SState.connecting) return;
      _showTvHelp = true;
      _row('tvTimeout', SState.connecting);
      _emit();
    });
  }

  /// The TV link is up and packs are ready.
  void tvReady() {
    tvLinked = true;
    if (_state != SState.connecting) return;
    _go(SState.greeting, 'tvReady');
    _enterGreeting();
  }

  /// "Play on phone only" after the TV timeout.
  void playOnPhoneOnly() {
    if (_state != SState.connecting) return;
    _phoneOnly = true;
    tvLinked = false;
    _go(SState.greeting, 'playOnPhoneOnly');
    _enterGreeting();
  }

  void buttonDown() {
    final now = nowMs();
    if (_state != SState.listening || _speakingInListen || now < _gateOpenAtMs || _turnId == null) {
      _wobble++;
      _emit();
      return;
    }
    _pressStartMs = now;
    _speechStarted();
    unawaited(_turnProvider?.begin());
    _emit();
  }

  void buttonUp() {
    final start = _pressStartMs;
    if (start == null) return; // a press we never accepted
    _pressStartMs = null;
    if (_state != SState.listening) return;
    if (nowMs() - start < timings.minPress.inMilliseconds) {
      // too short: no event, not a try. Drop this listen, start a fresh one.
      _cancelListen();
      _startOnsetTimers();
      _startListen();
      _emit();
      return;
    }
    unawaited(_turnProvider?.finish());
    _emit();
  }

  void skipTapped() {
    if (_state != SState.listening) return;
    _cancelListen();
    _cur?.result = WordResult.skipped;
    _go(SState.feedback, 'skipTapped');
    _feedback([LineReq(LineKind.skip, wordId: currentWord?.id, actor: actor)]);
  }

  void confirmAnswer(bool yes) {
    if (_state != SState.confirm) return;
    _resolveConfirm(yes ? ConfirmAnswer.yes : ConfirmAnswer.no, yes ? 'yes' : 'no');
  }

  /// A picture tapped on the phone or with the TV remote.
  void tapChoice(String wordId) {
    if (_state == SState.choice) {
      final ok = wordId == currentWord?.id;
      _cur?.result = ok ? WordResult.helped : WordResult.notYet;
      _go(SState.feedback, ok ? 'tapCorrect' : 'tapOther');
      _feedback([
        LineReq(ok ? LineKind.cheer : LineKind.choiceShow, wordId: currentWord?.id, actor: actor),
      ], cheer: ok);
    } else if (_state == SState.confirm && wordId != currentWord?.id) {
      _resolveConfirm(ConfirmAnswer.no, 'tapOther');
    }
  }

  void pauseTapped() {
    if (!activeStates.contains(_state)) return;
    _stopVoice();
    _cancelListen();
    _onsetEpoch++;
    ports.sendTv(const Pause());
    _go(SState.paused, 'pauseTapped');
  }

  void resumeTapped() {
    if (_state != SState.paused) return;
    ports.sendTv(const Resume());
    if (_cur?.result != null) _index++;
    if (currentWord == null) {
      _go(SState.summary, 'resumeTapped');
      _enterSummary();
      return;
    }
    _go(SState.wordPrompt, 'resumeTapped');
    _enterWordPrompt();
  }

  /// The TV link flag (LLD 8.4). Not a state.
  void setTvLinked(bool linked) {
    if (linked == tvLinked) return;
    tvLinked = linked;
    if (!linked) {
      final tok = ++_tvLostToken;
      Timer(timings.tvLost, () {
        if (tok != _tvLostToken || tvLinked || !activeStates.contains(_state)) return;
        _stopVoice();
        _cancelListen();
        _phoneOnly = true;
        _heldAction = null;
        _go(SState.summary, 'tvLost2min');
        _enterSummary();
      });
    } else {
      _tvLostToken++;
      ports.sendTv(snapshot());
      final h = _heldAction;
      _heldAction = null;
      h?.call();
    }
    _emit();
  }

  /// Everything the TV needs to rejoin (LLD 2.3).
  Snapshot snapshot() => Snapshot(
        scene: _scene,
        cast: [actor],
        title: _plan?.title,
        card: _card,
        paused: _state == SState.paused,
      );

  /// Ends the session from the parent controls.
  void endByParent() {
    if (_state == SState.idle) return;
    _stopVoice();
    _cancelListen();
    _finish('parent');
  }

  void dispose() {
    _cancelListen();
    _views.close();
  }

  // ---- entering states ----------------------------------------------------

  void _enterGreeting() {
    _sendScene(SceneName.tvRoom);
    _speak([LineReq(LineKind.greeting, actor: actor)], () {
      _index = 0;
      _go(SState.wordPrompt, 'linesDone');
      _enterWordPrompt();
    });
  }

  void _enterWordPrompt({bool short = false, List<LineReq> pre = const []}) {
    final w = currentWord!;
    if (!tvLinked && !_phoneOnly) {
      // hold at the line boundary until the TV is back
      _heldAction = () {
        if (_state == SState.wordPrompt) _enterWordPrompt(short: short, pre: pre);
      };
      _emit();
      return;
    }
    _showSkip = false;
    _choices = null;
    _card = Card(show: w.id);
    ports.sendTv(_card!);
    _speak([...pre, LineReq(short ? LineKind.promptShort : LineKind.prompt, wordId: w.id, actor: actor)], () {
      _go(SState.listening, 'linesDone');
      _enterListening();
    });
  }

  void _enterListening() {
    _turnSkippedProviders.clear();
    _gateOpenAtMs = nowMs() + timings.gateTail.inMilliseconds;
    _startOnsetTimers();
    _startListen();
    _emit();
  }

  void _startOnsetTimers() {
    final oe = ++_onsetEpoch;
    bool live() => oe == _onsetEpoch && _state == SState.listening;
    Timer(timings.onsetPrompt, () {
      if (!live()) return;
      if (_pressStartMs != null) return; // button down: suppressed
      _row('onset5s', SState.listening);
      _relisten([LineReq(LineKind.takeYourTime, wordId: currentWord?.id, actor: actor)]);
    });
    Timer(timings.onsetSkip, () {
      if (!live()) return;
      _showSkip = true;
      _row('onset10s', SState.listening);
      if (!_speakingInListen) {
        _relisten([LineReq(LineKind.tryAnother, wordId: currentWord?.id, actor: actor)]);
      } else {
        _emit();
      }
    });
    Timer(timings.onsetAutoSkip, () {
      if (!live()) return;
      _cancelListen();
      _stopVoice();
      _cur?.result = WordResult.skipped;
      _go(SState.feedback, 'onset20s');
      _feedback([LineReq(LineKind.skip, wordId: currentWord?.id, actor: actor)]);
    });
  }

  /// A line must play while listening: cancel the listen, play, then a NEW
  /// listen once the gate reopens. Onset timers keep running (LLD 5).
  void _relisten(List<LineReq> lines) {
    _cancelListen();
    _speakingInListen = true;
    _gateOpenAtMs = 1 << 62;
    final e = _epoch;
    final tok = _speakToken;
    _emit();
    ports.say(lines).then((_) {
      if (e != _epoch || tok != _speakToken || _state != SState.listening) return;
      _speakingInListen = false;
      _gateOpenAtMs = nowMs() + timings.gateTail.inMilliseconds;
      _startListen();
      _emit();
    });
  }

  void _startListen() {
    final p = _pickProvider();
    if (p == null) {
      _go(SState.choice, 'speechError');
      _enterChoice();
      return;
    }
    _turnProvider = p;
    final id = 't${++_turnSeq}';
    _turnId = id;
    _partial = null;
    final w = currentWord!;
    final req = ListenRequest(
      turnId: id,
      lang: _plan!.lang,
      hints: w.aliasesFor(shortLang(_plan!.lang)).take(50).toList(),
    );
    _sub = p.listen(req).listen(_onSpeech);
    ports.sendTv(Listen(true, who: actor));
  }

  SpeechProvider? _pickProvider() {
    for (final p in providers) {
      if (_deadProviders.contains(p.id) || _turnSkippedProviders.contains(p.id)) continue;
      return p;
    }
    return null;
  }

  void _cancelListen() {
    final p = _turnProvider;
    final hadTurn = _turnId != null;
    _turnId = null; // late events from this turn are dropped
    _pressStartMs = null;
    _sub?.cancel();
    _sub = null;
    if (hadTurn) {
      unawaited(p?.cancel());
      ports.sendTv(Listen(false, who: actor));
    }
  }

  void _speechStarted() {
    _onsetEpoch++; // onset timers stop at SpeechStart
    final tid = _turnId;
    Timer(timings.maxUtterance, () {
      if (tid != null && tid == _turnId && _state == SState.listening) {
        _pressStartMs = null;
        unawaited(_turnProvider?.finish());
      }
    });
  }

  void _onSpeech(SpeechEvent ev) {
    if (ev.turnId != _turnId) return; // stale turn
    switch (ev) {
      case SpeechStart():
        if (_pressStartMs == null) _speechStarted(); // hands-free (VAD)
      case SpeechLevel(:final v):
        final now = nowMs();
        if (now - _lastLevelSentMs >= 66) {
          _lastLevelSentMs = now;
          ports.sendTv(Level(v.clamp(0.0, 1.0)));
        }
      case SpeechPartial(:final alts):
        _partial = alts.isEmpty ? null : alts.first.text;
        final r = _match(alts);
        if (r.band == Band.high) {
          _cancelListen(); // early accept: cancel, not finish
          _evaluate(r.band, 'partialHigh');
        } else {
          _emit();
        }
      case SpeechFinal(:final alts):
        _partial = alts.isEmpty ? null : alts.first.text;
        final r = _match(alts);
        _turnId = null;
        _sub?.cancel();
        _sub = null;
        _pressStartMs = null;
        ports.sendTv(Listen(false, who: actor));
        _evaluate(r.band, 'final');
      case SpeechError(:final kind):
        _onSpeechError(kind);
    }
  }

  void _onSpeechError(SpeechErrorKind kind) {
    switch (kind) {
      case SpeechErrorKind.aborted:
        return;
      case SpeechErrorKind.noSpeech:
        _cancelListen();
        _evaluate(Band.empty, 'speechError');
        return;
      case SpeechErrorKind.noNetwork:
      case SpeechErrorKind.auth:
      case SpeechErrorKind.quota:
      case SpeechErrorKind.server:
        if (_turnProvider != null) _deadProviders.add(_turnProvider!.id);
      case SpeechErrorKind.rateLimit:
      case SpeechErrorKind.unsupportedLang:
        if (_turnProvider != null) _turnSkippedProviders.add(_turnProvider!.id);
    }
    _cancelListen();
    if (_pickProvider() == null) {
      _go(SState.choice, 'speechError');
      _enterChoice();
      return;
    }
    // switch provider. (PCM ring replay is done inside record-based adapters;
    // here the friend asks once more, which is not a try.)
    _row('speechError', SState.listening);
    _relisten([LineReq(LineKind.sayOnceMore, wordId: currentWord?.id, actor: actor)]);
  }

  MatchResult _match(List<Alt> alts) => match(
        alts: alts,
        target: currentWord!,
        sessionWords: _plan!.words,
        age: _plan!.age,
        lang: _plan!.lang,
        index: _keys,
      );

  void _evaluate(Band band, String event) {
    _lastBand = band;
    _go(SState.evaluating, event);
    final p = _cur!;
    final w = currentWord!;
    final action = decideTurn(band, _plan!.age, p);
    if (band != Band.empty && action != TurnAction.confirm) {
      attempts.add(AttemptLog(w.id, p.tries, band, _turnProvider?.id ?? '-', nowMs()));
    }
    _applyAction(action, 'band');
  }

  void _applyAction(TurnAction action, String event) {
    final w = currentWord!;
    switch (action) {
      case TurnAction.accept:
        level.accepted();
        _go(SState.feedback, event);
        _feedback([LineReq(LineKind.cheer, wordId: w.id, actor: actor)], cheer: true);
      case TurnAction.acceptSayBack:
        level.accepted();
        _go(SState.feedback, event);
        _feedback([LineReq(LineKind.sayBack, wordId: w.id, actor: actor)], cheer: true);
      case TurnAction.confirm:
        _go(SState.confirm, event);
        _enterConfirm();
      case TurnAction.retry:
        level.missed();
        _go(SState.wordPrompt, event);
        _enterWordPrompt(short: true, pre: [LineReq(LineKind.miss, wordId: w.id, actor: actor)]);
      case TurnAction.goodTry:
        level.missed();
        _go(SState.feedback, event);
        _feedback([LineReq(LineKind.goodTry, wordId: w.id, actor: actor)]);
      case TurnAction.emptyRetry:
        _go(SState.wordPrompt, event);
        _enterWordPrompt(short: true, pre: [LineReq(LineKind.emptyRetry, wordId: w.id, actor: actor)]);
      case TurnAction.choice:
        _go(SState.choice, event);
        _enterChoice();
    }
  }

  void _enterConfirm() {
    final w = currentWord!;
    final e = _epoch;
    Timer(timings.confirm, () {
      if (e != _epoch || _state != SState.confirm) return;
      _resolveConfirm(ConfirmAnswer.timeout, 'confirmTimeout');
    });
    ports.sendTv(Card(show: w.id));
    _speak([LineReq(LineKind.confirmAsk, wordId: w.id, actor: actor)], () {
      // listen for a spoken yes (or the target word); taps also work
      final p = _pickProvider();
      if (p == null) return;
      _turnProvider = p;
      final id = 't${++_turnSeq}';
      _turnId = id;
      _gateOpenAtMs = nowMs() + timings.gateTail.inMilliseconds;
      _sub = p.listen(ListenRequest(turnId: id, lang: _plan!.lang, hints: yesWords.toList())).listen((ev) {
        if (ev.turnId != _turnId || _state != SState.confirm) return;
        if (ev is SpeechFinal) {
          _turnId = null;
          final r = _match(ev.alts);
          final yes = isYes(ev.alts) || r.band == Band.high || r.band == Band.medium;
          if (tokenise(ev.alts.isEmpty ? '' : ev.alts.first.text).isEmpty) return;
          _resolveConfirm(yes ? ConfirmAnswer.yes : ConfirmAnswer.no, yes ? 'yes' : 'no');
        }
      });
      _emit();
    });
  }

  /// Hold-to-talk inside confirm uses the same button.
  bool get _inConfirmListen => _state == SState.confirm && _turnId != null;

  void confirmButtonDown() {
    if (!_inConfirmListen || nowMs() < _gateOpenAtMs) {
      _wobble++;
      _emit();
      return;
    }
    _pressStartMs = nowMs();
    unawaited(_turnProvider?.begin());
  }

  void confirmButtonUp() {
    if (_pressStartMs == null) return;
    _pressStartMs = null;
    unawaited(_turnProvider?.finish());
  }

  void _resolveConfirm(ConfirmAnswer a, String event) {
    _cancelListen();
    _stopVoice();
    final p = _cur!;
    final action = resolveConfirm(a, p);
    if (a != ConfirmAnswer.timeout) {
      attempts.add(AttemptLog(p.wordId, p.tries, Band.medium, _turnProvider?.id ?? '-', nowMs()));
    }
    if (action == TurnAction.retry && a == ConfirmAnswer.timeout) {
      _go(SState.wordPrompt, event);
      _enterWordPrompt(short: true);
      return;
    }
    _applyAction(action, event);
  }

  void _enterChoice() {
    final w = currentWord!;
    final others = _plan!.words.where((x) => x.id != w.id).toList();
    final other = others.isEmpty ? w : others[random.nextInt(others.length)];
    _choices = random.nextBool() ? [w, other] : [other, w];
    _card = Card(show: null, mode: 'two', choices: _choices!.map((x) => x.id).toList());
    _sendScene(SceneName.twoChoice);
    ports.sendTv(_card!);
    final e = _epoch;
    Timer(timings.choice, () {
      if (e != _epoch || _state != SState.choice) return;
      _cur?.result = WordResult.notYet;
      _go(SState.feedback, 'choiceTimeout');
      _feedback([LineReq(LineKind.choiceShow, wordId: w.id, actor: actor)]);
    });
    _speak([LineReq(LineKind.choiceAsk, wordId: w.id, actor: actor)], () {});
    _emit();
  }

  void _feedback(List<LineReq> lines, {bool cheer = false}) {
    final w = currentWord;
    if (w != null) {
      if (_scene != SceneName.tvRoom) _sendScene(SceneName.tvRoom);
      _card = Card(show: w.id);
      ports.sendTv(_card!);
    }
    if (cheer) ports.sendTv(React(ReactKind.cheer, actor: actor));
    _speak(lines, () {
      final more = _index + 1 < _plan!.words.length;
      final timeUp = nowMs() >= _sessionEndMs;
      if (more && !timeUp) {
        _index++;
        _go(SState.wordPrompt, 'linesDone');
        _enterWordPrompt();
      } else {
        _go(SState.summary, 'linesDone');
        _enterSummary(timeUp: timeUp && more);
      }
    });
  }

  void _enterSummary({bool timeUp = false}) {
    _report = _buildReport(timeUp ? 'timeUp' : 'done');
    _card = null;
    ports.sendTv(const Card(show: null));
    _sendScene(SceneName.summary);
    _speak([
      if (timeUp) LineReq(LineKind.timeToRest, actor: actor),
      LineReq(LineKind.summary, actor: actor),
    ], () {
      _go(SState.goodnight, 'linesDone');
      _sendScene(SceneName.goodnight);
      _speak([LineReq(LineKind.goodnight, actor: actor)], () {
        _finish(_report!.endReason, event: 'linesDone');
      });
    });
  }

  void _finish(String reason, {String event = 'end'}) {
    final r = _report ?? _buildReport(reason);
    _report = r;
    ports.sendTv(End(reason == 'timeUp' ? 'timeUp' : (reason == 'parent' ? 'parent' : 'done')));
    unawaited(ports.saveReport(r));
    _go(SState.idle, event);
  }

  SessionReport _buildReport(String reason) => SessionReport(
        lang: _plan?.lang ?? '',
        minutes: ((nowMs() - _sessionStartMs) / 60000).round(),
        level: level.level,
        words: _progress,
        attempts: attempts.length,
        endReason: reason,
      );

  // ---- plumbing -------------------------------------------------------------

  void _speak(List<LineReq> lines, void Function() then) {
    final e = _epoch;
    final tok = _speakToken;
    _gateOpenAtMs = 1 << 62; // mic closed while lines play
    ports.say(lines).then((_) {
      if (e != _epoch || tok != _speakToken) return; // stale (paused, moved on)
      then();
    });
  }

  void _stopVoice() {
    _speakToken++;
    _speakingInListen = false;
    ports.stopVoice();
  }

  void _sendScene(String s) {
    _scene = s;
    ports.sendTv(Scene(s, cast: [actor], title: _plan?.title));
  }

  void _row(String event, SState to) {
    rows.add('${_state.name}/$event/${to.name}');
  }

  void _go(SState to, String event) {
    _row(event, to);
    if (to != _state) {
      _state = to;
      _epoch++;
    }
    if (to != SState.listening) _speakingInListen = false;
    _emit();
  }

  void _emit() {
    if (!_views.isClosed) _views.add(_makeView());
  }

  SessionView _makeView() => SessionView(
        state: _state,
        word: currentWord,
        wordIndex: _index,
        wordCount: _plan?.words.length ?? 0,
        showSkip: _showSkip,
        waitingForTv: _heldAction != null || (!tvLinked && !_phoneOnly && activeStates.contains(_state)),
        showTvHelp: _showTvHelp,
        gateOpen: _state == SState.listening && !_speakingInListen && nowMs() >= _gateOpenAtMs,
        pressing: _pressStartMs != null,
        phoneOnly: _phoneOnly,
        wobble: _wobble,
        choices: _choices,
        lastBand: _lastBand,
        partialText: _partial,
        report: _report,
      );
}
