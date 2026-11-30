// The landscape stage with 3D friends: the speaking friend on the left with
// what it says in a speech bubble, the cards on the right, moods from reacts,
// and two friends kept alive so switching speakers does not reload a page;
// a talk asked for while a page loads is played when it has loaded, the
// friend greets once, the mood is re-sent so pages stay awake, and a friend
// outside the registry is shown when it speaks.
import 'dart:convert';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/stage/friend_3d_view.dart';
import 'package:chikuu_tv/stage/friend_layer.dart';
import 'package:chikuu_tv/stage/friend_registry_renderer.dart';
import 'package:chikuu_tv/stage/scenes.dart';
import 'package:chikuu_tv/stage/stage.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:flutter/material.dart' hide Card;
import 'package:flutter_test/flutter_test.dart';

/// Counts how often each friend's view state is created (a rebuild from scratch = a page reload).
final inits = <String, int>{};

class _Probe extends StatefulWidget {
  final String id;
  const _Probe(this.id);
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    inits[widget.id] = (inits[widget.id] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) => ColoredBox(color: Colors.transparent, child: Text('3d:${widget.id}'));
}

FriendRegistry bundled() =>
    FriendRegistry.fromJson(jsonDecode(File('assets/library/characters.json').readAsStringSync()));

final taps = <String>[];

/// JavaScript each friend's page was asked to run (Friend3dView.debugRun).
final runs = <String, List<String>>{};
List<String> runsOf(String id) => runs[id] ?? const [];

Future<StageModel> pumpStage(WidgetTester t, {Size size = const Size(1920, 1080), Set<String> guests = const {}}) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  final model = StageModel(registry: bundled(), guests: guests)..apply(const Scene(SceneName.card));
  await t.pumpWidget(MaterialApp(
    home: Stage(
      model: model,
      friend: const FriendRegistryRenderer(),
      words: const {},
      onTap: taps.add,
      pages3d: kFriend3dPages.keys.toSet(),
    ),
  ));
  await t.pump(const Duration(milliseconds: 500));
  return model;
}

void say(StageModel m, String actor, String text, {String id = 'c1', int durMs = 4000, String? card}) =>
    m.apply(Cue(cueId: id, actor: actor, lineId: 'l', at: m.nowMs, durMs: durMs, caption: Caption(text, 'en'), card: card));

FriendMoods moodsOf(WidgetTester t, String id) =>
    t.widget<Friend3dView>(find.byKey(friend3dKey(id), skipOffstage: false)).moods!;

