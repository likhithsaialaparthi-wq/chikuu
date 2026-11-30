// The parent's friend settings (LIBRARY-API.md section 11): merge, name
// rules, the phone-voice mapping, the edit screen and the TV friends packet.
// Friend names come from the registry, never typed here.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/library/friend_settings.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/link/tv_finder.dart';
import 'package:chikuu_phone/parent/friend_settings_screen.dart';
import 'package:chikuu_phone/parent/parent_pages.dart';
import 'package:chikuu_phone/speech/voice_out.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The bundled core pack (assets/library/core.json): it must carry `voices`.
final String _bundledCore = File('assets/library/core.json').readAsStringSync();

class _Store extends LibraryStore {
  _Store() : super(null, () async => _bundledCore);
  @override
  Future<List<TopicTags>> topics() async => const [];
}

class _NoFinder implements TvFinder {
  @override
  Stream<List<FoundTv>> scan() => const Stream.empty();
}

const _lib = FriendRegistry([
  Friend(
    id: 'a',
    gender: 'm',
    names: {'en': 'Ant', 'te': 'ఆంట్', 'hi': 'आंट'},
    voice: FriendVoice(speakers: {'te': 'x_te', 'hi': 'x_hi'}, pitch: 0.1, pace: 1.2, loudness: 1.3),
  ),
  Friend(id: 'b', gender: 'f', names: {'en': 'Bee'}),
]);

/// Scrolls the screen's list until [f] is built and on screen.
Future<void> _scrollTo(WidgetTester t, Finder f) async {
  await t.scrollUntilVisible(f, 300, scrollable: find.byType(Scrollable).first);
  await t.ensureVisible(f); // fully on screen, not just built at the edge
  await t.pumpAndSettle();
}

