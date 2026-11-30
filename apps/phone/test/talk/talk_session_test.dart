// Live talk: one hold-to-talk turn with fake speech, chat, TTS and player.
import 'dart:async';
import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_phone/talk/chat_client.dart';
import 'package:chikuu_phone/talk/friend_voices.dart';
import 'package:chikuu_phone/talk/live_talk.dart';
import 'package:chikuu_phone/talk/talk_player.dart';
import 'package:chikuu_phone/talk/talk_session.dart';
import 'package:chikuu_phone/talk/tts_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// A 24 kHz 16-bit mono WAV of [ms] milliseconds of silence.
Uint8List wavOf(int ms) {
  final data = 48 * ms;
  final b = ByteData(44 + data);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + data, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, 24000, Endian.little);
  b.setUint32(28, 48000, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, data, Endian.little);
  return b.buffer.asUint8List();
}

class FakeChat implements ChatClient {
  final calls = <({String text, String lang, List<ChatMessage> history, int? age})>[];
  Future<String> Function(String text) answer = (t) async => 'reply to $t';
  int closes = 0;
  @override
  void close() => closes++;
  @override
  Future<String> reply({required String text, required String lang, List<ChatMessage> history = const [], int? age}) {
    calls.add((text: text, lang: lang, history: history, age: age));
    return answer(text);
  }
}

class FakeTts implements TtsClient {
  final calls = <({String text, String lang, FriendVoice voice})>[];
  int ms = 1200;
  int closes = 0;
  @override
  void close() => closes++;
  @override
  Future<Uint8List> synth({required String text, required String lang, required FriendVoice voice}) async {
    calls.add((text: text, lang: lang, voice: voice));
    return wavOf(ms);
  }
}

class FakePlayer implements TalkPlayer {
  final plays = <Uint8List>[];
  Completer<void>? hold; // set: play() waits for it
  int stops = 0;
  int disposes = 0;
  @override
  Future<void> play(Uint8List wav) async {
    plays.add(wav);
    await hold?.future;
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> dispose() async => disposes++;
}

class FakeOut implements TalkOutput {
  final mouths = <double>[];
  final lines = <({String text, int durMs})>[];
  int fallbacks = 0;
  @override
  void mouth(double seconds) => mouths.add(seconds);
  @override
  Future<void> line(String text, int durMs, Future<void> Function() play) async {
    lines.add((text: text, durMs: durMs));
    await play();
  }

