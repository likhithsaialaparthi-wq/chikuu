// Plays the friend's live-talk reply (WAV bytes from /dev/tts) on the phone.
import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

abstract interface class TalkPlayer {
  /// Plays [wav]; completes when it has finished or was stopped.
  Future<void> play(Uint8List wav);
  Future<void> stop();
  Future<void> dispose();
}

class AudioTalkPlayer implements TalkPlayer {
  final AudioPlayer _p = AudioPlayer();
  Completer<void>? _done;

  @override
  Future<void> play(Uint8List wav) async {
    await stop();
    final done = _done = Completer<void>();
    final sub = _p.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    try {
      await _p.play(BytesSource(wav, mimeType: 'audio/wav'));
      await done.future;
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<void> stop() async {
    final d = _done;
    if (d != null && !d.isCompleted) d.complete();
    try {
      await _p.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await stop();
    try {
      await _p.dispose();
    } catch (_) {}
  }
}
