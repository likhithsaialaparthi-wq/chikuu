// The kid side from the wireframe: Kid -> greeting -> Start -> six activities.
import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:chikuu_core/chikuu_core.dart' show LineKind;
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/app/controller.dart';
import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/kid/activity_screens.dart';
import 'package:chikuu_phone/kid/friend_3d_view.dart';
import 'package:chikuu_phone/kid/kid_home.dart';
import 'package:chikuu_phone/kid/kid_time.dart';
import 'package:chikuu_phone/kid/kid_voice.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/parent/consent_screen.dart';
import 'package:chikuu_phone/parent/friends_3d_screen.dart';
import 'package:chikuu_phone/parent/parent_entry.dart';
import 'package:chikuu_phone/store/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../library/fixtures.dart';

/// Bundled core from the fixtures; topics and packs from memory (no DB).
class _Store extends LibraryStore {
  final Map<String, TopicPack> packs;
  _Store(String core, this.packs) : super(null, () async => core);
  @override
  Future<List<TopicTags>> topics() async => [for (final p in packs.values) p.tags];
  @override
  Future<TopicPack?> topicPack(String id) async => packs[id];
}

Map<String, Object?> _topic(String id, String area, List<Map<String, Object?>> blocks) => {
      'id': id,
      'title': {'en': id},
      'ages': [3, 8],
      'area': area,
      'months': ['all'],
      'tradition': ['all'],
      'region': ['all'],
      'languages': ['en', 'te', 'hi'],
      'images': {},
      'blocks': blocks,
    };

Map<String, Object?> _e(String kind, String id, String text, [Map<String, Object?> more = const {}]) =>
    {'kind': kind, 'id': id, 'text': {'en': text}, ...more};

Map<String, Object?> _item(String id, String word) =>
    _e('ITEM', id, 'This is $word.', {'image': 'img-$id', 'accept': {'en': [word]}});

final _maths = _topic('addition', 'numbers', [
  {
    'type': 'lesson',
    'entries': [
      _e('KIND', 'cheer', '{surya} claps for you.'),
      _e('KIND', 'retry', 'Count once more, slowly.'),
      _item('n3', '3'),
      _item('n4', '4'),
      _item('n5', '5'),
      _e('ASK', 'q1', 'Two and two make?', {'options': ['n3', 'n4', 'n5'], 'answer': 'n4'}),
      _e('ASK', 'q-open', 'What do you count at home?'), // no options: not a tap question
      _e('ASK', 'q2', 'Two and three make?', {'options': ['n5', 'n3'], 'answer': 'n5'}),
    ],
  },
]);

final _stories = _topic('stories-aesop', 'stories', [
  {
    'type': 'story',
    'id': 'crow',
    'title': {'en': 'The Thirsty Crow'},
    'entries': [
      _e('PAGE', 'p1', 'A crow was very thirsty.', {'image': 'crow-p1'}),
      _e('PAGE', 'p2', 'It found a pot with a little water.', {'image': 'crow-p2'}),
      _e('PAGE', 'p3', 'Pebble by pebble, the water came up.', {'image': 'crow-p3'}),
    ],
  },
  {
    'type': 'story',
    'id': 'lion',
    'title': {'en': 'The Lion and the Mouse'},
    'entries': [_e('PAGE', 'l1', 'A lion was sleeping.', {'image': 'lion-p1'})],
  },
]);

final _words = _topic('vocab-fruits', 'language', [
  {
    'type': 'lesson',
    'entries': [_item('mango', 'mango'), _item('banana', 'banana')],
  },
]);

final _letters = _topic('english-alphabet', 'literacy', [
  {
    'type': 'lesson',
    'entries': [_item('letter-a', 'a'), _item('apple', 'apple')],
  },
]);

late String _core;
late Map<String, Object?> _chhath;
final List<String> _friendsAsked = [];

/// What the kid screens asked the voice to do, in order: 'stop' or `say:TEXT`.
final List<String> _voice = [];

class _FakeSpeaker implements KidSpeaker {
  @override
  Future<void> say(String text, {required String actor}) async => _voice.add('say:$text');
  @override
  Future<void> stop() async => _voice.add('stop');
}

