// Speech interfaces (LLD 6.1).
import 'dart:async';

import '../match/match.dart';

export '../match/match.dart' show Alt;

enum ListenMode { holdToTalk, handsFree }

enum SpeechErrorKind { noNetwork, auth, quota, server, rateLimit, unsupportedLang, noSpeech, aborted }

SpeechErrorKind speechErrorKindFromName(String? s) => SpeechErrorKind.values
    .firstWhere((k) => k.name == s, orElse: () => SpeechErrorKind.server);

class ListenRequest {
  final String turnId;
  final String lang; // 'te-IN' | 'hi-IN' | 'en-IN'
  final List<String> hints;
  final ListenMode mode;
  final Duration eosSilence;
  const ListenRequest({
    required this.turnId,
    required this.lang,
    this.hints = const [],
    this.mode = ListenMode.holdToTalk,
    this.eosSilence = const Duration(milliseconds: 1200),
  });
}

sealed class SpeechEvent {
  final String turnId;
  const SpeechEvent(this.turnId);
}

class SpeechStart extends SpeechEvent {
  const SpeechStart(super.turnId);
}

class SpeechLevel extends SpeechEvent {
  final double v;
  const SpeechLevel(super.turnId, this.v);
}

class SpeechPartial extends SpeechEvent {
  final List<Alt> alts;
  const SpeechPartial(super.turnId, this.alts);
}

class SpeechFinal extends SpeechEvent {
  final List<Alt> alts;
  const SpeechFinal(super.turnId, this.alts);
}

class SpeechError extends SpeechEvent {
  final SpeechErrorKind kind;
  final String? detail;
  const SpeechError(super.turnId, this.kind, [this.detail]);
}

abstract class SpeechProvider {
  String get id; // 'sarvam' | 'wispr' | 'device' | 'fake'
  Set<String> get langs;
  bool get usesRecordMic;

  /// Open the socket / fetch a token while the prompt plays.
  Future<void> prepare(String lang);

  /// Ends with exactly one Final or one SpeechError.
  Stream<SpeechEvent> listen(ListenRequest r);

  /// Hold-to-talk button-down: start sending audio. (Added to the LLD 6.1
  /// interface: the sarvam relay needs an explicit `start` at button-down.)
  Future<void> begin();

  /// Hold-to-talk release: flush, then Final.
  Future<void> finish();

  /// Stop; emits SpeechError(aborted), which the machine ignores.
  Future<void> cancel();
}

/// What the friend says. The phone maps a [LineKind] to a recorded line id
/// (`te.rar.prompt.elephant`, LLD 15.3) or, until audio exists, to device TTS
/// and a caption.
enum LineKind {
  greeting,
  prompt, // "{word}… {word}… now you say it!"
  promptShort, // the word once, slowly
  emptyRetry, // "I couldn't hear you, say it again"
  takeYourTime,
  tryAnother, // onset 10 s: "Shall we try another one?"
  cheer, // accept
  sayBack, // age 3-5 medium: "ఏనుగు! Yes!"
  confirmAsk, // "Did you say ఏనుగు?"
  miss, // "{word}. Try again, I'm here."
  goodTry, // after 3 tries
  skip, // skipped by tap or auto
  choiceAsk, // two pictures
  choiceShow, // the friend shows / says the right one
  sayOnceMore, // provider switched to device mid-turn
  timeToRest,
  summary,
  goodnight,
}

class LineReq {
  final LineKind kind;
  final String? wordId;
  final String actor;
  const LineReq(this.kind, {this.wordId, this.actor = 'surya'});
  @override
  String toString() => 'Line(${kind.name}${wordId == null ? '' : ':$wordId'})';
}
