// Live talk: one hold-to-talk turn with fake speech, backend, player and output,
// and the safe /talk/* routes over a fake HTTP server.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_phone/config.dart';
import 'package:chikuu_phone/talk/chat_client.dart';
import 'package:chikuu_phone/talk/dev_talk_backend.dart';
import 'package:chikuu_phone/talk/friend_voices.dart';
import 'package:chikuu_phone/talk/live_talk.dart';
import 'package:chikuu_phone/talk/talk_api.dart';
import 'package:chikuu_phone/talk/talk_player.dart';
import 'package:chikuu_phone/talk/talk_session.dart';
import 'package:chikuu_phone/talk/tts_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

class FakeBackend implements TalkBackend {
  final calls = <({String text, String lang, List<TalkTurn> history, List<String> scrub, int? age})>[];
  final spoken = <FriendReply>[];
  Future<FriendReply> Function(String text) answer = (t) async =>
      FriendReply('reply to $t', lang: 'te-IN', sig: 'sig:$t');
  Future<Uint8List> Function(FriendReply r)? voice;
  int ms = 1200;
  int closes = 0;
  @override
  void close() => closes++;
  @override
  Future<FriendReply> reply({
    required String text,
    required String lang,
    required List<TalkTurn> history,
    List<String> scrub = const [],
    int? age,
  }) {
    calls.add((text: text, lang: lang, history: history, scrub: scrub, age: age));
    return answer(text);
  }

  @override
  Future<Uint8List> speak(FriendReply r) async {
    spoken.add(r);
    return voice != null ? voice!(r) : wavOf(ms);
  }
}

class FakeChat implements ChatClient {
  final calls = <({String text, List<ChatMessage> history})>[];
  String answer = 'Hello {child}!';
  int closes = 0;
  @override
  void close() => closes++;
  @override
  Future<String> reply({
    required String text,
    required String lang,
    List<ChatMessage> history = const [],
    int? age,
  }) async {
    calls.add((text: text, history: history));
    return answer;
  }
}

class FakeTts implements TtsClient {
  final calls = <({String text, FriendVoice voice})>[];
  int closes = 0;
  @override
  void close() => closes++;
  @override
  Future<Uint8List> synth({required String text, required String lang, required FriendVoice voice}) async {
    calls.add((text: text, voice: voice));
    return wavOf(900);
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
  int fallbacks = 0, thinks = 0, distresses = 0;
  @override
  void mouth(double seconds) => mouths.add(seconds);
  @override
  Future<void> line(String text, int durMs, Future<void> Function() play) async {
    lines.add((text: text, durMs: durMs));
    await play();
  }

  @override
  Future<void> fallback() async => fallbacks++;
  @override
  void thinking() => thinks++;
  @override
  void distress() => distresses++;
}

class MemoryTokenStore implements TalkTokenStore {
  InstallToken? saved;
  @override
  Future<String> installId() async => 'install-1';
  @override
  Future<InstallToken?> read() async => saved;
  @override
  Future<void> write(InstallToken? t) async => saved = t;
}

/// The server's /talk/* routes: records every request, answers by [onReply].
class FakeTalkServer {
  final requests = <http.Request>[];
  final now = DateTime(2026, 11, 30, 10);
  int registers = 0;
  final valid = <String>{}; // tokens the server accepts
  Map<String, Object?> Function(Map<String, Object?> body) onReply = (b) => {
    'reply': 'Hello {child}!',
    'lang': b['lang'],
    'flagged': false,
    'sig': 'sig-${b['text']}',
    'exp': 1764500000,
  };
  bool refuseAll = false;
  http.Response? registerAnswer, replyAnswer, ttsAnswer; // set: answered instead

  List<http.Request> to(String path) => [
    for (final r in requests)
      if (r.url.path == path) r,
  ];
  Map<String, Object?> body(http.Request r) => (jsonDecode(r.body) as Map).cast<String, Object?>();

