import 'dart:convert';
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

final samples = <Packet>[
  const Hello(phoneId: 'p1', token: 'tok'),
  const Hello(phoneId: 'p2'),
  const Welcome(tvId: 'tv1', tvName: 'Living room', bootId: 'b1', packs: [PackRef('te-core', 3)]),
  const PairRequired(),
  const Pair('4729'),
  const PairOk('abc_-123'),
  const PairFail(triesLeft: 3, cooldownSec: 0),
  const Unpair(),
  const ClockPing(1234),
  const ClockReply(1234, 99999),
  const PacksNeed([PackRef('te-core', 3), PackRef('cast', 1)]),
  const PacksReady([PackRef('te-core', 3)], missing: [PackRef('cast', 1)]),
  const Scene(SceneName.tvRoom, cast: ['surya', 'vennela'], look: 'everyday'),
  const Scene(SceneName.card, title: 'Animals · Fruits'),
  const Cue(
      cueId: 'c1',
      actor: 'surya',
      lineId: 'te.rar.prompt.elephant',
      at: 5000,
      durMs: 2840,
      pose: 'cheer',
      face: 'happy',
      caption: Caption('ఏనుగు', 'te'),
      card: 'elephant'),
  const Cue(cueId: 'c2', actor: 'surya', lineId: 'x', at: 1, durMs: 2),
  const CueStarted('c1', 5012),
  const LineDone('c1'),
  const Card(show: 'elephant'),
  const Card(show: null, mode: 'two', choices: ['elephant', 'cat']),
  const Listen(true, who: 'surya'),
  const Level(0.5),
  const React(ReactKind.cheer, actor: 'surya'),
  const Tap('elephant'),
  const Snapshot(scene: SceneName.card, card: Card(show: 'cat'), paused: true,
      caption: Caption('పిల్లి', 'te'),
      cue: Cue(cueId: 'c3', actor: 'surya', lineId: 'l', at: 10, durMs: 20)),
  const Pause(),
  const Resume(),
  const End('timeUp'),
  const Beat(),
  const ErrorPacket('version', 'Please update'),
  const Friends(FriendRegistry([
    Friend(id: 'surya', gender: 'm', names: {'en': 'Surya', 'te': 'సూర్య'}, art: {'neutral': 'friend-surya-neutral'}),
    Friend(id: 'vennela', gender: 'f', names: {'en': 'Vennela'}),
  ])),
];

void main() {
  test('every packet type has a sample', () {
    final covered = samples.map((p) => p.type).toSet();
    expect(covered, Packet.knownTypes.toSet());
  });

  test('every packet round-trips', () {
    final codec = Codec(ids: PacketIds(random: Random(1)));
    for (final p in samples) {
      final frame = codec.encode(p);
      final d = Codec.decode(frame);
      expect(d, isA<DecodedPacket>(), reason: p.type);
      final got = (d as DecodedPacket).packet;
      expect(got.type, p.type);
      expect(jsonEncode(got.toBody()), jsonEncode(p.toBody()), reason: p.type);
    }
  });

  test('envelope: v, t, id with connection id and counter', () {
    final codec = Codec(ids: PacketIds(random: Random(7)));
    final a = jsonDecode(codec.encode(const Beat())) as Map;
    final b = jsonDecode(codec.encode(const Beat())) as Map;
    expect(a['v'], 1);
    expect(a['t'], 'beat');
    final cid = codec.ids.connectionId;
    expect(cid, hasLength(4));
    expect(a['id'], '$cid-1');
    expect(b['id'], '$cid-2');
  });

  test('version mismatch is reported', () {
    final d = Codec.decode('{"v":2,"t":"beat","id":"a-1","body":{}}');
    expect(d, isA<DecodedVersionMismatch>());
    expect(Codec.decode('{"t":"beat","id":"a-1","body":{}}'), isA<DecodedVersionMismatch>());
  });

  test('unknown type is ignored, not an error', () {
    expect(Codec.decode('{"v":1,"t":"dance","id":"a-1","body":{}}'), isA<DecodedUnknown>());
  });

  test('malformed frames', () {
    expect(Codec.decode('not json'), isA<DecodedMalformed>());
    expect(Codec.decode('[1,2]'), isA<DecodedMalformed>());
    expect(Codec.decode('{"v":1,"t":"pair","id":"a-1","body":{}}'), isA<DecodedMalformed>());
    expect(Codec.decode('{"v":1,"t":"scene","id":"a-1","body":{"scene":"disco","cast":[]}}'),
        isA<DecodedMalformed>());
    expect(Codec.decode('{"v":1,"t":"level","id":"a-1","body":{"v":3}}'), isA<DecodedMalformed>());
    expect(Codec.decode('{"v":1,"t":"react","id":"a-1","body":{"actor":"s","kind":"dance"}}'),
        isA<DecodedMalformed>());
  });

  test('frames over 16 KB are refused', () {
    final codec = Codec();
    final big = ErrorPacket('x', 'a' * (17 * 1024));
    expect(() => codec.encode(big), throwsArgumentError);
    expect(Codec.decode('{"v":1,"t":"error","id":"a-1","body":{"code":"x","msg":"${'a' * 17000}"}}'),
        isA<DecodedMalformed>());
  });

  test('integer fields accept whole doubles from JSON', () {
    final d = Codec.decode('{"v":1,"t":"clock","id":"a-1","body":{"t0":12.0}}');
    expect(((d as DecodedPacket).packet as ClockPing).t0, 12);
  });
}
