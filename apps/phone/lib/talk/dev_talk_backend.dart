// Debug builds only (--dart-define=TALK_DEV=true, see config.dart): live talk
// over the backend's test routes /dev/chat and /dev/tts with BACKEND_TOKEN,
// for local testing. Release builds use only /talk/* (talk_api.dart).
import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';

import 'chat_client.dart';
import 'talk_api.dart';
import 'tts_client.dart';

class DevTalkBackend implements TalkBackend {
  final ChatClient chat;
  final TtsClient tts;

  /// The speaker chosen on the phone (the dev route has no server-side voice).
  final FriendVoice voice;
  DevTalkBackend({required this.chat, required this.tts, required this.voice});

  @override
  Future<FriendReply> reply(
      {required String text,
      required String lang,
      required List<TalkTurn> history,
      List<String> scrub = const [],
      int? age}) async {
    try {
      final h = [for (final t in history) ChatMessage(t.role == 'friend' ? 'assistant' : 'user', t.text)];
      return FriendReply(await chat.reply(text: text, lang: lang, history: h, age: age), lang: lang);
    } on ChatException catch (e) {
      throw TalkException(e.kind);
    }
  }

  /// The nickname never goes to speech: a `{child}` in the reply is left out.
  @override
  Future<Uint8List> speak(FriendReply reply) async {
    final text = reply.text.replaceAll('{child}', '').replaceAllMapped(RegExp(r'\s+([,.!?])'), (m) => m[1]!);
    try {
      return await tts.synth(text: text, lang: reply.lang, voice: voice);
    } on TtsException catch (e) {
      throw TalkException(e.kind);
    }
  }

  @override
  void close() {
    chat.close();
    tts.close();
  }
}
