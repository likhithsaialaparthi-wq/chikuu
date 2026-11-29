// Finding the TV on the Wi-Fi instead of typing its address: the picker
// lists found TVs (auto-selects a single one, then asks for the code), helps
// when none answer, and the link re-finds a saved TV by id when its port
// changes, keeping the token so no code is asked again.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/link/tv_finder.dart';
import 'package:chikuu_phone/link/tv_link.dart';
import 'package:chikuu_phone/parent/pairing_screen.dart';
import 'package:chikuu_phone/parent/parent_pages.dart';
import 'package:chikuu_phone/parent/tv_picker.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

/// Answers every scan with [answers] (each a snapshot of TVs found so far).
class _FakeFinder implements TvFinder {
  final List<List<FoundTv>> answers;
  final StreamController<List<FoundTv>>? open; // a scan that never ends
  int scans = 0;
  _FakeFinder(this.answers, {this.open});
  @override
  Stream<List<FoundTv>> scan() {
    scans++;
    return open?.stream ?? Stream.fromIterable(answers);
  }
}

/// A link that records the chosen TV; the TV "asks for its code" at once.
class _FakeLink extends TvLink {
  final List<FoundTv> chosen = [];
  _FakeLink(super.prefs, {super.finder});
  @override
  Future<void> connectTo(FoundTv tv) async {
    chosen.add(tv);
    tvId = tv.id;
    tvName = tv.name;
    status = LinkStatus.needsCode;
    notifyListeners();
  }
}

const _tvA = FoundTv(id: 'aaaa1111', name: 'Chikuu TV-1111', host: '192.168.1.20', port: 47800);
const _tvB = FoundTv(id: 'bbbb2222', name: 'Chikuu TV-2222', host: '192.168.1.21', port: 51515);

Future<_FakeLink> _pumpPicker(WidgetTester t, _FakeFinder finder) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = (await t.runAsync(Prefs.open))!;
  final link = _FakeLink(prefs, finder: finder);
  await t.pumpWidget(MaterialApp(
    theme: parentTheme(),
    home: Scaffold(body: SingleChildScrollView(child: TvPicker(link: link))),
  ));
  await t.pump();
  return link;
}

/// A fake TV link endpoint that records each hello.
class _Tv {
  final HttpServer server;
  final List<Hello> hellos = [];
  _Tv(this.server) {
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      ws.listen((f) {
        final d = Codec.decode(f as String);
        if (d is DecodedPacket && d.packet is Hello) hellos.add(d.packet as Hello);
      });
    });
  }
  static Future<_Tv> start() async => _Tv(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  int get port => server.port;
  FoundTv found(String id) => FoundTv(id: id, name: 'Chikuu TV-$id', host: '127.0.0.1', port: port);
}