  MockClient client() => MockClient((r) async {
    requests.add(r);
    switch (r.url.path) {
      case '/talk/register' when registerAnswer != null:
        return registerAnswer!;
      case '/talk/reply' when replyAnswer != null:
        return replyAnswer!;
      case '/talk/tts' when ttsAnswer != null:
        return ttsAnswer!;
      case '/talk/register':
        if (r.headers['X-App-Key'] != 'app-key') return http.Response('{"error":"bad key"}', 403);
        final token = 'tok${++registers}';
        valid.add(token);
        final exp = now.add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000;
        return http.Response(jsonEncode({'token': token, 'exp': exp}), 200);
      case '/talk/reply':
      case '/talk/tts':
        final bearer = (r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
        if (refuseAll || !valid.contains(bearer)) return http.Response('{"error":"unauthorized"}', 401);
        if (r.url.path == '/talk/tts') {
          return http.Response.bytes(wavOf(700), 200, headers: {'content-type': 'audio/wav'});
        }
        return http.Response.bytes(utf8.encode(jsonEncode(onReply(body(r)))), 200);
    }
    return http.Response('', 404);
  });
}

void main() {
  late FakeSpeechProvider stt;
  late FakeBackend backend;
  late FakePlayer player;
  late FakeOut out;
  late DateTime clock;

  TalkSession session({
    String nickname = 'Ravi',
    Duration replyTimeout = const Duration(seconds: 6),
    TalkBackend? use,
  }) => TalkSession(
    stt: stt,
    backend: use ?? backend,
    player: player,
    out: out,
    lang: 'te-IN',
    nickname: nickname,
    age: 4,
    now: () => clock,
    replyTimeout: replyTimeout,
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
    backend = FakeBackend();
    player = FakePlayer();
    out = FakeOut();
    clock = DateTime(2026, 11, 30, 10);
  });

  test('happy path: the words go to the reply route, the reply is spoken with the mouth moving', () async {
    final s = session();
    await turn(s, 'what is your name');

    expect(stt.requests.single.lang, 'te-IN');
    expect(out.thinks, 1, reason: 'the friend looks like it is thinking while waiting');
    final call = backend.calls.single;
    expect(call.text, 'what is your name');
    expect(call.lang, 'te-IN');
    expect(call.age, 4);
    expect(call.history, isEmpty);
    expect(call.scrub, ['Ravi']);
    expect(backend.spoken.single.text, 'reply to what is your name');
    expect(player.plays, hasLength(1));
    expect(out.lines.single.durMs, 1200);
    expect(out.mouths.single, closeTo(1.2, 0.001));
    expect(out.fallbacks, 0);
    expect(s.history, const [
      TalkTurn.user('what is your name'),
      TalkTurn.friend('reply to what is your name', sig: 'sig:what is your name'),
    ]);
    expect(s.phase, TalkPhase.idle);
  });

  test('timeouts: speech 8 s, reply 6 s, voice 6 s', () {
    final s = TalkSession(stt: stt, backend: backend, player: player, out: out, lang: 'te-IN');
    expect(s.sttTimeout, const Duration(seconds: 8));
    expect(s.replyTimeout, const Duration(seconds: 6));
    expect(s.ttsTimeout, const Duration(seconds: 6));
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
    expect(backend.calls, isEmpty);
    expect(out.fallbacks, 0);
    expect(s.phase, TalkPhase.idle);
  });

  test('a reply timeout: the friend says the fallback line, nothing is kept', () async {
    final s = session(replyTimeout: const Duration(milliseconds: 50));
    backend.answer = (_) => Completer<FriendReply>().future; // never answers
    await turn(s, 'tell me a story');
    expect(out.fallbacks, 1);
    expect(backend.spoken, isEmpty);
    expect(player.plays, isEmpty);
    expect(s.history, isEmpty);
    expect(s.phase, TalkPhase.idle);
  });

  test('a reply error and an empty transcript also give the fallback line', () async {
    final s = session();
    backend.answer = (_) async => throw const TalkException('http_500');
    await turn(s, 'something');
    wait(1000);
    await turn(s, '   ');
    expect(out.fallbacks, 2);
    expect(backend.calls, hasLength(1));
  });

  test('a reply failure after end() speaks no fallback', () async {
    final s = session();
    final gate = Completer<FriendReply>();
    backend.answer = (_) => gate.future;
    stt.nextUtterance = 'hello';
    await s.pressDown();
    wait(800);
    final up = s.pressUp();
    await pumpEventQueue();
    expect(backend.calls, hasLength(1));
    await s.end();
    gate.completeError(const TalkException('network'));
    await up;
    expect(out.fallbacks, 0);
    expect(out.lines, isEmpty);
  });

