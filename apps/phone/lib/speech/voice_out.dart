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

class VoiceOut {
  final FlutterTts _tts = FlutterTts();
  final void Function(Packet p) sendTv;
  final int Function() tvNowMs;
  String _lang = 'te';
  bool _ttsOk = true;
  int _cueSeq = 0;
  Completer<void>? _current;

  VoiceOut({required this.sendTv, required this.tvNowMs}) {
    _tts.awaitSpeakCompletion(true);
  }

  Future<void> setLang(String lang) async {
    _lang = lang;
    try {
      await _tts.setLanguage(langTags[lang] ?? 'te-IN');
      await _tts.setSpeechRate(0.42);
      await _tts.setPitch(1.25); // a small friend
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

  Future<void> stop() async {
    final c = _current;
    if (c != null && !c.isCompleted) c.complete();
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
