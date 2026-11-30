// Live talk (test only): one hold-to-talk turn with the friend on screen.
// Hold -> speech-to-text (final text) -> /dev/chat -> /dev/tts in the
// friend's voice -> play with the mouth moving (and a cue to the TV).
//
// Rules: the mic is closed while any line plays and for 500 ms after; a press
// counts only if it started after the mic opened; presses under 300 ms are
// ignored; a press ends by itself after 8 s. Only the transcript goes to the
// chat route, with the child's nickname replaced by {child}. History is kept
// in memory (last 10 messages) and dropped by [end]. Logs carry timings only.
// Any timeout or error: the friend says a fixed "say that again" line.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import 'chat_client.dart';
import 'talk_player.dart';
import 'tts_client.dart';

/// Where the friend's reply is shown and heard.
abstract interface class TalkOutput {
  /// Moves the on-screen friend's mouth for [seconds].
  void mouth(double seconds);

  /// One reply line of [durMs] (cue to the TV, [play], line done).
  Future<void> line(String text, int durMs, Future<void> Function() play);

  /// The fixed "say that again" line in the phone's own voice.
  Future<void> fallback();
}

enum TalkPhase { idle, listening, thinking, speaking }

class TalkSession extends ChangeNotifier {
  final SpeechProvider stt;
  final ChatClient chat;
  final TtsClient tts;
  final TalkPlayer player;
  final TalkOutput out;

  /// Language tag for speech and chat (te-IN, hi-IN, kn-IN, en-IN).
  final String lang;
  final FriendVoice voice;
  final String nickname;
  final int? age;
  final DateTime Function() _now;

  static const micGap = Duration(milliseconds: 500);
  static const minPress = Duration(milliseconds: 300);
  static const maxHistory = 10;
  final Duration maxPress, sttTimeout, chatTimeout, ttsTimeout;

  TalkSession({
    required this.stt,
    required this.chat,
    required this.tts,
    required this.player,
    required this.out,
    required this.lang,
    required this.voice,
    this.nickname = '',
    this.age,
    DateTime Function()? now,
    this.maxPress = const Duration(seconds: 8),
    this.sttTimeout = const Duration(seconds: 8),
    this.chatTimeout = const Duration(seconds: 8),
    this.ttsTimeout = const Duration(seconds: 10),
  }) : _now = now ?? DateTime.now;

  TalkPhase _phase = TalkPhase.idle;
  TalkPhase get phase => _phase;
  DateTime _micOpenAt = DateTime.fromMillisecondsSinceEpoch(0);
  final List<ChatMessage> _history = [];
  List<ChatMessage> get history => List.unmodifiable(_history);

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
    String reply;
    try {
      reply = await chat.reply(text: sent, lang: lang, history: history, age: age).timeout(chatTimeout);
    } catch (e) {
      _log('stt $sttMs ms, chat failed after ${sw.elapsedMilliseconds} ms (${e is ChatException ? e.kind : 'timeout'})');
      if (_ended || seq != _turnSeq) return;
      return _fallback();
    }
    final chatMs = sw.elapsedMilliseconds;
    if (_ended || seq != _turnSeq) return;
    final spoken = reply.replaceAll('{child}', nickname.trim());
    sw.reset();
    Uint8List wav;
    int? durMs;
    try {
      wav = await tts.synth(text: spoken, lang: lang, voice: voice).timeout(ttsTimeout);
      durMs = wavDurationMs(wav);
      if (durMs == null) throw const TtsException('bad_audio');
    } catch (e) {
      _log('stt $sttMs ms, chat $chatMs ms, tts failed after ${sw.elapsedMilliseconds} ms');
      if (_ended || seq != _turnSeq) return;
      return _fallback();
    }
    if (_ended || seq != _turnSeq) return;
    final dur = durMs;
    _log('stt $sttMs ms, chat $chatMs ms, tts ${sw.elapsedMilliseconds} ms, line $dur ms');
    _history
      ..add(ChatMessage('user', sent))
      ..add(ChatMessage('assistant', reply));
    if (_history.length > maxHistory) _history.removeRange(0, _history.length - maxHistory);
    await _speak(() async {
      out.mouth(dur / 1000);
      await out.line(spoken, dur, () => player.play(wav)).timeout(Duration(milliseconds: dur + 3000));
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

  /// The session owns [chat], [tts] and [player]: they are closed here, so
  /// pass only objects nothing else needs afterwards.
  @override
  void dispose() {
    unawaited(player.dispose().catchError((_) {}));
    chat.close();
    tts.close();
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