  test('a TTS failure after end() speaks no fallback', () async {
    final gate = Completer<Uint8List>();
    backend.voice = (_) => gate.future;
    final s = session();
    stt.nextUtterance = 'again';
    await s.pressDown();
    wait(800);
    final up = s.pressUp();
    await pumpEventQueue();
    await s.end();
    gate.completeError(const TalkException('bad_audio'));
    await up;
    expect(out.fallbacks, 0);
  });

  test('dispose closes the player and the backend', () async {
    final s = session();
    await s.end();
    s.dispose();
    await pumpEventQueue();
    expect(player.disposes, 1);
    expect(backend.closes, 1);
  });

  test('history keeps the last 10 messages and is dropped when the session ends', () async {
    final s = session();
    for (var i = 1; i <= 7; i++) {
      await turn(s, 'turn $i');
      wait(1000);
    }
    expect(s.history, hasLength(10));
    expect(s.history.first, const TalkTurn.user('turn 3'));
    expect(s.history.last, const TalkTurn.friend('reply to turn 7', sig: 'sig:turn 7'));
    expect(backend.calls.last.history, hasLength(10), reason: 'turn 7 was sent the 10 latest messages');
    expect(backend.calls.last.history.first, const TalkTurn.user('turn 2'));

    await s.end();
    expect(s.history, isEmpty);
    expect(player.stops, greaterThan(0));
  });

  test('the nickname is sent as {child} and put back only in the caption, never in the text for speech', () async {
    final s = session(nickname: 'Ravi');
    backend.answer = (_) async => const FriendReply('Hello {child}!', lang: 'te-IN', sig: 'x');
    await turn(s, 'I am Ravi, ravi likes Ravindra');
    expect(backend.calls.single.text, 'I am {child}, {child} likes Ravindra');
    expect(s.history.first.text, 'I am {child}, {child} likes Ravindra');
    expect(backend.spoken.single.text, 'Hello {child}!');
    expect(out.lines.single.text, 'Hello Ravi!');
    expect(redactNickname('Telugu రవి name', 'రవి'), 'Telugu {child} name');
  });

  test('nickname spellings for scrub: as typed, plus Latin letters for a Telugu or Hindi nickname', () {
    expect(nicknameSpellings(''), isEmpty);
    expect(nicknameSpellings(' Ravi '), ['Ravi']);
    final te = nicknameSpellings('రవి');
    expect(te, hasLength(2));
    expect(te.first, 'రవి');
    expect(te.last, matches(RegExp(r'^[a-z]+$')));
    expect(nicknameSpellings('रवि').last, matches(RegExp(r'^[a-z]+$')));
  });

  test('a flagged reply is still spoken; distress leaves a parent note only', () async {
    final s = session();
    backend.answer = (_) async => const FriendReply(
      'Let us take a slow breath together.',
      lang: 'te-IN',
      flagged: true,
      reason: 'distress',
      sig: 'f',
    );
    await turn(s, 'i am sad');
    expect(out.lines.single.text, 'Let us take a slow breath together.');
    expect(player.plays, hasLength(1));
    expect(out.fallbacks, 0);
    expect(out.distresses, 1);

    wait(1000);
    backend.answer = (_) async =>
        const FriendReply('Shall we sing?', lang: 'te-IN', flagged: true, reason: 'topic', sig: 'g');
    await turn(s, 'something else');
    expect(out.lines.last.text, 'Shall we sing?');
    expect(out.distresses, 1, reason: 'only distress notes the parent');
  });

  test('dev backend (debug only): history roles map to the chat route, {child} is left out of speech', () async {
    final chat = FakeChat(), tts = FakeTts();
    const voice = FriendVoice(speakers: {'te': 'kavitha_te_conversation'}, pitch: 0.1);
    final s = session(
      use: DevTalkBackend(chat: chat, tts: tts, voice: voice),
    );
    await turn(s, 'hi Ravi');
    wait(1000);
    await turn(s, 'again');
    expect(chat.calls.first.text, 'hi {child}');
    expect(chat.calls.last.history, const [
      ChatMessage('user', 'hi {child}'),
      ChatMessage('assistant', 'Hello {child}!'),
    ]);
    expect(tts.calls.first.text, 'Hello!');
    expect(tts.calls.first.voice, same(voice));
    expect(out.lines.first.text, 'Hello Ravi!');
    s.dispose();
    expect(chat.closes, 1);
    expect(tts.closes, 1);
  });

