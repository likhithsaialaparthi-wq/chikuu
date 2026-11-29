// The TV link server over a real local socket: hello -> pair.required ->
// wrong code -> right code -> pair.ok + welcome -> clock -> packs -> stage
// packets; a known token skips the code; version mismatch is refused.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/link_server.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Client {
  final WebSocket ws;
  final codec = Codec();
  final _q = StreamController<Packet>();
  late final StreamIterator<Packet> _it = StreamIterator(_q.stream);
  Client(this.ws) {
    ws.listen((f) {
      final d = Codec.decode(f as String);
      if (d is DecodedPacket && d.packet is! Beat) _q.add(d.packet);
      if (d is DecodedPacket && d.packet is ErrorPacket) {}
    }, onDone: _q.close);
  }
  static Future<Client> connect(int port) async => Client(await WebSocket.connect('ws://127.0.0.1:$port/ws'));
  void send(Packet p) => ws.add(codec.encode(p));
  Future<Packet> next() async {
    final ok = await _it.moveNext().timeout(const Duration(seconds: 3));
    if (!ok) throw StateError('closed');
    return _it.current;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pairing, welcome, clock, packs and stage packets', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final stage = StageModel();
    final link = LinkServer(stage, prefs);
    await link.start();
    expect(link.port, greaterThan(0));

    final c = await Client.connect(link.port);
    c.send(const Hello(phoneId: 'p1'));
    expect(await c.next(), isA<PairRequired>());
    expect(link.showCode, isTrue);

    final code = link.pairing.code;
    final wrong = code == '1000' ? '1001' : '1000';
    c.send(Pair(wrong));
    final fail = await c.next() as PairFail;
    expect(fail.triesLeft, 4);

    c.send(Pair(code));
    final ok = await c.next() as PairOk;
    expect(ok.token.length, 22);
    final welcome = await c.next() as Welcome;
    expect(welcome.bootId, link.bootId);
    expect(prefs.getStringList('tokens'), [ok.token]);

    c.send(const ClockPing(5));
    final r = await c.next() as ClockReply;
    expect(r.t0, 5);

    c.send(const PacksNeed([PackRef('te-core', 1)]));
    expect(await c.next(), isA<PacksReady>());

    c.send(const Scene(SceneName.tvRoom));
    c.send(const Card(show: 'elephant'));
    c.send(const React(ReactKind.cheer));
    c.send(Cue(cueId: 'c1', actor: 'surya', lineId: 'l', at: stage.nowMs + 100, durMs: 1000, caption: const Caption('ఏనుగు', 'te')));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(stage.scene, SceneName.tvRoom);
    expect(stage.cardShow, 'elephant');
    expect(stage.react?.kind, ReactKind.cheer);
    expect(stage.mouthTimeMs(), isNotNull); // mouth is moving
    c.send(const LineDone('c1'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(stage.mouthTimeMs(), isNull); // closed after line.done

    c.send(const Card(show: null, mode: 'two', choices: ['elephant', 'cat']));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(stage.scene, SceneName.twoChoice);
    link.sendTap('cat');
    final tap = await c.next() as Tap;
    expect(tap.wordId, 'cat');
    await c.ws.close();

    // a second connection with the token skips the code
    final c2 = await Client.connect(link.port);
    c2.send(Hello(phoneId: 'p1', token: ok.token));
    expect(await c2.next(), isA<Welcome>());

    // unpair forgets the token
    c2.send(const Unpair());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(link.pairing.isKnownToken(ok.token), isFalse);
    await c2.ws.close();

    // version mismatch -> error{version} and close
    final c3 = await Client.connect(link.port);
    c3.ws.add('{"v":2,"t":"hello","id":"x-1","body":{}}');
    final e = await c3.next() as ErrorPacket;
    expect(e.code, 'version');
    link.dispose();
  });

  test('a friends packet after pairing replaces the registry', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final bundled = FriendRegistry.fromJson({
      'friends': [
        {'id': 'surya', 'names': {'en': 'Surya'}},
      ]
    });
    final stage = StageModel(registry: bundled);
    var notified = 0;
    stage.addListener(() => notified++);
    final link = LinkServer(stage, prefs);
    await link.start();
    final c = await Client.connect(link.port);
    c.send(const Hello(phoneId: 'p2'));
    expect(await c.next(), isA<PairRequired>());
    c.send(Pair(link.pairing.code));
    expect(await c.next(), isA<PairOk>());
    expect(await c.next(), isA<Welcome>());
    expect(stage.registry.byId('tara'), isNull);

    notified = 0;
    c.send(const Friends(FriendRegistry([
      Friend(id: 'surya', names: {'en': 'Surya'}),
      Friend(id: 'tara', names: {'en': 'Tara'}),
    ])));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(stage.registry.byId('tara')?.name('en'), 'Tara');
    expect(stage.actors, ['surya', 'tara']);
    expect(notified, greaterThan(0));
    await c.ws.close();
    link.dispose();
  });

  test('stage packets before pairing are ignored', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final stage = StageModel();
    final link = LinkServer(stage, prefs);
    await link.start();
    final c = await Client.connect(link.port);
    c.send(const Hello(phoneId: 'p9', token: 'not-a-real-token'));
    expect(await c.next(), isA<PairRequired>());
    c.send(const Scene(SceneName.goodnight));
    c.send(const ClockPing(1));
    c.send(const Friends(FriendRegistry([Friend(id: 'tara', names: {'en': 'Tara'})])));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(stage.scene, SceneName.pairing);
    expect(stage.registry.isEmpty, isTrue);
    await c.ws.close();
    link.dispose();
  });
}
