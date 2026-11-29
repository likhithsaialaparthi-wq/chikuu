// The landscape stage with 3D friends: the speaking friend on the left with
// what it says in a speech bubble, the cards on the right, moods from reacts,
// and two friends kept alive so switching speakers does not reload a page.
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

Future<StageModel> pumpStage(WidgetTester t, {Size size = const Size(1920, 1080)}) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  final model = StageModel(registry: bundled())..apply(const Scene(SceneName.card));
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
    Friend3dView.debugBuilder = (_, id) => _Probe(id);
  });
  tearDown(() => Friend3dView.debugBuilder = null);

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
