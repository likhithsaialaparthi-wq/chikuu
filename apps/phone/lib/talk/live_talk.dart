// Wires live talk to the app: the parent's switch, the backend's safe talk
// routes (/talk/register, /talk/reply, /talk/tts and /stt-proxy with the
// phone's install token), the friend on screen (mouth) and the TV (cues).
//
// Debug builds with TALK_DEV=true use the old test routes (/dev/chat,
// /dev/tts) instead; release builds never do (config.dart).
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/controller.dart';
import '../config.dart';
import '../kid/friend_3d_view.dart';
import '../speech/sarvam.dart';
import 'chat_client.dart';
import 'dev_talk_backend.dart';
import 'friend_voices.dart';
import 'talk_api.dart';
import 'talk_player.dart';
import 'talk_session.dart';
import 'tts_client.dart';

/// Live talk can work in this build: BACKEND_URL (https in release builds)
/// and APP_KEY given, or a debug build on the test routes.
/// Off for the rest of the run once the server revoked this install or has no AI model.
bool get liveTalkAvailable =>
    AppConfig.backendAllowed(AppConfig.backendUrl) &&
    (AppConfig.appKey.isNotEmpty || AppConfig.talkDev) &&
    !(_auth?.off ?? false);

/// The phone's install token, shared by every talk session and speech.
InstallAuth? _auth;
InstallAuth _installAuth() =>
    _auth ??= InstallAuth(baseUrl: AppConfig.backendUrl, appKey: AppConfig.appKey, store: PrefsTalkTokenStore());

/// Makes the friend's talk session, or null when live talk is off or unavailable.
LiveTalkFactory? liveTalkFor(AppController app) {
  final stt = app.childSpeech;
  final on = liveTalkAvailable && app.prefs.liveTalkOn && stt is SarvamProvider;
  final safe = on && AppConfig.appKey.isNotEmpty && !AppConfig.talkDev;
  if (stt is SarvamProvider) {
    // speech uses the install token while live talk is on, BACKEND_TOKEN otherwise
    stt.auth = safe ? _installAuth().token : null;
    stt.onAuthRefused = safe ? (refused) => unawaited(_installAuth().renew(refused).then((_) {}, onError: (_) {})) : null;
  }
  if (!on) return null;
  return (friendId, moods) {
    unawaited(stt.ensurePermission().catchError((_) => false)); // Android asks once, before the first press
    final lang = app.prefs.lang;
    unawaited(app.voice.setLang(lang));
    return TalkSession(
      stt: stt,
      backend: safe
          ? SafeTalkBackend(baseUrl: AppConfig.backendUrl, friendId: friendId, auth: _installAuth())
          : DevTalkBackend(
              chat: DevChatClient(baseUrl: AppConfig.backendUrl, token: AppConfig.backendToken),
              tts: DevTtsClient(baseUrl: AppConfig.backendUrl, token: AppConfig.backendToken),
              voice: talkVoiceFor(friendId, app.content.registry.byId(friendId)?.voice),
            ),
      player: AudioTalkPlayer(),
      out: AppTalkOutput(app, friendId, moods),
      lang: '$lang-IN',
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

  /// Calm pose while the reply and voice are on their way. (VoiceOut has no
  /// short "hmm" sound to play yet; a spoken one would run over the reply.)
  @override
  void thinking() => moods.play('calm');

  /// A local flag with the time only (no words). TODO(parent area): show a
  /// calm note to the parent when [distressNoteKey] is set ("Your child
  /// sounded upset while talking with a friend. You may want to check in.")
  /// and clear it once read. Never shown to the child.
  @override
  void distress() => unawaited(SharedPreferences.getInstance()
      .then((p) => p.setInt(distressNoteKey, DateTime.now().millisecondsSinceEpoch))
      .then((_) {}, onError: (_) {}));

  /// Shared-preferences key of the parent's distress note (epoch ms).
  static const distressNoteKey = 'talk_parent_note_distress_at';

  @override
  Future<void> fallback() {
    final lang = app.prefs.lang;
    final text = app.renderText(app.content.line(LineKind.emptyRetry, lang).text, lang);
    final say = text.isEmpty ? 'Say that again?' : text;
    moods.talk((500 + say.runes.length * 70).clamp(600, 9000) / 1000); // VoiceOut's own length estimate
    return app.voice.play(say, actor: friendId);
  }
}
