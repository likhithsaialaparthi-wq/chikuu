// The web TV's relay carrier over a fake relay socket: the relay's code shows
// on the pairing screen, a phone joins, hello without a token -> pair.required
// -> a wrong code fails -> the relay code pairs -> welcome; lesson packets
// drive the stage; arrow keys + Enter pick a choice (TV remotes on the web);
// a dropped relay reconnects with backoff.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/main.dart';
import 'package:chikuu_tv/relay_link.dart';
import 'package:chikuu_tv/relay_socket.dart';
import 'package:chikuu_tv/stage/friend_3d_view.dart';
import 'package:chikuu_tv/stage/friend_registry_renderer.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:flutter/material.dart' hide Card;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeRelaySocket implements RelaySocket {
  final Uri uri;
  final _in = StreamController<String>();
  final sent = <String>[];
  bool closed = false;
  FakeRelaySocket(this.uri);

  @override
  Stream<String> get messages => _in.stream;
  @override
  void send(String frame) => sent.add(frame);
  @override
  void close() {
    closed = true;
    if (!_in.isClosed) _in.close();
  }

  /// The relay says something to the TV.
  void control(RelayControl c) => _in.add(encodeRelayControl(c));

  /// The phone (behind the relay) sends a packet.
  final _phone = Codec();
  void fromPhone(Packet p) => _in.add(_phone.encode(p));

  /// Packets the TV sent to the phone, beats left out.
  List<Packet> get packets => [
        for (final f in sent)
          if (Codec.decode(f) case DecodedPacket(:final packet) when packet is! Beat) packet
      ];

  /// The relay drops the TV.
  void drop() => _in.close();
}

class FakeRelay {
  final sockets = <FakeRelaySocket>[];
  RelaySocket open(Uri uri) {
    final s = FakeRelaySocket(uri);
    sockets.add(s);
    return s;
  }
}

void main() {
  setUp(() => Friend3dView.debugBuilder = (_, id) => Text('3d:$id'));
  tearDown(() => Friend3dView.debugBuilder = null);

  testWidgets('relay code on the pairing screen, pairing with it, lesson packets, arrow + Enter picks a choice',
      (t) async {
    await t.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => t.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final stage = StageModel();
    final relay = FakeRelay();
    final link = RelayLink(stage, prefs, relayUrl: 'wss://relay.test/relay', connect: relay.open);
    await link.start();
    expect(relay.sockets.single.uri.toString(), 'wss://relay.test/relay?role=tv&id=${link.tvId}');
    final s = relay.sockets.single;

    await t.pumpWidget(ChikuuTv(link: link, stage: stage, words: const {}, friend: const FriendRegistryRenderer()));
    await t.pump(const Duration(seconds: 4)); // start animation
    expect(find.byKey(const Key('relay-connecting')), findsOneWidget);
    expect(find.byKey(const Key('code-digits')), findsNothing);

    s.control(const RelayCode('4821'));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('relay-connecting')), findsNothing);
    expect(find.byKey(const Key('relay-help')), findsOneWidget);
    expect(find.text('On the phone, open Chikuu → Start TV Session → Use a TV code, and type:'), findsOneWidget);
    expect(find.text(link.tvName), findsOneWidget);
    final digits = t.widgetList<Text>(find.descendant(of: find.byKey(const Key('code-digits')), matching: find.byType(Text)));
    expect([for (final d in digits) d.data], ['4', '8', '2', '1']);

    // a phone joins with the code; no token yet
    s.control(const RelayPhoneJoined());
    s.fromPhone(const Hello(phoneId: 'p1'));
    await t.pump();
    expect(s.packets.last, isA<PairRequired>());

    s.fromPhone(const Pair('1111'));
    await t.pump();
    expect((s.packets.last as PairFail).triesLeft, 4);
    expect(link.hasPhone, isFalse);

    s.fromPhone(const Pair('4821')); // the relay code is the pairing code
    await t.pump();
    final ok = s.packets[s.packets.length - 2] as PairOk;
    expect(s.packets.last, isA<Welcome>());
    expect(prefs.getStringList('tokens'), [ok.token]);
    expect(link.hasPhone, isTrue);

    // lesson packets drive the stage
    s.fromPhone(const Scene(SceneName.tvRoom));
    s.fromPhone(const Card(show: 'elephant'));
    await t.pump(kSplashDuration + const Duration(milliseconds: 100)); // start animation again (a phone connected); OK is ignored until it has played
    expect(stage.scene, SceneName.tvRoom);
    expect(stage.cardShow, 'elephant');

    s.fromPhone(const Card(show: null, mode: 'two', choices: ['elephant', 'cat']));
    await t.pump(const Duration(milliseconds: 300));
    expect(stage.scene, SceneName.twoChoice);

    // the TV remote: right arrow, then Enter
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(stage.choiceFocus, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect((s.packets.last as Tap).wordId, 'cat');

    // a later connection with the token skips the code
    s.control(const RelayPhoneJoined());
    s.fromPhone(Hello(phoneId: 'p1', token: ok.token));
    await t.pump();
    expect(s.packets.last, isA<Welcome>());

    // the phone leaves
    s.control(const RelayPhoneLeft());
    await t.pump();
    expect(link.hasPhone, isFalse);

    await t.pumpWidget(const SizedBox());
    link.dispose();
  });

  test('the relay drops: no code until it is back, reconnect with backoff, new code', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final relay = FakeRelay();
    final link = RelayLink(StageModel(), prefs, relayUrl: 'wss://relay.test/relay', connect: relay.open);
    await link.start();
    relay.sockets.single.control(const RelayCode('1234'));
    await Future<void>.delayed(Duration.zero);
    expect(link.carrierReady, isTrue);
    expect(link.pairing.code, '1234');

    relay.sockets.single.drop();
    await Future<void>.delayed(Duration.zero);
    expect(link.carrierReady, isFalse);
    expect(relay.sockets, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 1100)); // first retry after 1 s
    expect(relay.sockets, hasLength(2));
    expect(relay.sockets.last.uri.queryParameters, {'role': 'tv', 'id': link.tvId});
    relay.sockets.last.control(const RelayCode('5678'));
    await Future<void>.delayed(Duration.zero);
    expect(link.pairing.code, '5678');
    expect([for (var i = 0; i < 7; i++) RelayLink.backoff(i).inSeconds], [1, 2, 4, 8, 16, 30, 30]);
    link.dispose();
  });

  test('TV remote keys: arrows move focus and Enter/OK press on every platform', () {
    expect(tvShortcuts[const SingleActivator(LogicalKeyboardKey.arrowRight)], isA<DirectionalFocusIntent>());
    expect(tvShortcuts[const SingleActivator(LogicalKeyboardKey.arrowDown)], isA<DirectionalFocusIntent>());
    expect(tvShortcuts[const SingleActivator(LogicalKeyboardKey.enter)], isA<ActivateIntent>());
    expect(tvShortcuts[const SingleActivator(LogicalKeyboardKey.select)], isA<ActivateIntent>());
  });
}
