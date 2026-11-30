// Live talk: one hold-to-talk turn with the friend on screen.
// Hold -> speech-to-text (final text) -> /talk/reply -> /talk/tts in the
// friend's voice -> play with the mouth moving (and a cue to the TV).
//
// Rules: the mic is closed while any line plays and for 500 ms after; a press
// counts only if it started after the mic opened; presses under 300 ms are
// ignored; a press ends by itself after 8 s. Only the transcript goes to the
// reply route, with the child's nickname replaced by {child} (and its
// spellings listed in `scrub` for the server). The nickname is put back only
// in the caption, never in the text sent to speech. History is kept in memory
// (last 10 messages, friend turns with the server's sig) and dropped by [end].
// Logs carry timings only. Any timeout or error: the friend says a fixed
// "say that again" line. A flagged reply is still spoken (it is the server's
// approved line); a distress flag leaves a note for the parent only.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import 'talk_api.dart';
import 'talk_player.dart';
import 'tts_client.dart' show wavDurationMs;

/// Where the friend's reply is shown and heard.
abstract interface class TalkOutput {
  /// Moves the on-screen friend's mouth for [seconds].
  void mouth(double seconds);

  /// One reply line of [durMs] (cue to the TV, [play], line done).
  Future<void> line(String text, int durMs, Future<void> Function() play);

  /// The fixed "say that again" line in the phone's own voice.
  Future<void> fallback();

  /// The friend looks like it is thinking (waiting for the reply and voice).
  void thinking();

  /// The safety filter flagged possible distress: a calm note for the parent,
  /// never shown to the child. Carries no words.
  void distress();
}

enum TalkPhase { idle, listening, thinking, speaking }

class TalkSession extends ChangeNotifier {
  final SpeechProvider stt;
  final TalkBackend backend;
  final TalkPlayer player;
  final TalkOutput out;

  /// Language tag for speech and the reply (te-IN, hi-IN, kn-IN, en-IN).
  final String lang;
  final String nickname;
  final int? age;
  final DateTime Function() _now;

  static const micGap = Duration(milliseconds: 500);
  static const minPress = Duration(milliseconds: 300);
  static const maxHistory = 10;
  final Duration maxPress, sttTimeout, replyTimeout, ttsTimeout;

  TalkSession({
    required this.stt,
    required this.backend,
    required this.player,
    required this.out,
    required this.lang,
    this.nickname = '',
    this.age,
    DateTime Function()? now,
    this.maxPress = const Duration(seconds: 8),
    this.sttTimeout = const Duration(seconds: 8),
    this.replyTimeout = const Duration(seconds: 6),
    this.ttsTimeout = const Duration(seconds: 6),
  }) : _now = now ?? DateTime.now;

  TalkPhase _phase = TalkPhase.idle;
  TalkPhase get phase => _phase;
  DateTime _micOpenAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<TalkTurn> _history = [];
  List<TalkTurn> get history => List.unmodifiable(_history);

  bool _ended = false;
  int _turnSeq = 0;
  DateTime? _pressAt;
  Timer? _maxTimer;
  Completer<String?>? _final;
  StreamSubscription<SpeechEvent>? _sub;

  /// True when a press now would be heard.
  bool get micOpen => !_ended && _phase == TalkPhase.idle && !_now().isBefore(_micOpenAt);

  void _set(TalkPhase p) {
    if (_phase == p) return;
    _phase = p;
    if (!_ended) notifyListeners();
  }

  /// The child pressed the talk button.
  Future<void> pressDown() async {
    if (!micOpen) return; // mic gate: closed while a line plays and 500 ms after
    _pressAt = _now();
    _set(TalkPhase.listening);
    final turnId = 'talk${++_turnSeq}';
    final done = _final = Completer<String?>();
    _sub = stt.listen(ListenRequest(turnId: turnId, lang: lang)).listen((e) {
      if (done.isCompleted || e.turnId != turnId) return;
      if (e is SpeechFinal) done.complete(e.alts.isEmpty ? '' : e.alts.first.text);
      if (e is SpeechError) done.complete(null);
    });
    _maxTimer = Timer(maxPress, pressUp);
    await stt.begin();
  }