void main() {
  setUp(() {
    inits.clear();
    taps.clear();
    runs.clear();
    Friend3dView.debugBuilder = (_, id) => _Probe(id);
    Friend3dView.debugRun = (id, js) => runs.putIfAbsent(id, () => []).add(js);
  });
  tearDown(() {
    Friend3dView.debugBuilder = null;
    Friend3dView.debugRun = null;
  });

  testWidgets('card scene: the speaking friend in 3D on the left, its caption in the bubble, the card on the right',
      (t) async {
    final m = await pumpStage(t);
    say(m, 'vennela', 'Look, a mango!', card: 'mango');
    await t.pump(const Duration(milliseconds: 500));

    final friend = find.byKey(friend3dKey('vennela'));
    expect(friend, findsOneWidget);
    expect(find.byKey(friend3dKey('surya')), findsNothing, reason: 'the lead, shown before the cue, is offstage now');
    expect(find.text('Vennela'), findsOneWidget, reason: 'name tag');

    expect(find.descendant(of: find.byType(SpeechBubble), matching: find.text('Look, a mango!')), findsOneWidget);

    final card = find.byType(WordCardTv);
    expect(card, findsOneWidget);
    expect(t.widget<WordCardTv>(card).id, 'mango');
    expect(t.getCenter(friend).dx, lessThan(1920 * 0.4));
    expect(t.getCenter(card).dx, greaterThan(1920 * 0.4));
    expect(t.getCenter(find.byType(SpeechBubble)).dx, greaterThan(1920 * 0.4));
  });

  testWidgets('the title band shows the lesson title from the phone, else Chikuu', (t) async {
    final m = await pumpStage(t);
    expect(find.text('Chikuu'), findsOneWidget);
    m.apply(const Scene(SceneName.card, title: 'Animals · Fruits'));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Animals · Fruits'), findsOneWidget);
    expect(find.text('Chikuu'), findsNothing);
  });

  testWidgets('two-choice shows both choices; tapping one sends it', (t) async {
    final m = await pumpStage(t);
    m.apply(const Card(mode: 'two', choices: ['mango', 'banana']));
    await t.pump(const Duration(milliseconds: 500));
    expect(m.scene, SceneName.twoChoice);
    expect(find.byType(WordCardTv), findsNWidgets(2));
    expect(find.text('mango'), findsOneWidget);
    expect(find.text('banana'), findsOneWidget);
    await t.tap(find.text('banana'));
    expect(taps, ['banana']);
  });

  testWidgets('reacts, pause and goodnight set the speaking friend\'s mood; a cue makes it talk', (t) async {
    final m = await pumpStage(t);
    say(m, 'surya', 'Hello!', durMs: 2500);
    await t.pump();
    expect(moodsOf(t, 'surya').lastTalk, closeTo(2.5, 0.1));

    m.apply(const React(ReactKind.cheer));
    await t.pump();
    expect(moodsOf(t, 'surya').last, 'cheer');
    m.apply(const React(ReactKind.gasp));
    await t.pump();
    expect(moodsOf(t, 'surya').last, 'surprised');
    await t.pump(const Duration(seconds: 3));
    expect(moodsOf(t, 'surya').last, 'neutral', reason: 'calms down after a react');

    m.apply(const Pause());
    await t.pump();
    expect(moodsOf(t, 'surya').last, 'sleepy');
    m.apply(const Resume());
    await t.pump();
    expect(moodsOf(t, 'surya').last, 'neutral');
  });

  testWidgets('a new speaker switches the visible friend without rebuilding the first', (t) async {
    final m = await pumpStage(t);
    say(m, 'surya', 'Hi!', id: 'a');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3d:surya'), findsOneWidget);

    say(m, 'vennela', 'Hello!', id: 'b');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3d:vennela'), findsOneWidget);
    expect(find.text('3d:surya'), findsNothing, reason: 'the first friend is offstage');
    expect(find.text('3d:surya', skipOffstage: false), findsOneWidget, reason: 'but still alive');

    say(m, 'surya', 'Me again!', id: 'c');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3d:surya'), findsOneWidget);
    expect(inits, {'surya': 1, 'vennela': 1});

    // a scene change moves the friend, it does not rebuild it
    m.apply(const Card(mode: 'two', choices: ['mango', 'banana']));
    await t.pump(const Duration(milliseconds: 600));
    expect(inits, {'surya': 1, 'vennela': 1});
  });

  testWidgets('a third speaker replaces the older kept friend without rebuilding the newer one', (t) async {
    final m = await pumpStage(t, guests: {'akka'});
    say(m, 'surya', 'Hi!', id: 'a');
    await t.pump(const Duration(milliseconds: 100));
    say(m, 'vennela', 'Hello!', id: 'b');
    await t.pump(const Duration(milliseconds: 100));
    say(m, 'akka', 'Hey!', id: 'c');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3d:akka'), findsOneWidget);
    expect(find.text('3d:surya', skipOffstage: false), findsNothing, reason: 'two friends are kept at most');
    expect(inits, {'surya': 1, 'vennela': 1, 'akka': 1}, reason: 'vennela keeps her page');

    say(m, 'vennela', 'Me again!', id: 'd');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('3d:vennela'), findsOneWidget);
    expect(inits, {'surya': 1, 'vennela': 1, 'akka': 1});
  });

  testWidgets('a kept friend is paused offstage and resumed when shown', (t) async {
    final m = await pumpStage(t);
    say(m, 'surya', 'Hi!', id: 'a');
    await t.pump(const Duration(milliseconds: 100));
    List<String> pauses(String id) => [for (final js in runsOf(id)) if (js.contains('chikuuPause')) js];
    expect(pauses('surya'), isEmpty);

    say(m, 'vennela', 'Hello!', id: 'b');
    await t.pump(const Duration(milliseconds: 100));
    expect(pauses('surya'), hasLength(1));
    expect(pauses('surya').last, contains("typeof window.chikuuPause === 'function'"));
    expect(pauses('surya').last, endsWith('chikuuPause(true)'));
    expect(pauses('vennela'), isEmpty, reason: 'the shown friend is not paused');

    say(m, 'surya', 'Me again!', id: 'c');
    await t.pump(const Duration(milliseconds: 100));
    expect(pauses('surya').last, endsWith('chikuuPause(false)'));
    expect(pauses('vennela').last, endsWith('chikuuPause(true)'));
  });

  testWidgets('a dead renderer makes every kept page again, twice a minute, then the friend is drawn in 2D',
      (t) async {
    final m = await pumpStage(t);
    say(m, 'surya', 'Hi!', id: 'a');
    await t.pump(const Duration(milliseconds: 100));
    say(m, 'vennela', 'Hello!', id: 'b');
    await t.pump(const Duration(milliseconds: 100));
    void Function() gone(String id) =>
        t.widget<Friend3dView>(find.byKey(friend3dKey(id), skipOffstage: false)).onRendererGone!;

    final staleSurya = gone('surya');
    gone('vennela')();
    await t.pump();
    expect(inits, {'surya': 2, 'vennela': 2}, reason: 'the pages share one renderer: both are made again');
    expect(find.text('3d:vennela'), findsOneWidget);

    staleSurya(); // the other old page reports the same death
    await t.pump();
    expect(inits, {'surya': 2, 'vennela': 2});

    gone('surya')();
    await t.pump();
    expect(inits, {'surya': 3, 'vennela': 3});

    gone('vennela')();
    await t.pump();
    expect(find.byType(Friend3dView, skipOffstage: false), findsNothing, reason: 'a third death in a minute');
    expect(inits, {'surya': 3, 'vennela': 3});
    expect(m.speaker, 'vennela');
  });

  testWidgets('a talk asked for while the page loads is played when it has loaded', (t) async {
    final m = await pumpStage(t);
    expect(runsOf('vennela'), isEmpty, reason: 'no page yet');
    // vennela's page is created (and loads) only after the cue asked her to talk
    say(m, 'vennela', 'Hello!', durMs: 4000);
    await t.pump();
    final talks = [for (final js in runsOf('vennela')) if (js.contains('chikuuTalk')) js];
    expect(talks, hasLength(1), reason: 'the talk is replayed once the page has loaded');
    expect(RegExp(r'\((\d+\.\d)\)$').firstMatch(talks.single)?.group(1), anyOf('4.0', '3.9'));
    expect(runsOf('vennela').where((js) => js.contains('chikuuSay')), isEmpty, reason: 'no greeting over a talk');
  });

  testWidgets('a friend greets once with its own voice when its page first loads', (t) async {
    await pumpStage(t);
    final js = runsOf('surya');
    expect(js.where((j) => j.contains("chikuuMood('hello')")), hasLength(1));
    expect(js.where((j) => j.contains('chikuuSay')), hasLength(1));
  });

  testWidgets('the base mood is sent again every 15 s so the page stays awake', (t) async {
    await pumpStage(t);
    int neutral() => runsOf('surya').where((j) => j.contains("chikuuMood('neutral')")).length;
    final before = neutral();
    await t.pump(kKeepAwake);
    expect(neutral(), before + 1);
    await t.pump(kKeepAwake);
    expect(neutral(), before + 2);
  });

  testWidgets('a 3D friend outside the registry is shown with its name when it speaks', (t) async {
    final m = await pumpStage(t, guests: kFriend3dPages.keys.toSet());
    say(m, 'akka', 'Hi!');
    await t.pump(const Duration(milliseconds: 100));
    expect(m.speaker, 'akka');
    expect(find.text('3d:akka'), findsOneWidget);
    expect(find.text('Elder sister'), findsOneWidget);
  });

  for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
    testWidgets('no overflow and a two-line caption fits at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
      final m = await pumpStage(t, size: size);
      say(m, 'surya', 'Surya, can you find the mango?', card: 'mango');
      m.apply(const Listen(true));
      await t.pump(const Duration(milliseconds: 500));
      final scroll = find.descendant(of: find.byType(SpeechBubble), matching: find.byType(Scrollable));
      expect(t.state<ScrollableState>(scroll).position.maxScrollExtent, 0, reason: 'caption fits without scrolling');

      m.apply(const Card(mode: 'two', choices: ['mango', 'banana']));
      await t.pump(const Duration(milliseconds: 500));
      say(m, 'vennela', 'Which one is the long yellow fruit that monkeys like to eat? Show me, please!', id: 'c2');
      await t.pump(const Duration(milliseconds: 500));
      for (final s in [SceneName.summary, SceneName.waiting, SceneName.goodnight]) {
        m.setScene(s);
        await t.pump(const Duration(milliseconds: 500));
      }
      expect(t.takeException(), isNull);
    });
  }
}