  @override
  Future<void> fallback() async => fallbacks++;
}

class _SlowTts extends FakeTts {
  final Future<Uint8List> gate;
  _SlowTts(this.gate);
  @override
  Future<Uint8List> synth({required String text, required String lang, required FriendVoice voice}) => gate;
}

void main() {
  late FakeSpeechProvider stt;
  late FakeChat chat;
  late FakeTts tts;
  late FakePlayer player;
  late FakeOut out;
  late DateTime clock;
  const voice = FriendVoice(speakers: {'te': 'kavitha_te_conversation'}, pitch: 0.1);

  TalkSession session({String nickname = 'Ravi', Duration chatTimeout = const Duration(seconds: 8)}) => TalkSession(
        stt: stt,
        chat: chat,
        tts: tts,
        player: player,
        out: out,
        lang: 'te-IN',
        voice: voice,
        nickname: nickname,
        age: 4,
        now: () => clock,
        chatTimeout: chatTimeout,
      );

  void wait(int ms) => clock = clock.add(Duration(milliseconds: ms));

  /// Hold for [holdMs] saying [said], let go; completes when the turn is over.
  Future<void> turn(TalkSession s, String said, {int holdMs = 800}) async {
    stt.nextUtterance = said;
    await s.pressDown();
    wait(holdMs);
    await s.pressUp();
  }

  setUp(() {
    stt = FakeSpeechProvider();
    chat = FakeChat();
    tts = FakeTts();
    player = FakePlayer();
    out = FakeOut();
    clock = DateTime(2026, 11, 30, 10);
  });

  test('happy path: the words go to chat, the reply is spoken in the friend voice with the mouth moving', () async {
    final s = session();
    await turn(s, 'what is your name');

    expect(stt.requests.single.lang, 'te-IN');
    expect(chat.calls.single.text, 'what is your name');
    expect(chat.calls.single.lang, 'te-IN');
    expect(chat.calls.single.age, 4);
    expect(chat.calls.single.history, isEmpty);
    expect(tts.calls.single.text, 'reply to what is your name');
    expect(tts.calls.single.voice, same(voice));
    expect(player.plays, hasLength(1));
    expect(out.lines.single.durMs, 1200);
    expect(out.mouths.single, closeTo(1.2, 0.001));
    expect(out.fallbacks, 0);
    expect(s.history, const [ChatMessage('user', 'what is your name'), ChatMessage('assistant', 'reply to what is your name')]);
    expect(s.phase, TalkPhase.idle);
  });

  test('mic gate: a press while the reply plays, or within 500 ms after, is ignored', () async {
    final s = session();
    player.hold = Completer<void>();
    stt.nextUtterance = 'hello';
    await s.pressDown();
    wait(800);
    final first = s.pressUp();
    await pumpEventQueue();
    expect(player.plays, hasLength(1), reason: 'the reply is playing');

    await s.pressDown(); // during playback
    expect(stt.begins, 1);
    expect(stt.requests, hasLength(1));

    player.hold!.complete();
    await first;
    wait(300);
    await s.pressDown(); // 300 ms after the line ended
    expect(stt.begins, 1);

    wait(250);
    await s.pressDown(); // 550 ms after: the mic is open
    expect(stt.begins, 2);
  });

  test('a press shorter than 300 ms is ignored', () async {
    final s = session();
    await turn(s, 'hi', holdMs: 200);
    expect(stt.cancels, 1);
    expect(stt.finishes, 0);
    expect(chat.calls, isEmpty);
    expect(out.fallbacks, 0);
    expect(s.phase, TalkPhase.idle);
  });

  test('a chat timeout: the friend says the fallback line, nothing is kept', () async {
    final s = session(chatTimeout: const Duration(milliseconds: 50));
    chat.answer = (_) => Completer<String>().future; // never answers
    await turn(s, 'tell me a story');
    expect(out.fallbacks, 1);
    expect(tts.calls, isEmpty);
    expect(player.plays, isEmpty);
    expect(s.history, isEmpty);
    expect(s.phase, TalkPhase.idle);
  });

  test('a chat error and an empty transcript also give the fallback line', () async {
    final s = session();
    chat.answer = (_) async => throw const ChatException('refusal');
    await turn(s, 'something');
    wait(1000);
    await turn(s, '   ');
    expect(out.fallbacks, 2);
    expect(chat.calls, hasLength(1));
  });

  test('a chat failure after end() speaks no fallback', () async {
    final s = session();
    final gate = Completer<String>();
    chat.answer = (_) => gate.future;
    stt.nextUtterance = 'hello';
    await s.pressDown();
    wait(800);
    final up = s.pressUp();
    await pumpEventQueue();
    expect(chat.calls, hasLength(1));
    await s.end();
    gate.completeError(const ChatException('network'));
    await up;
    expect(out.fallbacks, 0);
    expect(out.lines, isEmpty);
  });

  test('a TTS failure after end() speaks no fallback', () async {
    final gate = Completer<Uint8List>();
    final s = TalkSession(
        stt: stt, chat: chat, tts: _SlowTts(gate.future), player: player, out: out, lang: 'te-IN', voice: voice, now: () => clock);
    stt.nextUtterance = 'again';
    await s.pressDown();
    wait(800);
    final up = s.pressUp();
    await pumpEventQueue();
    await s.end();
    gate.completeError(const TtsException('bad_audio'));
    await up;
    expect(out.fallbacks, 0);
  });

  test('dispose closes the player and both clients', () async {
    final s = session();
    await s.end();
    s.dispose();
    await pumpEventQueue();
    expect(player.disposes, 1);
    expect(chat.closes, 1);
    expect(tts.closes, 1);
  });

  test('history keeps the last 10 messages and is dropped when the session ends', () async {
    final s = session();
    for (var i = 1; i <= 7; i++) {
      await turn(s, 'turn $i');
      wait(1000);
    }
    expect(s.history, hasLength(10));
    expect(s.history.first, const ChatMessage('user', 'turn 3'));
    expect(s.history.last, const ChatMessage('assistant', 'reply to turn 7'));
    expect(chat.calls.last.history, hasLength(10), reason: 'turn 7 was sent the 10 latest messages');
    expect(chat.calls.last.history.first, const ChatMessage('user', 'turn 2'));

    await s.end();
    expect(s.history, isEmpty);
    expect(player.stops, greaterThan(0));
  });

  test("the child's nickname is sent as {child}, and the reply says it back", () async {
    final s = session(nickname: 'Ravi');
    chat.answer = (_) async => 'Hello {child}!';
    await turn(s, 'I am Ravi, ravi likes Ravindra');
    expect(chat.calls.single.text, 'I am {child}, {child} likes Ravindra');
    expect(s.history.first.content, 'I am {child}, {child} likes Ravindra');
    expect(tts.calls.single.text, 'Hello Ravi!');
    expect(redactNickname('Telugu రవి name', 'రవి'), 'Telugu {child} name');
  });

  test('WAV length comes from the header; sibling voices and age band', () {
    expect(wavDurationMs(wavOf(1500)), 1500);
    expect(wavDurationMs(Uint8List.fromList([1, 2, 3])), isNull);
    expect(talkVoiceFor('akka', null).speakers['te'], isNotEmpty);
    expect(talkVoiceFor('elder_brother', FriendVoice.standard).speakers['kn'], 'chetan_kn_conversation');
    expect(talkVoiceFor('surya', voice), same(voice));
    expect(ageFromBand('3-5'), 4);
    expect(ageFromBand('6-8'), 7);
    expect(ageFromBand('x'), isNull);
  });
}
