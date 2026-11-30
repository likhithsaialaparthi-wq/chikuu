// The friend's voice on the phone + cues for the TV mouth (LLD 4.2).
//
// STUB for the demo: lines are spoken with the phone's TTS (flutter_tts)
// until recorded Sarvam packs with viseme tracks exist. Each line sends a
// `cue` (start 150 ms ahead on the TV clock, estimated duration) and a
// `line.done` when the phone finishes. No calibration or cue.started yet.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../app/content.dart';

/// A friend's voice settings mapped onto the phone's own voice (flutter_tts),
/// until lines are spoken by Sarvam (LIBRARY-API.md section 11).
///
/// - pitch: tts pitch = [basePitch] + friend pitch (-0.5..0.5), so 0.75..1.75
///   (flutter_tts takes 0.5..2.0; 1.0 is the engine's normal voice). Pitch 0
///   keeps the app's small-friend voice (1.25).
/// - pace: tts rate = [baseRate] x friend pace (0.5..2.0), so 0.21..0.84
///   (flutter_tts takes 0.0..1.0). Pace 1 keeps the app's rate (0.42).
/// - loudness and the Sarvam speaker are not mapped: the phone voice has no
///   gain above full volume and no speaker choice. Both stay stored for Sarvam.
class PhoneVoice {
  static const double basePitch = 1.25; // a small friend
  static const double baseRate = 0.42;

  final double pitch, rate;
  const PhoneVoice(this.pitch, this.rate);

  factory PhoneVoice.of(FriendVoice v) =>
      PhoneVoice((basePitch + v.pitch).clamp(0.5, 2.0), (baseRate * v.pace).clamp(0.1, 1.0));
}

class VoiceOut {
  final FlutterTts _tts = FlutterTts();
  final void Function(Packet p) sendTv;
  final int Function() tvNowMs;
  String _lang = 'te';
  bool _ttsOk = true;
  int _cueSeq = 0;
  Completer<void>? _current;

  /// The voice of the friend [actor] (the parent's settings merged in).
  final FriendVoice Function(String actor)? voiceFor;

  VoiceOut({required this.sendTv, required this.tvNowMs, this.voiceFor}) {
    _tts.awaitSpeakCompletion(true);
  }

  Future<void> setLang(String lang) async {
    _lang = lang;
    try {
      await _tts.setLanguage(langTags[lang] ?? 'te-IN');
      await _tts.setSpeechRate(PhoneVoice.baseRate);
      await _tts.setPitch(PhoneVoice.basePitch); // a small friend
      final ok = await _tts.isLanguageAvailable(langTags[lang] ?? 'te-IN');
      _ttsOk = ok == true || ok == 1;
    } catch (_) {
      _ttsOk = false;
    }
  }

  /// Plays one line: cue to the TV, speak, line.done.
  Future<void> play(String text, {String actor = 'surya', String? card, String? pose}) async {
    final cueId = 'c${++_cueSeq}';
    final durMs = (500 + text.runes.length * 70).clamp(600, 9000);
    sendTv(Cue(
      cueId: cueId,
      actor: actor,
      lineId: 'tts.$cueId',
      at: tvNowMs() + 150,
      durMs: durMs,
      pose: pose,
      caption: Caption(text, _lang),
      card: card,
    ));
    final done = Completer<void>();
    _current = done;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!done.isCompleted) {
      final started = DateTime.now();
      if (_ttsOk) {
        try {
          await _useVoice(voiceFor?.call(actor) ?? FriendVoice.standard);
          await _tts.speak(text).timeout(Duration(milliseconds: durMs + 4000));
        } catch (_) {}
      }
      // keep the mouth honest if TTS is missing or returned at once
      final spent = DateTime.now().difference(started).inMilliseconds;
      if (!_ttsOk || spent < 300) {
        await Future.any([Future<void>.delayed(Duration(milliseconds: durMs)), done.future]);
      }
    }
    sendTv(LineDone(cueId));
    if (!done.isCompleted) done.complete();
  }

  /// A line whose audio is played elsewhere (live talk's Sarvam WAV): the
  /// same cue (with the real [durMs]) and line.done the TV gets for [play].
  Future<void> playOwn(String text, {required String actor, required int durMs, required Future<void> Function() play}) async {
    final cueId = 'c${++_cueSeq}';
    sendTv(Cue(
      cueId: cueId,
      actor: actor,
      lineId: 'talk.$cueId',
      at: tvNowMs() + 150,
      durMs: durMs,
      caption: Caption(text, _lang),
    ));
    try {
      await play();
    } finally {
      sendTv(LineDone(cueId));
    }
  }

  Future<void> _useVoice(FriendVoice v) async {
    final p = PhoneVoice.of(v);
    await _tts.setPitch(p.pitch);
    await _tts.setSpeechRate(p.rate);
  }

  /// The parent's "Play sample": [text] in [lang] with the friend's voice, on
  /// the phone only (no cue to the TV). The session language comes back after.
  Future<void> sample(String text, String lang, FriendVoice v) async {
    try {
      await _tts.stop();
      await _tts.setLanguage(langTags[lang] ?? '$lang-IN');
      await _useVoice(v);
      await _tts.speak(text);
    } catch (_) {
    } finally {
      try {
        await _tts.setLanguage(langTags[_lang] ?? 'te-IN');
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    final c = _current;
    if (c != null && !c.isCompleted) c.complete();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