  group('safe routes /talk/*', () {
    late FakeTalkServer server;
    late MemoryTokenStore store;

    InstallAuth auth() => InstallAuth(
      baseUrl: 'https://chikuu.test/',
      appKey: 'app-key',
      store: store,
      client: server.client(),
      now: () => server.now,
    );
    SafeTalkBackend safe(InstallAuth a) =>
        SafeTalkBackend(baseUrl: 'https://chikuu.test', friendId: 'akka', auth: a, client: server.client());

    setUp(() {
      server = FakeTalkServer();
      store = MemoryTokenStore();
    });

    test('happy path: registers once, sends scrub and the signed history, speaks the exact reply', () async {
      final s = session(use: safe(auth()));
      await turn(s, 'I am Ravi');
      wait(1000);
      await turn(s, 'what do you like');

      final reg = server.to('/talk/register').single;
      expect(reg.headers['X-App-Key'], 'app-key');
      expect(server.body(reg), {'installId': 'install-1'});
      expect(store.saved?.token, 'tok1');

      final replies = server.to('/talk/reply');
      expect(replies, hasLength(2));
      expect(replies.first.headers['Authorization'], 'Bearer tok1');
      expect(server.body(replies.first), {
        'friendId': 'akka',
        'lang': 'te',
        'age': 4,
        'text': 'I am {child}',
        'history': [],
        'scrub': ['Ravi'],
      });
      expect(server.body(replies.last)['history'], [
        {'role': 'user', 'text': 'I am {child}'},
        {'role': 'friend', 'text': 'Hello {child}!', 'sig': 'sig-I am {child}'},
      ]);

      final tts = server.to('/talk/tts');
      expect(server.body(tts.first), {
        'friendId': 'akka',
        'lang': 'te',
        'text': 'Hello {child}!',
        'sig': 'sig-I am {child}',
        'exp': 1764500000,
      });
      for (final r in tts) {
        expect(r.body, isNot(contains('Ravi')), reason: 'the nickname never goes to speech');
      }
      expect(out.lines.map((l) => l.text), ['Hello Ravi!', 'Hello Ravi!']);
      expect(out.fallbacks, 0);
    });

    test('a 401 registers again once and retries; a second 401 gives up with the fallback line', () async {
      store.saved = InstallToken('old', server.now.add(const Duration(days: 10))); // the server forgot it
      final s = session(use: safe(auth()));
      await turn(s, 'hello');

      expect(server.to('/talk/register'), hasLength(1));
      final replies = server.to('/talk/reply');
      expect(replies.map((r) => r.headers['Authorization']), ['Bearer old', 'Bearer tok1']);
      expect(out.lines.single.text, 'Hello Ravi!');
      expect(store.saved?.token, 'tok1');

      server.refuseAll = true;
      wait(1000);
      await turn(s, 'again');
      expect(server.to('/talk/register'), hasLength(2), reason: 'one more registration, not a loop');
      expect(server.to('/talk/reply'), hasLength(4));
      expect(out.fallbacks, 1);
    });

    test('an expired token is replaced before the first call', () async {
      store.saved = InstallToken('stale', server.now.subtract(const Duration(minutes: 1)));
      final a = auth();
      expect(await a.token(), 'tok1');
      expect(await a.token(), 'tok1', reason: 'kept until it expires');
      expect(server.to('/talk/register'), hasLength(1));
    });

    test('a flagged distress reply is still spoken through /talk/tts', () async {
      server.onReply = (b) => {
        'reply': 'I am here with you.',
        'lang': 'te-IN',
        'flagged': true,
        'reason': 'distress',
        'lineId': 'calm.1',
        'sig': 'S',
        'exp': 9,
      };
      final s = session(use: safe(auth()));
      await turn(s, 'nobody likes me');
      expect(server.body(server.to('/talk/tts').single), {
        'friendId': 'akka',
        'lang': 'te',
        'text': 'I am here with you.',
        'sig': 'S',
        'exp': 9,
      });
      expect(out.lines.single.text, 'I am here with you.');
      expect(out.distresses, 1);
    });

    test("the server's own model_flag (tell_grownup) counts as distress", () async {
      server.onReply = (b) => {
        'reply': 'Let us tell a grown-up.',
        'lang': 'te',
        'flagged': true,
        'reason': 'model_flag',
        'lineId': 'tell_grownup',
        'sig': 'M',
        'exp': 9,
      };
      final s = session(use: safe(auth()));
      await turn(s, 'something scary');
      expect(out.distresses, 1);
    });

    test('a bad sig at /talk/tts is not a token problem: no new registration, the fallback line', () async {
      server.ttsAnswer = http.Response('{"error":{"code":"bad_sig"}}', 401);
      final a = auth();
      final s = session(use: safe(a));
      await turn(s, 'hello');
      expect(server.to('/talk/register'), hasLength(1));
      expect(server.to('/talk/tts'), hasLength(1));
      expect(out.fallbacks, 1);
      expect(out.lines, isEmpty);
      expect(a.off, isFalse);
    });

    test('a revoked install (403) or a server without an AI model (501) turns live talk off', () async {
      server.registerAnswer = http.Response('{"error":{"code":"revoked"}}', 403);
      final a = auth();
      await expectLater(a.token(), throwsA(isA<TalkException>().having((e) => e.kind, 'kind', 'revoked')));
      expect(a.off, isTrue);
      await expectLater(a.token(), throwsA(isA<TalkException>()));
      expect(server.to('/talk/register'), hasLength(1), reason: 'no more registrations once revoked');

      server.registerAnswer = null;
      server.replyAnswer = http.Response('{"error":{"code":"no_model"}}', 501);
      final b = auth();
      final s = session(use: safe(b));
      await turn(s, 'hello');
      expect(b.off, isTrue);
      expect(out.fallbacks, 1);
    });

    test("the server's unavailable line (200, say_again) is spoken as usual", () async {
      server.onReply = (b) => {
        'reply': 'Say that again?',
        'lang': 'te-IN',
        'flagged': false,
        'reason': 'unavailable',
        'lineId': 'say_again',
        'sig': '1764500000.abc',
        'exp': 1764500000,
      };
      final s = session(use: safe(auth()));
      await turn(s, 'hello');
      expect(out.lines.single.text, 'Say that again?');
      expect(server.body(server.to('/talk/tts').single)['sig'], '1764500000.abc');
    });

    test('release builds refuse an http backend', () {
      expect(AppConfig.backendAllowed('http://192.168.1.35:8787', release: true), isFalse);
      expect(AppConfig.backendAllowed('https://chikuu.nohumans.in', release: true), isTrue);
      expect(AppConfig.backendAllowed('http://192.168.1.35:8787', release: false), isTrue);
      expect(AppConfig.backendAllowed('', release: false), isFalse);
      expect(
        () => InstallAuth(baseUrl: 'http://x.test', appKey: 'k', store: store, release: true),
        throwsArgumentError,
      );
      expect(
        () => SafeTalkBackend(baseUrl: 'http://x.test', friendId: 'akka', auth: auth(), release: true),
        throwsArgumentError,
      );
      expect(InstallAuth(baseUrl: 'http://x.test', appKey: 'k', store: store, release: false), isA<InstallAuth>());
    });
  });

  test('WAV length, install ids, token expiry and age band', () {
    expect(wavDurationMs(wavOf(1500)), 1500);
    expect(wavDurationMs(Uint8List.fromList([1, 2, 3])), isNull);
    expect(talkVoiceFor('akka', null).speakers['te'], isNotEmpty);
    expect(newInstallId(), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(newInstallId(), isNot(newInstallId()));
    expect(parseExp(1764500000), DateTime.fromMillisecondsSinceEpoch(1764500000000));
    expect(parseExp(1764500000000), DateTime.fromMillisecondsSinceEpoch(1764500000000));
    expect(parseExp('2026-12-30T00:00:00Z'), DateTime.utc(2026, 12, 30));
    expect(parseExp(null), isNull);
    expect(ageFromBand('3-5'), 4);
    expect(ageFromBand('6-8'), 7);
    expect(ageFromBand('x'), isNull);
  });
}