int _micAsked = 0;

List<String> _said() => [for (final v in _voice) if (v.startsWith('say:')) v.substring(4)];

Future<AppController> _pump(WidgetTester t,
    {String nickname = 'Asha', bool realFestival = false, Map<String, Object> more = const {}}) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.0;
  addTearDown(t.view.reset);
  final app = (await t.runAsync(() async {
    SharedPreferences.setMockInitialValues({
      'nickname': nickname,
      'lang': 'en',
      // the parent chose the Chhath topic's tradition and region
      if (realFestival) 'library_filter': '{"traditions":["hindu"],"regions":["north"]}',
      ...more,
    });
    final prefs = await Prefs.open();
    final packs = {
      for (final j in [_maths, _stories, _words, _letters, if (realFestival) _chhath]) j['id'] as String: TopicPack.fromJson(j),
    };
    return AppController(prefs, await Content.load(_Store(_core, packs)));
  }))!;
  await t.pumpWidget(MaterialApp(theme: parentTheme(), home: ParentEntry(app: app, session: ParentSession())));
  await t.pumpAndSettle();
  return app;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Holds the grown-up hand-over button for [hold].
Future<void> _hold(WidgetTester t, Duration hold) async {
  final g = await t.startGesture(t.getCenter(find.byKey(const Key('kid-hold'))));
  await t.pump(); // the hold animation starts on this frame
  await t.pump(hold);
  await g.up();
  await t.pumpAndSettle();
}

/// Consent (the first time), the parent's tick and Agree.
Future<void> _consent(WidgetTester t) async {
  expect(find.byType(ConsentScreen), findsOneWidget);
  final list = find.descendant(of: find.byType(ConsentScreen), matching: find.byType(Scrollable)).first;
  await t.scrollUntilVisible(find.byKey(const Key('consent-agree')), 300, scrollable: list);
  expect(find.byKey(const Key('consent-mic-note')), findsOneWidget); // the one-line reason for the mic ask
  await _tap(t, find.text('Parental Confirmation'));
  await _tap(t, find.byKey(const Key('consent-agree')));
}

/// Kid on Login, then consent when not given yet and the grown-up hand-over (no parent PIN set).
Future<void> _enterKid(WidgetTester t) async {
  await _tap(t, find.byKey(const Key('login-kid')));
  if (find.byType(ConsentScreen).evaluate().isNotEmpty) await _consent(t);
  await _hold(t, const Duration(milliseconds: 2100));
}

Future<void> _openMenu(WidgetTester t) async {
  await _enterKid(t);
  await _tap(t, find.byKey(const Key('kid-start')));
}

Future<void> _openActivity(WidgetTester t, KidActivity a) async {
  await _openMenu(t);
  await _tap(t, find.byKey(Key('kid-activity-${a.name}')));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await t.pumpAndSettle();
}

// the friend asks the question in the speech bubble
String _question(WidgetTester t) => t.widget<SpeechBubble>(find.byKey(const Key('quiz-question'))).text;

KidChoiceButton _choice(WidgetTester t, String id) => t.widget<KidChoiceButton>(find.byKey(Key('quiz-option-$id')));

