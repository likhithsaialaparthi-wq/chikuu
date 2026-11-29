// "Use a TV code": the phone joins a web TV (Samsung/LG) through the server
// relay with the code the TV shows. A real local WebSocket server plays the
// relay and the TV behind it (relay protocol v1, chikuu_core relay.dart).
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/config.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/link/tv_finder.dart';
import 'package:chikuu_phone/link/tv_link.dart';
import 'package:chikuu_phone/parent/tv_picker.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

const _code = '4821';
const _tvId = 'webtv-1234abcd';
const _tvName = 'Chikuu Web TV';

/// The relay plus the web TV behind it. The TV's pairing code is the relay code.
class _Relay {
  final HttpServer server;

  /// Query of each phone connection, in order.
  final List<Map<String, String>> joins = [];
  final List<Hello> hellos = [];
  final List<String> pairs = [];

  /// An error reason to answer every join with (null: normal relay).
  String? refuse;
  final Set<String> tokens = {};
  WebSocket? _phone;
  Timer? _beat;

  _Relay(this.server) {
    server.listen((req) async {
      final q = req.uri.queryParameters;
      joins.add(q);
      final ws = await WebSocketTransformer.upgrade(req);
      final known = q['role'] == 'phone' && (q['code'] == _code || q['id'] == _tvId);
      final reason = refuse ?? (known ? null : RelayReason.noTv);
      if (reason != null) {
        ws.add(encodeRelayControl(RelayError(reason)));
        await ws.close(4404);
        return;
      }
      final old = _phone;
      if (old != null) {
        old.add(encodeRelayControl(const RelayReplaced()));
        unawaited(old.close(4409));
      }
      _phone = ws;
      final codec = Codec();
      void send(Packet p) => ws.add(codec.encode(p));
      ws.add(encodeRelayControl(const RelayJoined(id: _tvId, code: _code)));
      _beat?.cancel();
      _beat = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (identical(ws, _phone)) send(const Beat());
      });
      void welcome() => send(const Welcome(tvId: _tvId, tvName: _tvName, bootId: 'boot-1'));
      ws.listen((f) {
        final d = Codec.decode(f as String);
        if (d is! DecodedPacket) return;
        switch (d.packet) {
          case Hello h:
            hellos.add(h);
            if (tokens.contains(h.token)) {
              welcome();
            } else {
              send(const PairRequired());
            }
          case Pair p:
            pairs.add(p.code);
            if (p.code == _code) {
              tokens.add('tok-1');
              send(const PairOk('tok-1'));
              welcome();
            } else {
              send(const PairFail(triesLeft: 2, cooldownSec: 0));
            }
          case PacksNeed p:
            send(PacksReady(p.packs));
          default:
            break;
        }
      });
    });
  }

  static Future<_Relay> start() async => _Relay(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  String get url => 'ws://127.0.0.1:${server.port}/relay';

  /// The TV leaves: the phone gets tv-left and the socket closes.
  Future<void> tvLeaves() async {
    final ws = _phone!;
    _phone = null;
    ws.add(encodeRelayControl(const RelayTvLeft()));
    await ws.close(1000);
  }

  /// Another phone takes the TV over.
  Future<WebSocket> otherPhoneJoins() => WebSocket.connect('$url?role=phone&code=$_code');

  Future<void> stop() async {
    _beat?.cancel();
    await server.close(force: true);
  }
}

class _NoFinder implements TvFinder {
  @override
  Stream<List<FoundTv>> scan() => const Stream.empty();
}