  /// The child let go (or the press reached [maxPress]).
  Future<void> pressUp() async {
    final at = _pressAt;
    if (at == null) return;
    _pressAt = null;
    _maxTimer?.cancel();
    final done = _final!;
    if (_now().difference(at) < minPress) {
      await stt.cancel();
      await _sub?.cancel();
      _set(TalkPhase.idle);
      return;
    }
    _set(TalkPhase.thinking);
    out.thinking();
    final seq = _turnSeq;
    final sw = Stopwatch()..start();
    await stt.finish();
    final heard = await done.future.timeout(sttTimeout, onTimeout: () => null);
    await _sub?.cancel();
    final sttMs = sw.elapsedMilliseconds;
    if (_ended || seq != _turnSeq) return;
    if (heard == null || heard.trim().isEmpty) {
      _log('stt $sttMs ms, nothing heard');
      return _fallback();
    }
    await _answer(heard, sttMs);
  }

  Future<void> _answer(String heard, int sttMs) async {
    final seq = _turnSeq;
    final sent = redactNickname(heard, nickname);
    final sw = Stopwatch()..start();
    FriendReply reply;
    try {
      reply = await backend
          .reply(text: sent, lang: lang, history: history, scrub: nicknameSpellings(nickname), age: age)
          .timeout(replyTimeout);
    } catch (e) {
      _log('stt $sttMs ms, reply failed after ${sw.elapsedMilliseconds} ms (${e is TalkException ? e.kind : 'timeout'})');
      if (_ended || seq != _turnSeq) return;
      return _fallback();
    }
    if (reply.distress) out.distress(); // even if the session ended meanwhile
    final replyMs = sw.elapsedMilliseconds;
    if (_ended || seq != _turnSeq) return;
    final caption = reply.text.replaceAll('{child}', nickname.trim());
    sw.reset();
    Uint8List wav;
    int? durMs;
    try {
      wav = await backend.speak(reply).timeout(ttsTimeout);
      durMs = wavDurationMs(wav);
      if (durMs == null) throw const TalkException('bad_audio');
    } catch (e) {
      _log('stt $sttMs ms, reply $replyMs ms, tts failed after ${sw.elapsedMilliseconds} ms');
      if (_ended || seq != _turnSeq) return;
      return _fallback();
    }
    if (_ended || seq != _turnSeq) return;
    final dur = durMs;
    _log('stt $sttMs ms, reply $replyMs ms${reply.flagged ? ' (flagged)' : ''}, tts ${sw.elapsedMilliseconds} ms, line $dur ms');
    _history
      ..add(TalkTurn.user(sent))
      ..add(TalkTurn.friend(reply.text, sig: reply.sig));
    if (_history.length > maxHistory) _history.removeRange(0, _history.length - maxHistory);
    await _speak(() async {
      out.mouth(dur / 1000);
      await out.line(caption, dur, () => player.play(wav)).timeout(Duration(milliseconds: dur + 3000));
    });
  }

  Future<void> _fallback() => _speak(() => out.fallback().timeout(const Duration(seconds: 10)));

  Future<void> _speak(Future<void> Function() say) async {
    _set(TalkPhase.speaking);
    try {
      await say();
    } catch (_) {
      // a stuck player or voice: the mic opens again anyway
    } finally {
      _micOpenAt = _now().add(micGap);
      _set(TalkPhase.idle);
    }
  }

  /// The session is over: stop listening and playing, forget the conversation.
  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    _turnSeq++;
    _maxTimer?.cancel();
    _history.clear();
    if (_pressAt != null) {
      _pressAt = null;
      await stt.cancel();
    }
    await _sub?.cancel();
    await player.stop();
  }

  /// The session owns [backend] and [player]: they are closed here, so pass
  /// only objects nothing else needs afterwards.
  @override
  void dispose() {
    unawaited(player.dispose().catchError((_) {}));
    backend.close();
    super.dispose();
  }

  static void _log(String timings) => debugPrint('live talk: $timings');
}

/// [text] with every whole-word [nickname] (any case) replaced by `{child}`.
String redactNickname(String text, String nickname) {
  final n = nickname.trim();
  if (n.isEmpty) return text;
  return text.replaceAll(RegExp('(?<![\\p{L}\\p{M}])${RegExp.escape(n)}(?![\\p{L}\\p{M}])', caseSensitive: false, unicode: true), '{child}');
}

/// The nickname's spellings for the server to scrub: as typed and, for a
/// Telugu or Devanagari nickname, in Latin letters too. (A Latin nickname
/// has no native-script form on the phone yet.)
List<String> nicknameSpellings(String nickname) {
  final n = nickname.trim();
  if (n.isEmpty) return const [];
  final native = n.runes.any((c) => isTelugu(c) || isDevanagari(c));
  final latin = native ? displayRoman(translit(n)).trim() : '';
  return [n, if (latin.isNotEmpty && latin.toLowerCase() != n.toLowerCase()) latin];
}