Future<void> _until(bool Function() ok, {Duration limit = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(limit);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

class _Store extends LibraryStore {
  _Store(String core) : super(null, () async => core);
  @override
  Future<List<TopicTags>> topics() async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
  });

  testWidgets('one TV found: it is chosen by itself and the code step shows', (t) async {
    final link = await _pumpPicker(t, _FakeFinder([
      [_tvA]
    ]));
    await t.pumpAndSettle();
    expect(link.chosen, [_tvA]);
    expect(find.text('Chikuu TV-1111'), findsOneWidget);
    expect(find.text('Enter 4-Digit TV Code'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'no address to type');
  });

  testWidgets('two TVs found: both are listed and the tapped one is chosen', (t) async {
    final link = await _pumpPicker(t, _FakeFinder([
      [_tvA],
      [_tvA, _tvB]
    ]));
    await t.pumpAndSettle();
    expect(find.text('Chikuu TV-1111'), findsOneWidget);
    expect(find.text('Chikuu TV-2222'), findsOneWidget);
    expect(link.chosen, isEmpty, reason: 'two TVs: the parent chooses');
    expect(find.text('Enter 4-Digit TV Code'), findsNothing);
    await t.tap(find.byKey(const Key('tv-bbbb2222')));
    await t.pumpAndSettle();
    expect(link.chosen, [_tvB]);
    expect(find.text('Enter 4-Digit TV Code'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('no TV found: help line and Search again scans again', (t) async {
    final finder = _FakeFinder([]);
    await _pumpPicker(t, finder);
    await t.pumpAndSettle();
    expect(find.textContaining('Make sure the TV app is open and both are on the same Wi-Fi'), findsOneWidget);
    expect(finder.scans, 1);
    await t.tap(find.byKey(const Key('tv-search-again')));
    await t.pumpAndSettle();
    expect(finder.scans, 2);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('while scanning it says it is looking', (t) async {
    final open = StreamController<List<FoundTv>>();
    await _pumpPicker(t, _FakeFinder([], open: open));
    expect(find.text('Looking for your TV…'), findsOneWidget);
    expect(find.byKey(const Key('tv-none-help')), findsNothing);
    open.add([_tvB]);
    await t.pump();
    expect(find.text('Chikuu TV-2222'), findsOneWidget);
    await open.close();
    await t.pump();
    expect(find.text('Looking for your TV…'), findsNothing);
  });

  testWidgets('Start TV Session and Devices > TVs have no address field', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'tv_name': 'Chikuu TV-1111'}); // no saved address: no socket opens
    final app = (await t.runAsync(() async =>
        AppController(await Prefs.open(), await Content.load(_Store(FakeLibrary().coreBody)), finder: _FakeFinder([
          [_tvA, _tvB]
        ]))))!;
    await t.pumpWidget(MaterialApp(
        theme: parentTheme(), home: PairingScreen(app: app, view: const SessionView(state: SState.connecting))));
    await t.pumpAndSettle();
    expect(find.text('Chikuu TV-2222'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('IP'), findsNothing);

    await t.pumpWidget(MaterialApp(theme: parentTheme(), home: TvScreen(app: app)));
    await t.pumpAndSettle();
    expect(find.text('Chikuu TV-1111'), findsWidgets, reason: 'the paired TV by name');
    expect(find.textContaining('192.168'), findsNothing, reason: 'no IP address shown');
    expect(find.byType(TextField), findsNothing);
  });

  test('reconnect: the saved TV id finds the TV on its new port; the saved token is sent', () async {
    final first = await _Tv.start();
    SharedPreferences.setMockInitialValues({});
    final prefs = await Prefs.open();
    final link = TvLink(prefs, finder: _FakeFinder([]));
    await link.connectTo(first.found('tv-b'));
    await _until(() => first.hellos.isNotEmpty);
    expect(prefs.tvId, 'tv-b');
    await prefs.setTvToken('tok-b'); // as after pair.ok
    link.disconnect();
    await first.server.close(force: true); // the TV restarts on another port

    final other = await _Tv.start();
    final moved = await _Tv.start();
    final finder = _FakeFinder([
      [other.found('tv-a')],
      [other.found('tv-a'), moved.found('tv-b')],
    ]);
    final again = TvLink(prefs, finder: finder); // app start
    await again.resume();
    await _until(() => moved.hellos.isNotEmpty);
    expect(finder.scans, greaterThanOrEqualTo(1));
    expect(moved.hellos.first.token, 'tok-b', reason: 'no new code needed');
    expect(other.hellos, isEmpty, reason: 'a different TV id is never used');
    expect(prefs.tvPort, moved.port);
    again.disconnect();
    await other.server.close(force: true);
    await moved.server.close(force: true);
  });

  test('the UDP finder collects answers over real sockets, one per TV id', () async {
    final tv = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    tv.listen((e) {
      final d = e == RawSocketEvent.read ? tv.receive() : null;
      if (d == null || !isFind(d.data)) return;
      tv.send(encodeTvAnnounce(const TvAnnounce(id: 'tv-x', name: 'Chikuu TV-x', port: 50001)), d.address, d.port);
      tv.send('junk'.codeUnits, d.address, d.port);
    });
    final finder = UdpTvFinder(
      port: tv.port,
      duration: const Duration(milliseconds: 1500),
      interval: const Duration(milliseconds: 300),
      targets: () async => [InternetAddress.loopbackIPv4],
    );
    final seen = await finder.scan().toList();
    tv.close();
    expect(seen, isNotEmpty);
    expect(seen.last, [const FoundTv(id: 'tv-x', name: 'Chikuu TV-x', host: '127.0.0.1', port: 50001)]);
  });
}