String? _mood(WidgetTester t) => t.widget<Friend3dView>(find.byType(Friend3dView)).moods?.last;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final realAskMic = ConsentScreen.askMic;
  setUpAll(() {
    final lib = FakeLibrary();
    _core = lib.coreBody;
    _chhath = (jsonDecode(utf8.decode(lib.files.entries.firstWhere((e) => e.key.startsWith('packs/festival-chhath')).value)) as Map)
        .cast();
  });
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
    _friendsAsked.clear();
    _voice.clear();
    KidSpeaker.debugOverride = (_) => _FakeSpeaker();
    ConsentScreen.askMic = () async {
      _micAsked++;
      return true;
    };
    _micAsked = 0;
    Friend3dView.debugBuilder = (_, id) {
      _friendsAsked.add(id);
      return Center(child: Text('3D $id'));
    };
  });
  tearDown(() {
    Friend3dView.debugBuilder = null;
    KidSpeaker.debugOverride = null;
    KidClock.now = DateTime.now;
    ConsentScreen.askMic = realAskMic;
  });

  testWidgets('Kid entry: blocked without consent and a grown-up hand-over', (t) async {
    final app = await _pump(t);
    expect(app.prefs.hasConsent, isFalse);
    // no consent: Kid opens the consent screen, not Kid mode; Back returns to Login
    await _tap(t, find.byKey(const Key('login-kid')));
    expect(find.byType(ConsentScreen), findsOneWidget);
    expect(find.byKey(const Key('kid-hello')), findsNothing);
    await _tap(t, find.byTooltip('Back'));
    expect(find.byKey(const Key('login-kid')), findsOneWidget);
    expect(app.prefs.hasConsent, isFalse);
    expect(_micAsked, 0);

    // consent: saved once, the mic asked inside it; still no Kid mode before the hand-over
    await _tap(t, find.byKey(const Key('login-kid')));
    await _consent(t);
    expect(app.prefs.hasConsent, isTrue);
    expect(app.machine.hasConsent, isTrue);
    expect(_micAsked, 1);
    expect(find.byKey(const Key('kid-hold')), findsOneWidget);
    expect(find.byKey(const Key('kid-hello')), findsNothing);

    // a short press is not enough
    await _hold(t, const Duration(milliseconds: 1200));
    expect(find.byKey(const Key('kid-hello')), findsNothing);
    // back to Login: Kid asks for the hand-over again, not consent
    await _tap(t, find.byTooltip('Back'));
    await _tap(t, find.byKey(const Key('login-kid')));
    expect(find.byType(ConsentScreen), findsNothing);
    await _hold(t, const Duration(milliseconds: 2100));
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
  });

  testWidgets('Kid entry: with a parent PIN set, the PIN is the hand-over', (t) async {
    final app = await _pump(t);
    await t.runAsync(() => app.prefs.saveParentProfile('Amma', '1234'));
    await _tap(t, find.byKey(const Key('login-kid')));
    await _consent(t);
    expect(find.byKey(const Key('kid-hold')), findsNothing);
    expect(find.text('Forgot pin?'), findsNothing);
    for (final d in '9999'.split('')) {
      await _tap(t, find.byKey(Key('pin-key-$d')));
    }
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byKey(const Key('kid-hello')), findsNothing);
    for (final d in '1234'.split('')) {
      await _tap(t, find.byKey(Key('pin-key-$d')));
    }
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
    // the parent space stays locked
    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('login-kid')), findsOneWidget);
  });

  testWidgets('read aloud: a prompt is said once when it shows, replay says it again, never overlapping', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.maths);
    expect(_said(), ['Two and two make?']);
    // rebuilds do not say it again
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(_said(), ['Two and two make?']);

    await _tap(t, find.byKey(const Key('kid-replay')));
    expect(_said(), ['Two and two make?', 'Two and two make?']);

    // praise is said too; every line stops the one before it first
    await _tap(t, find.byKey(const Key('quiz-option-n3')));
    expect(_said().last, startsWith('Try again!'));
    await _tap(t, find.byKey(const Key('quiz-option-n4')));
    expect(_said().last, startsWith('Well done!'));
    for (var i = 0; i < _voice.length; i++) {
      if (_voice[i].startsWith('say:')) expect(_voice[i - 1], 'stop', reason: 'line $i starts after a stop');
    }

    // holding an answer says it
    await t.longPress(find.byKey(const Key('quiz-option-n5')));
    await t.pumpAndSettle();
    expect(_said().last, '5');

    // the next question is said once
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(_said().last, 'Two and three make?');
    expect(_said().where((s) => s == 'Two and three make?'), hasLength(1));
  });

  testWidgets('Word Training: after the last word the friend cheers and says All done (no wrap)', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.wordTraining);
    await _tap(t, find.byKey(const Key('kid-next'))); // banana, the last word
    expect(find.text('banana'), findsOneWidget);
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(find.byKey(const Key('items-done')), findsOneWidget);
    expect(find.text('mango'), findsNothing);
    expect(_mood(t), 'cheer');
    expect(_said().last, 'All done! Well done!');
    await _tap(t, find.byKey(const Key('kid-again')));
    expect(find.text('mango'), findsOneWidget);
  });

  testWidgets('Stories: on the last page Next is The End and the friend cheers', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.stories);
    expect(_said(), ['A crow was very thirsty.']);
    await _tap(t, find.byKey(const Key('kid-next')));
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(find.text('The End'), findsOneWidget);
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(_mood(t), 'cheer');
    expect(_said().last, 'The End!');
  });

  testWidgets('Kid -> greeting with the child name and the lead friend -> Start -> six activities', (t) async {
    final app = await _pump(t);
    await _enterKid(t);
    expect(find.text('Hello, Asha!'), findsOneWidget);
    expect(_friendsAsked.last, app.content.registry.lead!.id);
    expect(find.byKey(const Key('login-parent')), findsNothing);

    await _tap(t, find.byKey(const Key('kid-start')));
    for (final a in KidActivity.values) {
      expect(find.byKey(Key('kid-activity-${a.name}')), findsOneWidget, reason: a.title);
      expect(find.text(a.title), findsOneWidget);
    }
    expect(KidActivity.values.map((a) => a.title),
        ['Daily Questions', 'Stories', 'Word Training', 'Language', 'Maths', 'Creativity']);
    // Labels are not clipped: every tile title draws in full (no overflow, no ellipsis).
    expect(t.takeException(), isNull);

    // back goes greeting -> Login, never into the parent space
    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pumpAndSettle();
    expect(find.byKey(const Key('login-kid')), findsOneWidget);
  });

  testWidgets('the greeting friend says hello once, and only one friend WebView is alive at a time', (t) async {
    await _pump(t);
    await _enterKid(t);
    final greeting = t.widget<Friend3dView>(find.byType(Friend3dView)).moods!;
    expect(greeting.last, 'hello');
    expect(greeting.says, 1);

    // an activity covers the greeting: the greeting drops its friend
    await _tap(t, find.byKey(const Key('kid-start')));
    await _tap(t, find.byKey(Key('kid-activity-${KidActivity.maths.name}')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pumpAndSettle();
    expect(find.byType(Friend3dView, skipOffstage: false), findsOneWidget);
    expect(t.widget<Friend3dView>(find.byType(Friend3dView, skipOffstage: false)).friendId,
        kActivityFriend[KidActivity.maths]);

    // back on the greeting, its friend returns without saying hello again
    for (var i = 0; i < 2; i++) {
      await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
      await t.pumpAndSettle();
    }
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
    expect(find.byType(Friend3dView, skipOffstage: false), findsOneWidget);
    expect(greeting.says, 1);
    expect(greeting.last, 'neutral', reason: 'the returning friend is replayed calm, so it does not wave again');
  });

  testWidgets('no child name: the greeting just says hello', (t) async {
    await _pump(t, nickname: '');
    await _enterKid(t);
    expect(find.text('Hello!'), findsOneWidget);
  });

  testWidgets('Maths: a wrong tap greys that option, the right tap cheers and Next advances', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.maths);
    expect(_question(t), 'Two and two make?');
    expect(find.text('What do you count at home?'), findsNothing);
    for (final w in ['3', '4', '5']) {
      expect(find.descendant(of: find.byType(KidChoiceButton), matching: find.text(w)), findsOneWidget);
    }

    await _tap(t, find.byKey(const Key('quiz-option-n3')));
    expect(_choice(t, 'n3').enabled, isFalse);
    expect(_choice(t, 'n3').state, ChoiceState.wrong);
    expect(_choice(t, 'n4').enabled, isTrue);
    expect(find.text('Count once more, slowly.'), findsOneWidget);
    expect(_mood(t), 'surprised');
    expect(find.text('Well done!'), findsNothing);

    await _tap(t, find.byKey(const Key('quiz-option-n4')));
    expect(find.text('Well done!'), findsOneWidget);
    expect(find.text('Surya claps for you.'), findsOneWidget); // {surya} rendered from the registry
    expect(_mood(t), 'cheer');

    await _tap(t, find.byKey(const Key('kid-next')));
    expect(_question(t), 'Two and three make?');
    expect(_choice(t, 'n3').enabled, isTrue);
    expect(_friendsAsked.toSet(), contains(kActivityFriend[KidActivity.maths]));
  });

  testWidgets('Daily Questions: a real festival pack question with its option words', (t) async {
    await _pump(t, realFestival: true);
    await _openActivity(t, KidActivity.dailyQuestions);
    expect(_question(t), 'Which one is the soop basket? Show me!');
    for (final w in ['sugarcane', 'soop', 'diya']) {
      expect(find.descendant(of: find.byType(KidChoiceButton), matching: find.text(w)), findsOneWidget, reason: w);
    }
    expect(_friendsAsked.last, 'surya');
  });

  testWidgets('Stories: Next and Back change the page; the friend is Vennela', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.stories);
    expect(_friendsAsked.last, 'vennela');
    expect(find.text('The Thirsty Crow'), findsOneWidget);
    expect(find.text('A crow was very thirsty.'), findsOneWidget);
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(find.text('It found a pot with a little water.'), findsOneWidget);
    expect(find.text('A crow was very thirsty.'), findsNothing);
    await _tap(t, find.byKey(const Key('kid-back')));
    expect(find.text('A crow was very thirsty.'), findsOneWidget);
    await _tap(t, find.byKey(const Key('story-another')));
    expect(find.text('A lion was sleeping.'), findsOneWidget);
  });

  testWidgets('Word Training and Language show picture words with Next; each has its friend', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.wordTraining);
    expect(_friendsAsked.last, 'akka');
    expect(find.text('mango'), findsOneWidget);
    await _tap(t, find.byKey(const Key('kid-next')));
    expect(find.text('banana'), findsOneWidget);

    await t.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('kid-activity-language')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pumpAndSettle();
    expect(_friendsAsked.last, 'vennela');
    expect(find.text('A a'), findsOneWidget);
    expect(find.text('Elder sister'), findsNothing);
  });

  testWidgets('Creativity: a drag draws a stroke, Clear empties the pad', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.creativity);
    expect(_friendsAsked.last, 'akka');
    expect(find.text('Elder sister'), findsOneWidget); // akka's name from kPrototype3dNames
    expect(find.text('Draw the mango!'), findsOneWidget);
    DrawPainter painter() => t.widget<CustomPaint>(find.byKey(const Key('draw-pad'))).painter! as DrawPainter;
    expect(painter().strokes, isEmpty);

    await t.tap(find.byKey(const Key('crayon-2')));
    await t.pump();
    await t.drag(find.byKey(const Key('draw-pad')), const Offset(120, 40), kind: PointerDeviceKind.touch);
    await t.pumpAndSettle();
    expect(painter().strokes, hasLength(1));
    expect(painter().strokes.single.color, kCrayons[2]);
    expect(painter().strokes.single.points.length, greaterThan(1));

    await _tap(t, find.byKey(const Key('draw-clear')));
    expect(painter().strokes, hasLength(1)); // only the confirm is up
    await _tap(t, find.byKey(const Key('draw-clear-yes')));
    expect(painter().strokes, isEmpty);
  });

  testWidgets('Creativity: Clear then Keep keeps the strokes', (t) async {
    await _pump(t);
    await _openActivity(t, KidActivity.creativity);
    DrawPainter painter() => t.widget<CustomPaint>(find.byKey(const Key('draw-pad'))).painter! as DrawPainter;
    await t.drag(find.byKey(const Key('draw-pad')), const Offset(120, 40), kind: PointerDeviceKind.touch);
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('draw-clear')));
    await _tap(t, find.byKey(const Key('draw-clear-keep')));
    expect(painter().strokes, hasLength(1));
  });

  testWidgets('Kid menu: long-press a tile reads its title aloud, tap still opens', (t) async {
    await _pump(t);
    await _openMenu(t);
    _voice.clear();
    await t.longPress(find.byKey(const Key('kid-activity-maths')));
    await t.pumpAndSettle();
    expect(_said(), ['Maths']);
    expect(find.byKey(const Key('kid-activity-maths')), findsOneWidget); // still on the menu
    await _tap(t, find.byKey(const Key('kid-activity-maths')));
    expect(find.byKey(const Key('kid-activity-maths')), findsNothing);
  });

  testWidgets('Time limit: reaching it returns to the greeting, sleeps, says goodnight, then Login', (t) async {
    var offset = Duration.zero;
    final base = DateTime(2026, 11, 30, 10);
    KidClock.now = () => base.add(offset);
    final app = await _pump(t);
    await _openActivity(t, KidActivity.maths);
    expect(find.byKey(const Key('quiz-question')), findsOneWidget);
    _voice.clear();
    offset = const Duration(minutes: kDailyLimitMinutes + 1);
    // the next timer tick (every 10 s) lands within this step, then the page transition
    for (var i = 0; i < 11; i++) {
      await t.pump(const Duration(seconds: 1));
      if (_said().isNotEmpty) break;
    }
    await t.pump(const Duration(milliseconds: 500));
    // back on the greeting, the friend asleep, the goodnight line spoken
    expect(find.byKey(const Key('quiz-question')), findsNothing);
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
    expect(_mood(t), 'sleepy');
    expect(_said(), [app.content.render(app.content.line(LineKind.goodnight, 'en').text, 'en')]);
    await t.pump(const Duration(seconds: 12)); // after the line
    await t.pumpAndSettle();
    expect(find.byKey(const Key('login-kid')), findsOneWidget);
  });

  testWidgets('Time limit: re-entering the same day shows the sleeping friend, then Login, no activities', (t) async {
    final base = DateTime(2026, 11, 30, 10);
    KidClock.now = () => base;
    final app = await _pump(t, more: {'kid_used_2026-11-30': kDailyLimitMinutes.toDouble()});
    await _enterKid(t);
    expect(find.byKey(const Key('kid-hello')), findsOneWidget);
    expect(_mood(t), 'sleepy');
    expect(find.byKey(const Key('kid-start')), findsOneWidget);
    expect(t.widget<BigButton>(find.byKey(const Key('kid-start'))).onPressed, isNull);
    expect(_said(), [app.content.render(app.content.line(LineKind.goodnight, 'en').text, 'en')]);
    await t.pump(const Duration(seconds: 12));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('login-kid')), findsOneWidget);
    expect(find.byKey(const Key('kid-activity-maths')), findsNothing);
  });

  testWidgets('Kid log: one visit to an activity writes one {id, start, end} entry', (t) async {
    final base = DateTime(2026, 11, 30, 10);
    var offset = Duration.zero;
    KidClock.now = () => base.add(offset);
    await _pump(t);
    await _openActivity(t, KidActivity.maths);
    offset = const Duration(minutes: 3);
    await _tap(t, find.byTooltip('Back'));
    await t.pumpAndSettle();
    final p = await t.runAsync(SharedPreferences.getInstance);
    final log = jsonDecode(p!.getString('kid_log')!) as List;
    expect(log, hasLength(1));
    expect(log.single, {'id': 'maths', 'start': base.toIso8601String(), 'end': base.add(offset).toIso8601String()});
  });

  testWidgets('the parent 3D friends screen still switches friends through Friend3dView', (t) async {
    final app = await _pump(t);
    await t.pumpWidget(MaterialApp(theme: parentTheme(), home: Friends3dScreen(app: app)));
    await t.pumpAndSettle();
    expect(_friendsAsked.last, 'surya');
    await t.tap(find.byKey(const Key('friend3d-akka')));
    await t.pumpAndSettle();
    expect(_friendsAsked.last, 'akka');
    // the review screen keeps its own listening, without the kid talk button
    expect(t.widget<Friend3dView>(find.byType(Friend3dView)).talk, isFalse);
  });

  testWidgets('kid friends carry the hold-to-talk button (greeting and every activity)', (t) async {
    await _pump(t);
    await _enterKid(t);
    expect(t.widget<Friend3dView>(find.byType(Friend3dView)).talk, isTrue);
    // every activity uses the same frame; one is enough
    await _tap(t, find.byKey(const Key('kid-start')));
    await _tap(t, find.byKey(const Key('kid-activity-stories')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pumpAndSettle();
    expect(t.widget<Friend3dView>(find.byType(Friend3dView)).talk, isTrue);
  });
}