Future<void> _until(bool Function() ok, {Duration limit = const Duration(seconds: 15)}) async {
  final end = DateTime.now().add(limit);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final spoken = <MethodCall>[];
  setUp(() {
    spoken.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (c) async {
      spoken.add(c);
      return 1;
    });
  });

  group('merge', () {
    test('an English rename shows in every language unless that language is typed', () {
      final r = const FriendOverrides({
        'a': FriendOverride(names: {'en': 'Chintu', 'te': 'చింటూ'})
      }).applyTo(_lib);
      final a = r.byId('a')!;
      expect([a.name('en'), a.name('te'), a.name('hi'), a.name('kn')], ['Chintu', 'చింటూ', 'Chintu', 'Chintu']);
      expect(r.render('{a} and {b}', 'hi'), 'Chintu and Bee');
    });

    test('no override, or an override without names, keeps the library names', () {
      final r = const FriendOverrides({'a': FriendOverride(pace: 0.9)}).applyTo(_lib);
      expect(r.byId('a')!.names, _lib.byId('a')!.names);
      expect(FriendOverrides.none.applyTo(_lib), same(_lib));
    });

    test('voice merges field by field; speakers per language', () {
      final v = const FriendOverrides({
        'a': FriendOverride(speakers: {'te': 'y_te', 'kn': 'y_kn'}, pace: 0.9)
      }).applyTo(_lib).byId('a')!.voice;
      expect(v.speakers, {'te': 'y_te', 'hi': 'x_hi', 'kn': 'y_kn'});
      expect((v.pitch, v.pace, v.loudness), (0.1, 0.9, 1.3));
    });

    test('an id not in the core pack is ignored', () {
      final r = const FriendOverrides({
        'zzz': FriendOverride(names: {'en': 'Ghost'})
      }).applyTo(_lib);
      expect(r.friends.map((f) => f.id), ['a', 'b']);
      expect(r.render('{zzz} {a}', 'en'), '{zzz} Ant');
    });

    test('stored json round-trips, clamps voice values and drops blank names; Reset removes a friend', () {
      final o = FriendOverrides.decode(
          '{"a":{"names":{"en":" Chintu ","te":""},"voice":{"speakers":{"te":"y_te"},"pitch":9,"pace":0.1,"loudness":1}},'
          '"b":"junk"}');
      expect(o['a']!.names, {'en': 'Chintu'});
      expect((o['a']!.pitch, o['a']!.pace, o['a']!.loudness), (0.5, 0.5, 1.0));
      expect(o['b'], isNull);
      final again = FriendOverrides.decode(o.encode());
      expect(again['a']!.toJson(), o['a']!.toJson());
      final reset = again.withFriend('a', null);
      expect(reset.byId, isEmpty);
      expect(reset.applyTo(_lib).byId('a')!.name('te'), 'ఆంట్');
      expect(FriendOverrides.decode('not json').byId, isEmpty);
    });
  });

  test('names: English 1-20 letters (spaces allowed), other languages optional', () {
    expect(friendNameProblem('Chintu'), isNull);
    expect(friendNameProblem('Little Chintu'), isNull);
    expect(friendNameProblem('Abcdefghijklmnopqrst'), isNull); // 20
    expect(friendNameProblem('Abcdefghijklmnopqrstu'), isNotNull); // 21
    expect(friendNameProblem(''), isNotNull);
    expect(friendNameProblem('   '), isNotNull);
    expect(friendNameProblem('R2D2'), isNotNull);
    expect(friendNameProblem('Chintu!'), isNotNull);
    expect(friendNameProblem('', required: false), isNull);
    expect(friendNameProblem('చింటూ', required: false), isNull);
    expect(friendNameProblem('चिंटू', required: false), isNull);
  });

  test('pitch and pace map onto the phone voice around the app\'s base voice', () {
    PhoneVoice of(double pitch, double pace) => PhoneVoice.of(FriendVoice(pitch: pitch, pace: pace));
    expect((of(0, 1).pitch, of(0, 1).rate), (PhoneVoice.basePitch, PhoneVoice.baseRate));
    expect(of(0.5, 2).pitch, closeTo(1.75, 1e-9));
    expect(of(-0.5, 0.5).pitch, closeTo(0.75, 1e-9));
    expect(of(0, 2).rate, closeTo(0.84, 1e-9));
    expect(of(0, 0.5).rate, closeTo(0.21, 1e-9));
  });

  test('the bundled core pack carries voices and each friend\'s voice', () async {
    final c = await Content.load(_Store());
    expect(c.voices.speakers.keys, containsAll(['te', 'hi', 'kn']));
    expect(c.voices.speakers['te']!.where((s) => s.suggested), isNotEmpty);
    expect(c.voices.sample['te'], contains('{name}'));
    for (final f in c.registry.friends) {
      expect(f.voice.speakers, isNotEmpty, reason: f.id);
    }
  });

  testWidgets('renaming on the edit screen updates every rendered name and is saved', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    final app = (await t.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      return AppController(await Prefs.open(), await Content.load(_Store()));
    }))!;
    final lead = app.content.registry.lead!;
    final old = lead.name('en');
    await t.pumpWidget(MaterialApp(theme: parentTheme(), home: FriendSettingsListScreen(app: app)));
    await t.tap(find.byKey(Key('friend-${lead.id}')));
    await t.pumpAndSettle();
    final gender = lead.gender == 'f' ? 'girl' : 'boy';
    expect(find.text('$old is a $gender in the stories; the new name will be talked about as a $gender.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('friend-name-en')), 'Chin2');
    await t.pump();
    expect(find.text('Use letters and spaces only.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('friend-name-en')), 'Chintu');
    await t.pump();
    await _scrollTo(t, find.byKey(const Key('friend-save')));
    await t.tap(find.byKey(const Key('friend-save')));
    await t.pumpAndSettle();

    expect(app.content.render('{${lead.id}} plays.', 'en'), 'Chintu plays.');
    expect(app.content.render('{${lead.id}}', 'te'), 'Chintu', reason: 'empty Telugu name shows the English one');
    expect(app.renderText('{${lead.id}}'), 'Chintu');
    expect(FriendOverrides.decode(app.prefs.friendOverrides)[lead.id]!.names, {'en': 'Chintu'});

    // the friends list behind it re-rendered with the new name
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Chintu'), findsOneWidget);
    expect(find.text(old), findsNothing);
    await t.pumpWidget(MaterialApp(theme: parentTheme(), home: FriendsListScreen(app: app)));
    expect(find.text('Chintu'), findsOneWidget);

    // Play sample speaks the sample with the friend's mapped pitch
    await t.pumpWidget(MaterialApp(theme: parentTheme(), home: FriendEditScreen(app: app, friendId: lead.id)));
    t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).removeCurrentSnackBar(); // "Saved" from before
    await t.pumpAndSettle();
    spoken.clear();
    await _scrollTo(t, find.byKey(const Key('friend-sample-te')));
    await t.tap(find.byKey(const Key('friend-sample-te')));
    await t.pump();
    final said = spoken.where((c) => c.method == 'speak').single.arguments as String;
    expect(said, app.content.voices.sampleFor('te', 'Chintu'));
    expect(spoken.where((c) => c.method == 'setPitch').last.arguments, PhoneVoice.of(lead.voice).pitch);

    // Reset brings the library name back
    await _scrollTo(t, find.byKey(const Key('friend-reset')));
    await t.tap(find.byKey(const Key('friend-reset')));
    await t.pumpAndSettle();
    expect(app.content.render('{${lead.id}}', 'en'), old);
    expect(FriendOverrides.decode(app.prefs.friendOverrides).byId, isEmpty);
  });

  test('a linked TV gets the friends packet again with the new name', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final friendsPackets = <Friends>[];
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      final codec = Codec();
      ws.listen((f) {
        final d = Codec.decode(f as String);
        if (d is! DecodedPacket) return;
        final p = d.packet;
        if (p is Hello) ws.add(codec.encode(const Welcome(tvId: 'tv-1', tvName: 'Test TV', bootId: 'boot-1')));
        if (p is Friends) friendsPackets.add(p);
      });
    });
    SharedPreferences.setMockInitialValues({'tv_host': '127.0.0.1', 'tv_port': server.port, 'tv_token': 'tok'});
    final app = AppController(await Prefs.open(), await Content.load(_Store()), finder: _NoFinder());
    await _until(() => friendsPackets.isNotEmpty);
    final lead = app.content.registry.lead!;
    expect(friendsPackets.last.registry.byId(lead.id)!.name('en'), lead.name('en'));

    await app.setFriendOverride(lead.id, const FriendOverride(names: {'en': 'Chintu'}));
    await _until(() => friendsPackets.length >= 2);
    final sent = friendsPackets.last.registry.byId(lead.id)!;
    expect([sent.name('en'), sent.name('te')], ['Chintu', 'Chintu']);

    app.link.disconnect();
    await server.close(force: true);
  });
}
