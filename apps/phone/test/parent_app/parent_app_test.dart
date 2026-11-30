// The parent side from the wireframes: Login, PIN, Home and the 5 tabs.
import 'dart:io';

import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/parent/parent_areas.dart';
import 'package:chikuu_phone/parent/parent_entry.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

/// Bundled core from the fixtures, plus [list] as the stored topics (no DB).
class _Store extends LibraryStore {
  final List<TopicTags> list;
  _Store(String core, this.list) : super(null, () async => core);
  @override
  Future<List<TopicTags>> topics() async => list;
}

late String _core;

Future<AppController> _makeApp({Map<String, String> profiles = const {}, List<TopicTags> topics = const []}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await Prefs.open();
  for (final e in profiles.entries) {
    await prefs.saveParentProfile(e.key, e.value);
  }
  return AppController(prefs, await Content.load(_Store(_core, topics)));
}

Future<AppController> _pump(WidgetTester t,
    {Map<String, String> profiles = const {}, List<TopicTags> topics = const [], String? unlocked}) async {
  t.view.physicalSize = const Size(1080, 2400);
  // 540 x 1200: the test font draws every letter 1 em wide, so long button labels need room.
  t.view.devicePixelRatio = 2.0;
  addTearDown(t.view.reset);
  final app = (await t.runAsync(() => _makeApp(profiles: profiles, topics: topics)))!;
  await t.pumpWidget(MaterialApp(
    theme: parentTheme(),
    home: ParentEntry(app: app, session: ParentSession()..unlocked = unlocked),
  ));
  await t.pumpAndSettle();
  return app;
}

Future<void> _pin(WidgetTester t, String pin) async {
  for (final d in pin.split('')) {
    await t.tap(find.byKey(Key('pin-key-$d')));
    await t.pump();
  }
  await t.pumpAndSettle();
}

Future<void> _back(WidgetTester t) async {
  await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
  await t.pumpAndSettle();
}

const _tabLabels = ['Plan', 'Report', 'Models', 'Devices', 'Settings'];

void _expectHome(String name) {
  expect(find.textContaining(RegExp('^Good (morning|afternoon|evening), $name!\$')), findsOneWidget);
  for (final l in _tabLabels) {
    expect(find.text(l), findsOneWidget, reason: 'tab label $l');
  }
}

Future<void> _tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.pumpAndSettle();
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

