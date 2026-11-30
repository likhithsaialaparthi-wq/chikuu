// Wires live talk (test only) to the app: the parent's switch, the backend's
// dev routes, the friend on screen (mouth) and the TV (cues).
//
// Built on the backend's test-only routes (/dev/chat, /dev/tts): a release
// waits for a server-side safety route. /dev/chat always answers as Surya's
// persona, so other friends say Surya's words in their own voice for now.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';

import '../app/controller.dart';
import '../config.dart';
import '../kid/friend_3d_view.dart';
import '../speech/sarvam.dart';
import 'chat_client.dart';
import 'friend_voices.dart';
import 'talk_player.dart';
import 'talk_session.dart';
import 'tts_client.dart';

/// Live talk can work in this build (BACKEND_URL and BACKEND_TOKEN given).
bool get liveTalkAvailable => AppConfig.backendUrl.isNotEmpty && AppConfig.backendToken.isNotEmpty;

/// Makes the friend's talk session, or null when live talk is off or unavailable.
LiveTalkFactory? liveTalkFor(AppController app) {
  final stt = app.childSpeech;
  if (!liveTalkAvailable || !app.prefs.liveTalkOn || stt is! SarvamProvider) return null;
  return (friendId, moods) {
    unawaited(stt.ensurePermission().catchError((_) => false)); // Android asks once, before the first press
    final lang = app.prefs.lang;
    unawaited(app.voice.setLang(lang));
    return TalkSession(
      stt: stt,
      chat: DevChatClient(baseUrl: AppConfig.backendUrl, token: AppConfig.backendToken),
      tts: DevTtsClient(baseUrl: AppConfig.backendUrl, token: AppConfig.backendToken),
      player: AudioTalkPlayer(),
      out: AppTalkOutput(app, friendId, moods),
      lang: '$lang-IN',
      voice: talkVoiceFor(friendId, app.content.registry.byId(friendId)?.voice),
      nickname: app.prefs.nickname,
      age: ageFromBand(app.prefs.ageBand),
    );
  };
}

/// The middle of the profile's age band ("3-5" -> 4), within the route's 3-8.
int? ageFromBand(String band) {
  final a = band.split('-').map(int.tryParse).toList();
  if (a.length != 2 || a[0] == null || a[1] == null) return null;
  return ((a[0]! + a[1]!) ~/ 2).clamp(3, 8);
}

/// The phone friend's mouth, the TV cue and line.done, and the fallback line.
class AppTalkOutput implements TalkOutput {
  final AppController app;
  final String friendId;
  final FriendMoods moods;
  AppTalkOutput(this.app, this.friendId, this.moods);

  @override
  void mouth(double seconds) => moods.talk(seconds);

  @override
  Future<void> line(String text, int durMs, Future<void> Function() play) =>
      app.voice.playOwn(text, actor: friendId, durMs: durMs, play: play);

  @override
  Future<void> fallback() {
    final lang = app.prefs.lang;
    final text = app.renderText(app.content.line(LineKind.emptyRetry, lang).text, lang);
    final say = text.isEmpty ? 'Say that again?' : text;
    moods.talk((500 + say.runes.length * 70).clamp(600, 9000) / 1000); // VoiceOut's own length estimate
    return app.voice.play(say, actor: friendId);
  }
}
