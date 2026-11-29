// Manual tool: plays "the phone" against a running TV app so its lesson scenes
// can be looked at without the real phone flow. Skipped unless CHIKUU_TV_HOST is set.
//
//   CHIKUU_TV_URL=ws://127.0.0.1:8799/relay?role=phone&code=1234 (web TV via the relay), or
//   CHIKUU_TV_HOST=192.168.68.103 CHIKUU_TV_CODE=1234 CHIKUU_TV_STEP=card \
//     flutter test test/manual/drive_tv_test.dart
//
// CHIKUU_TV_CODE: the pairing code the TV shows (first time only; the token is printed).
// CHIKUU_TV_TOKEN: a token from an earlier run (skips pairing).
// CHIKUU_TV_STEP: card | two | cheer | summary | goodnight. Holds the scene for CHIKUU_TV_HOLD seconds (default 30).
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final host = env['CHIKUU_TV_HOST'];
  // or a full WebSocket URL, e.g. a relay join: ws://127.0.0.1:8799/relay?role=phone&code=1234
  final url = env['CHIKUU_TV_URL'];
  test('drive the TV through a scene', () async {
    final ws = await WebSocket.connect(url ?? 'ws://$host:${env['CHIKUU_TV_PORT'] ?? 47800}/ws');
    final codec = Codec();
    final rx = StreamController<Packet>.broadcast();
    ws.listen((f) {
      if (f is! String) return;
      final d = Codec.decode(f);
      if (d is DecodedPacket) rx.add(d.packet);
    });
    void send(Packet p) => ws.add(codec.encode(p));
    Future<T> next<T extends Packet>() => rx.stream.where((p) => p is T).cast<T>().first.timeout(const Duration(seconds: 10));
    final beat = Timer.periodic(const Duration(seconds: 1), (_) => send(const Beat()));

    final welcomeOrPair = rx.stream.firstWhere((p) => p is Welcome || p is PairRequired).timeout(const Duration(seconds: 10));
    send(Hello(phoneId: 'tv-driver', token: env['CHIKUU_TV_TOKEN']));
    if (await welcomeOrPair is PairRequired) {
      final ok = next<PairOk>();
      final welcome = next<Welcome>(); // may arrive together with PairOk
      send(Pair(env['CHIKUU_TV_CODE'] ?? ''));
      // ignore: avoid_print
      print('TOKEN=${(await ok).token}');
      await welcome;
    }
    send(const PacksNeed([]));
    final reply = next<ClockReply>();
    send(ClockPing(DateTime.now().millisecondsSinceEpoch));
    final tv = (await reply).tv;

    var n = 0;
    void say(String actor, String text, {String? card}) => send(Cue(
        cueId: 'c${n++}',
        actor: actor,
        lineId: 'l$n',
        at: tv + 400 + n * 10,
        durMs: 3500,
        caption: Caption(text, 'en'),
        card: card));

    switch (env['CHIKUU_TV_STEP'] ?? 'card') {
      case 'card':
        send(Scene(SceneName.card, cast: const ['surya', 'vennela'], title: env['CHIKUU_TV_TITLE']));
        send(const Card(show: 'mango'));
        say('surya', 'Look! A mango. Say it with me: mango!', card: 'mango');
      case 'two':
        send(Scene(SceneName.twoChoice, cast: const ['surya', 'vennela'], title: env['CHIKUU_TV_TITLE']));
        send(const Card(mode: 'two', choices: ['mango', 'banana']));
        say('vennela', 'Which one is the banana?');
      case 'cheer':
        send(Scene(SceneName.card, cast: const ['surya', 'vennela'], title: env['CHIKUU_TV_TITLE']));
        send(const Card(show: 'banana'));
        say('surya', 'Yes! That is the banana. Well done!', card: 'banana');
        send(const React(ReactKind.cheer, actor: 'surya'));
      case 'summary':
        send(Scene(SceneName.summary, cast: const ['surya', 'vennela'], title: env['CHIKUU_TV_TITLE']));
      case 'goodnight':
        send(Scene(SceneName.goodnight, cast: const ['surya', 'vennela'], title: env['CHIKUU_TV_TITLE']));
    }
    await Future<void>.delayed(Duration(seconds: int.tryParse(env['CHIKUU_TV_HOLD'] ?? '') ?? 30));
    beat.cancel();
    await ws.close();
  }, skip: host == null && url == null ? 'set CHIKUU_TV_HOST or CHIKUU_TV_URL to drive a running TV app' : false, timeout: const Timeout(Duration(minutes: 3)));
}