int _grownUpAnswer(WidgetTester t) {
  final q = t.widget<Text>(find.textContaining('What is')).data!;
  final m = RegExp(r'What is (\d+) \+ (\d+)\?').firstMatch(q)!;
  return int.parse(m[1]!) + int.parse(m[2]!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => _core = FakeLibrary().coreBody);
  setUp(() {
    // VoiceOut builds a FlutterTts; answer its channel so no platform is needed.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
  });

  testWidgets('first Parent tap creates a PIN; then the PIN is asked and checked', (t) async {
    final app = await _pump(t);
    expect(find.text('Parent'), findsOneWidget);
    expect(find.text('Kid'), findsOneWidget);

    await t.tap(find.byKey(const Key('login-parent')));
    await t.pumpAndSettle();
    expect(find.text('Set up the parent space'), findsOneWidget);
    await t.enterText(find.byKey(const Key('parent-name')), 'Asha');
    await t.pump();
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Choose a 4-digit PIN'), findsOneWidget);
    await _pin(t, '1234');
    expect(find.text('Enter the PIN again'), findsOneWidget);
    await _pin(t, '1234');
    _expectHome('Asha');
    expect(app.prefs.parentProfiles.single.name, 'Asha');
    expect(app.prefs.parentProfiles.single.pinHash, isNot(contains('1234')));

    // back from a tab goes Home; back from Home goes to Login
    await t.tap(find.byKey(const Key('tab-plan')));
    await t.pumpAndSettle();
    await _back(t);
    _expectHome('Asha');
    await _back(t);
    expect(find.byKey(const Key('login-kid')), findsOneWidget);

    // re-entry asks for the PIN
    await t.tap(find.byKey(const Key('login-parent')));
    await t.pumpAndSettle();
    expect(find.text('Welcome'), findsOneWidget);
    expect(find.text('Asha'), findsOneWidget);
    await _pin(t, '9999');
    expect(find.text('Try again'), findsOneWidget);
    expect(find.textContaining('Good '), findsNothing);
    expect(find.byKey(const Key('pin-dot-0-off')), findsOneWidget); // cleared
    await _pin(t, '1234');
    _expectHome('Asha');
  });

  testWidgets('two PINs that differ are not saved', (t) async {
    final app = await _pump(t);
    await t.tap(find.byKey(const Key('login-parent')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('parent-name')), 'Asha');
    await t.pump();
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    await _pin(t, '1234');
    await _pin(t, '4321');
    expect(find.text('Choose a 4-digit PIN'), findsOneWidget);
    expect(find.textContaining('did not match'), findsOneWidget);
    expect(app.prefs.parentProfiles, isEmpty);
  });

  testWidgets('several parents: pick one, then that parent\'s PIN opens', (t) async {
    await _pump(t, profiles: {'Asha': '1234', 'Ravi': '5678'});
    await t.tap(find.byKey(const Key('login-parent')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Asha'), findsOneWidget);
    await t.tap(find.widgetWithText(ChoiceChip, 'Asha'));
    await t.pumpAndSettle();
    await _pin(t, '5678'); // Ravi's PIN does not open Asha
    expect(find.text('Try again'), findsOneWidget);
    await _pin(t, '1234');
    _expectHome('Asha');
  });

  testWidgets('forgot pin: a wrong answer stays, the right one sets a new PIN', (t) async {
    final app = await _pump(t, profiles: {'Ravi': '1111'});
    await t.tap(find.byKey(const Key('login-parent')));
    await t.pumpAndSettle();
    await t.tap(find.text('Forgot pin?'));
    await t.pumpAndSettle();
    expect(find.text('Grown-up check'), findsOneWidget);

    await t.enterText(find.byKey(const Key('grownup-answer')), '${_grownUpAnswer(t) + 1}');
    await t.tap(find.text('Check'));
    await t.pumpAndSettle();
    expect(find.text('Grown-up check'), findsOneWidget);
    expect(find.text('Not quite. Try again.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('grownup-answer')), '${_grownUpAnswer(t)}');
    await t.tap(find.text('Check'));
    await t.pumpAndSettle();
    expect(find.text('Choose a 4-digit PIN'), findsOneWidget);
    await _pin(t, '2222');
    await _pin(t, '2222');
    _expectHome('Ravi');
    expect(app.prefs.checkPin('Ravi', '2222'), isTrue);
    expect(app.prefs.checkPin('Ravi', '1111'), isFalse);
  });

  test('every area tile maps to library areas, and every area belongs to one tile', () {
    expect(kParentAreas.map((a) => a.label),
        ['Thinking', 'Language', 'Stories', 'Maths', 'Games', 'Creativity', 'Culture', 'Habits']);
    for (final a in kParentAreas) {
      expect(a.areaIds, isNotEmpty, reason: a.label);
    }
    final fixtureAreas = {for (final t in trimmedManifest()['topics'] as List) (t as Map)['area'] as String};
    const known = {'thinking', 'language', 'literacy', 'numbers', 'stories', 'body', 'music', 'culture', 'festivals', 'world', 'feelings'};
    for (final id in {...known, ...fixtureAreas}) {
      expect(kParentAreas.where((a) => a.areaIds.contains(id)), hasLength(1), reason: 'area $id');
    }
  });

  const tabs = {
    'tab-plan': ('Plan', ['Thinking', 'Language', 'Stories', 'Maths', 'Games', 'Creativity', 'Culture', 'Habits', 'Auto Plan']),
    'tab-report': (
      'Performance Report',
      ['Thinking', 'Language', 'Stories', 'Maths', 'Games', 'Creativity', 'Culture', 'Habits', 'Overall Report']
    ),
    'tab-models': ('Model Settings', ['Models type', 'Usage', 'Friends', 'Help', 'AI friend voice: off']),
    'tab-devices': ('Devices connected', ['TVs', 'Bluetooth', 'Camera', 'Help', 'Use the TV: on']),
    'tab-settings': (
      'Settings',
      ['General', 'Data', 'Billing', 'Usage', 'Community', 'Report Bug', 'Child controls', 'Content Preference', 'Request New features']
    ),
  };

  testWidgets('each tab shows its title and tiles; the home icon goes back Home', (t) async {
    await _pump(t, profiles: {'Asha': '1234'}, unlocked: 'Asha');
    _expectHome('Asha');
    for (final e in tabs.entries) {
      await t.tap(find.byKey(Key(e.key)));
      await t.pumpAndSettle();
      final (title, tiles) = e.value;
      expect(find.text(title), findsWidgets, reason: title);
      for (final l in tiles) {
        expect(find.text(l), findsOneWidget, reason: '$title: $l');
      }
      await t.tap(find.byKey(const Key('parent-home')));
      await t.pumpAndSettle();
      _expectHome('Asha');
    }
  });

  const comingSoon = {
    'tab-models': ['Usage', 'Help'],
    'tab-devices': ['Bluetooth', 'Camera', 'Help'],
    'tab-settings': ['Billing', 'Usage', 'Community', 'Report Bug', 'Request New features'],
  };

  testWidgets('tiles without a feature open an honest Coming soon page', (t) async {
    await _pump(t, profiles: {'Asha': '1234'}, unlocked: 'Asha');
    for (final e in comingSoon.entries) {
      await t.tap(find.byKey(Key(e.key)));
      await t.pumpAndSettle();
      for (final l in e.value) {
        await _tapText(t, l);
        expect(find.text('Coming soon'), findsOneWidget, reason: l);
        expect(find.widgetWithText(AppBar, l), findsOneWidget);
        await _back(t);
      }
    }
  });

  testWidgets('Plan and Report list only the area\'s topics that pass the parent filter', (t) async {
    TopicTags topic(String id, String area, {List<String> langs = const ['en', 'te', 'hi']}) =>
        TopicTags(id: id, title: {'en': id}, agesMin: 3, agesMax: 6, area: area, languages: langs);
    await _pump(t, profiles: {'Asha': '1234'}, unlocked: 'Asha', topics: [
      topic('Counting to ten', 'numbers'),
      topic('Shapes around us', 'numbers'),
      topic('Hindi-only sums', 'numbers', langs: ['hi']), // child language is Telugu
      topic('The thirsty crow', 'stories'),
    ]);
    await t.tap(find.byKey(const Key('tab-plan')));
    await t.pumpAndSettle();
    await _tapText(t, 'Maths');
    expect(find.text('Counting to ten'), findsOneWidget);
    expect(find.text('Shapes around us'), findsOneWidget);
    expect(find.text('Hindi-only sums'), findsNothing);
    expect(find.text('The thirsty crow'), findsNothing);
    await _back(t);

    await t.tap(find.byKey(const Key('tab-report')));
    await t.pumpAndSettle();
    await _tapText(t, 'Stories');
    expect(find.text('1'), findsOneWidget);
    expect(find.text('The thirsty crow'), findsOneWidget);
    expect(find.text('Progress by area appears after the first sessions.'), findsOneWidget);
  });

  testWidgets('Models type lists the registry friends; switches are saved', (t) async {
    final app = await _pump(t, profiles: {'Asha': '1234'}, unlocked: 'Asha');
    await t.tap(find.byKey(const Key('tab-models')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const Key('switch-ai-voice')), matching: find.byType(Switch)));
    await t.pumpAndSettle();
    expect(app.prefs.aiVoiceOn, isTrue);
    expect(find.text('AI friend voice: on'), findsOneWidget);
    // live talk needs BACKEND_URL and BACKEND_TOKEN: without them it shows it is unavailable and stays off
    final live = find.descendant(of: find.byKey(const Key('switch-live-talk')), matching: find.byType(Switch));
    expect(t.widget<Switch>(live).onChanged, isNull);
    expect(find.text('Live talk (test): off'), findsOneWidget);
    expect(find.textContaining('Unavailable in this build'), findsOneWidget);
    await t.tap(live);
    await t.pumpAndSettle();
    expect(app.prefs.liveTalkOn, isFalse);
    await _tapText(t, 'Models type');
    expect(app.content.registry.friends, isNotEmpty);
    for (final f in app.content.registry.friends) {
      expect(find.text(f.name('en')), findsOneWidget);
    }
  });

  testWidgets('Data > Delete everything clears the phone and returns to Login', (t) async {
    final app = await _pump(t, profiles: {'Asha': '1234'}, unlocked: 'Asha');
    await t.tap(find.byKey(const Key('tab-settings')));
    await t.pumpAndSettle();
    await _tapText(t, 'Data');
    await t.tap(find.text('Delete everything'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pump(const Duration(milliseconds: 300)); // TvLink.forget waits 200 ms
    await t.pumpAndSettle();
    expect(app.prefs.parentProfiles, isEmpty);
    expect(find.byKey(const Key('login-parent')), findsOneWidget);
  });

  test('new parent files never hardcode a friend name', () {
    for (final f in ['parent_entry.dart', 'parent_shell.dart', 'parent_pages.dart', 'parent_areas.dart', 'friend_settings_screen.dart']) {
      final src = File('lib/parent/$f').readAsStringSync().toLowerCase();
      for (final name in ['surya', 'vennela', 'akka']) {
        expect(src.contains(name), isFalse, reason: '$name in $f');
      }
    }
  });
}