Future<void> _until(bool Function() ok, {Duration limit = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(limit);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<Prefs> _prefs([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return Prefs.open();
}

/// Records the code; the relay answers as the test says.
class _FakeLink extends TvLink {
  final List<String> codes = [];
  _FakeLink(super.prefs, {super.finder});
  @override
  Future<void> connectByCode(String code) async {
    codes.add(code);
    status = LinkStatus.off;
    error = 'No TV with that code. Check the code on the TV.';
    notifyListeners();
  }
}

class _FakeFinder implements TvFinder {
  final List<List<FoundTv>> answers;
  _FakeFinder(this.answers);
  @override
  Stream<List<FoundTv>> scan() => Stream.fromIterable(answers);
}

class _Store extends LibraryStore {
  _Store(String core) : super(null, () async => core);
  @override
  Future<List<TopicTags>> topics() async => const [];
}

Future<_FakeLink> _pumpPicker(WidgetTester t, TvFinder finder) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = (await t.runAsync(Prefs.open))!;
  final link = _FakeLink(prefs, finder: finder);
  await t.pumpWidget(MaterialApp(
    theme: parentTheme(),
    home: Scaffold(body: SingleChildScrollView(child: TvPicker(link: link))),
  ));
  await t.pumpAndSettle();
  return link;
}

Future<void> _typeCode(WidgetTester t, String code) async {
  for (final d in code.split('')) {
    await t.tap(find.descendant(of: find.byType(InkWell), matching: find.text(d)).last);
    await t.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
  });

  test('code entry joins by code, pairs with the same code by itself and saves the relay TV', () async {
    final relay = await _Relay.start();
    final prefs = await _prefs();
    final link = TvLink(prefs, finder: _NoFinder(), relayUrl: relay.url);
    final linked = <bool>[];
    link.onLinked = linked.add;
    await link.connectByCode(_code);
    await _until(() => link.isReady);

    expect(relay.joins.single, {'role': 'phone', 'code': _code});
    expect(relay.hellos.single.token, isNull, reason: 'a new TV: no token');
    expect(relay.pairs, [_code], reason: 'the typed code pairs: no second typing');
    expect(prefs.tvToken, 'tok-1');
    expect(prefs.tvId, _tvId);
    expect(prefs.tvRelay, isTrue);
    expect(prefs.tvHost, isNull, reason: 'a relay TV has no address');
    expect(link.viaRelay, isTrue);
    expect(link.tvName, _tvName);
    expect(prefs.tvName, _tvName);
    expect(linked, [true]);
    link.disconnect();
    await relay.stop();
  });

  test('after a drop it reconnects by the TV id with the saved token (no pair)', () async {
    final relay = await _Relay.start();
    final prefs = await _prefs();
    final link = TvLink(prefs, finder: _NoFinder(), relayUrl: relay.url);
    await link.connectByCode(_code);
    await _until(() => link.isReady);

    await relay.tvLeaves();
    await _until(() => !link.isReady);
    await _until(() => relay.joins.length == 2 && link.isReady);
    expect(relay.joins[1], {'role': 'phone', 'id': _tvId});
    expect(relay.hellos[1].token, 'tok-1');
    expect(relay.pairs, [_code], reason: 'no new pairing');
    link.disconnect();
    await relay.stop();
  });

  test('app restart: the controller resumes a saved relay TV by id with its token', () async {
    final relay = await _Relay.start();
    relay.tokens.add('tok-1');
    final prefs = await _prefs({'tv_id': _tvId, 'tv_relay': true, 'tv_token': 'tok-1', 'tv_name': _tvName});
    final app = AppController(prefs, await Content.load(_Store(FakeLibrary().coreBody)),
        finder: _NoFinder(), relayUrl: relay.url);
    await _until(() => app.link.isReady);
    expect(relay.joins.single, {'role': 'phone', 'id': _tvId});
    expect(relay.hellos.single.token, 'tok-1');
    expect(relay.pairs, isEmpty);
    expect(app.link.viaRelay, isTrue);

    await app.link.forget();
    expect(prefs.tvRelay, isFalse, reason: 'Forget clears the relay TV');
    expect(prefs.tvId, isNull);
    expect(prefs.tvToken, isNull);
    expect(app.link.viaRelay, isFalse);
    await relay.stop();
  });

  test('a code with no TV says so and is not retried', () async {
    final relay = await _Relay.start();
    final prefs = await _prefs();
    final link = TvLink(prefs, finder: _NoFinder(), relayUrl: relay.url);
    await link.connectByCode('9999');
    await _until(() => link.status == LinkStatus.off);
    expect(link.error, 'No TV with that code. Check the code on the TV.');
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    expect(relay.joins, hasLength(1), reason: 'no retry loop on a typed code');
    expect(link.status, LinkStatus.off);
    expect(prefs.tvRelay, isFalse);
    await relay.stop();
  });

  test('slow-down says to wait and is not retried', () async {
    final relay = await _Relay.start()..refuse = RelayReason.slowDown;
    final link = TvLink(await _prefs(), finder: _NoFinder(), relayUrl: relay.url);
    await link.connectByCode(_code);
    await _until(() => link.status == LinkStatus.off);
    expect(link.error, 'Too many tries. Wait a few minutes.');
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(relay.joins, hasLength(1));
    await relay.stop();
  });

  test('replaced by another phone: the link stops and says so', () async {
    final relay = await _Relay.start();
    final link = TvLink(await _prefs(), finder: _NoFinder(), relayUrl: relay.url);
    final linked = <bool>[];
    link.onLinked = linked.add;
    await link.connectByCode(_code);
    await _until(() => link.isReady);
    final other = await relay.otherPhoneJoins();
    await _until(() => link.status == LinkStatus.off);
    expect(link.error, 'Another phone is now connected to this TV.');
    expect(linked, [true, false]);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(relay.joins, hasLength(2), reason: 'this phone does not dial again');
    await other.close();
    await relay.stop();
  });

  testWidgets('no TV on the Wi-Fi: "Use a TV code" is the main button; the typed code joins', (t) async {
    t.view.physicalSize = const Size(1080, 2600);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    final link = await _pumpPicker(t, _FakeFinder([]));
    final button = find.byKey(const Key('tv-use-code'));
    expect(button, findsOneWidget);
    expect(t.widget(button), isA<FilledButton>(), reason: 'the main path when the scan finds nothing');
    expect(find.text('Samsung, LG or any TV showing a code'), findsOneWidget);
    expect(find.byKey(const Key('tv-code-entry')), findsNothing);

    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('tv-code-entry')), findsOneWidget);
    await _typeCode(t, _code);
    expect(link.codes, [_code]);
    await t.pump(const Duration(seconds: 1)); // the typed digits clear after 600 ms
    expect(find.text('No TV with that code. Check the code on the TV.'), findsOneWidget);
    expect(find.byKey(const Key('tv-code-entry')), findsOneWidget, reason: 'the parent can type again');
  });

  testWidgets('TVs found on the Wi-Fi: "Use a TV code" is a second option under the list', (t) async {
    const a = FoundTv(id: 'aaaa1111', name: 'Chikuu TV-1111', host: '192.168.1.20', port: 47800);
    const b = FoundTv(id: 'bbbb2222', name: 'Chikuu TV-2222', host: '192.168.1.21', port: 47800);
    await _pumpPicker(t, _FakeFinder([
      [a, b]
    ]));
    expect(find.text('Chikuu TV-1111'), findsOneWidget);
    final option = find.byKey(const Key('tv-use-code'));
    expect(option, findsOneWidget);
    expect(t.widget(option), isNot(isA<FilledButton>()));
    expect(t.getTopLeft(option).dy, greaterThan(t.getTopLeft(find.text('Chikuu TV-2222')).dy));
  });

  test('relay URL: RELAY_URL, else the library host (https->wss, http->ws), else the default', () {
    expect(AppConfig.relayUrlFor(relay: 'wss://x.example/relay', library: 'https://a.example/library/'),
        'wss://x.example/relay');
    expect(AppConfig.relayUrlFor(library: 'https://chikuu.nohumans.in/library/'), 'wss://chikuu.nohumans.in/relay');
    expect(AppConfig.relayUrlFor(library: 'http://192.168.1.35:8787/library/'), 'ws://192.168.1.35:8787/relay');
    expect(AppConfig.relayUrlFor(), defaultRelayUrl);
    expect(AppConfig.relayUrlFor(library: 'not a url'), defaultRelayUrl);
    expect(AppConfig.relayUrl, defaultRelayUrl, reason: "no dart-defines in tests");
  });
}
