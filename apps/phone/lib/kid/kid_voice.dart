// Reads kid prompts aloud for pre-readers: the phone's friend voice
// (VoiceOut: flutter_tts with the friend's pitch and pace, plus a Cue to the
// TV) in the child's language, with the friend's mouth moving. One line at a
// time: a new line stops the one before it.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/controller.dart';
import 'friend_3d_view.dart';

/// Speaks one line at a time.
abstract class KidSpeaker {
  Future<void> say(String text, {required String actor});
  Future<void> stop();

  /// Test seam: when set, used instead of the phone voice.
  @visibleForTesting
  static KidSpeaker Function(AppController app)? debugOverride;

  static final Expando<KidSpeaker> _forApp = Expando();

  /// The speaker for [app] (one per app, so lines never overlap across screens).
  static KidSpeaker of(AppController app) =>
      debugOverride?.call(app) ?? (_forApp[app] ??= _PhoneSpeaker(app));
}

class _PhoneSpeaker implements KidSpeaker {
  final AppController app;
  String? _lang;
  _PhoneSpeaker(this.app);

  @override
  Future<void> say(String text, {required String actor}) async {
    final lang = app.prefs.lang;
    if (_lang != lang) {
      _lang = lang;
      await app.voice.setLang(lang);
    }
    await app.voice.play(text, actor: actor);
  }

  @override
  Future<void> stop() => app.voice.stop();
}

int _kidSayCount = 0;

/// Says [text] as the friend [actor] and moves [moods]' mouth for about as long.
void kidSay(AppController app, String text, {required String actor, FriendMoods? moods}) {
  final t = text.trim();
  if (t.isEmpty) return;
  // the same estimate VoiceOut gives the TV
  moods?.talk((500 + t.runes.length * 70).clamp(600, 9000) / 1000);
  // never two lines at once: the line before stops first
  final s = KidSpeaker.of(app);
  final mine = ++_kidSayCount;
  unawaited(s.stop().then((_) {
    // a newer line came while stopping: this one is stale
    if (mine == _kidSayCount) return s.say(t, actor: actor);
  }));
}
