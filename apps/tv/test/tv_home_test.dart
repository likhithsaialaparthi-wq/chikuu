// The TV home: a phone reconnecting replays the start animation over the
// stage without rebuilding the stage (or its friends' pages); the remote's OK
// skips the animation; on the stage the arrows and OK reach the 3D friend.
import 'dart:convert';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/main.dart';
import 'package:chikuu_tv/stage/friend_3d_view.dart';
import 'package:chikuu_tv/stage/friend_registry_renderer.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:chikuu_tv/stage_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeLink extends StageLink {
  FakeLink(super.stage, super.prefs);
  bool connected = false;
  @override
  bool get hasPhone => connected;
  @override
  Future<void> start() async {}
  void setPhone(bool on) {
    connected = on;
    notifyListeners();
  }
}

final inits = <String, int>{};
final runs = <String>[];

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
  Widget build(BuildContext context) => Text('3d:${widget.id}');
}

Future<(FakeLink, StageModel)> pumpTv(WidgetTester t) async {
  await t.binding.setSurfaceSize(const Size(1920, 1080));
  addTearDown(() => t.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final registry = FriendRegistry.fromJson(jsonDecode(File('assets/library/characters.json').readAsStringSync()));
  final stage = StageModel(registry: registry)..apply(const Scene(SceneName.card));
  final link = FakeLink(stage, prefs);
  await t.pumpWidget(ChikuuTv(
      link: link,
      stage: stage,
      words: const {},
      friend: const FriendRegistryRenderer(),
      pages3d: kFriend3dPages.keys.toSet()));
  return (link, stage);
}

/// Plays the start animation to its end.
Future<void> pastSplash(WidgetTester t) async {
  await t.pump(kSplashDuration + const Duration(milliseconds: 100));
  await t.pump();
}

void main() {
  setUp(() {
    inits.clear();
    runs.clear();
    Friend3dView.debugBuilder = (_, id) => _Probe(id);
    Friend3dView.debugRun = (id, js) => runs.add('$id: $js');
  });
  tearDown(() {
    Friend3dView.debugBuilder = null;
    Friend3dView.debugRun = null;
  });

  testWidgets('a phone reconnecting replays the start animation without rebuilding the stage', (t) async {
    final (link, _) = await pumpTv(t);
    await pastSplash(t);
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(inits, {'surya': 1});

    link.setPhone(true);
    await t.pump();
    expect(find.byKey(const Key('splash')), findsOneWidget, reason: 'the start animation plays again');
    await pastSplash(t);
    link.setPhone(false);
    await t.pump();
    link.setPhone(true);
    await t.pump();
    await pastSplash(t);
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(inits, {'surya': 1}, reason: 'the friend\'s page is not reloaded');
  });

  testWidgets('the remote\'s OK skips the start animation', (t) async {
    await pumpTv(t);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('splash')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600)); // the fade
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
  });

  testWidgets('OK that skips the start animation does not also make the friend say hello', (t) async {
    await pumpTv(t);
    await t.pump(const Duration(milliseconds: 300));
    runs.clear();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600)); // the fade
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(runs.where((r) => r.contains('chikuuMood') || r.contains('chikuuSay')), isEmpty);
  });

  testWidgets('on the stage the arrows turn and zoom the friend, OK says hello', (t) async {
    await pumpTv(t);
    await pastSplash(t);
    runs.clear();
    for (final k in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.select,
    ]) {
      await t.sendKeyEvent(k);
    }
    expect(runs, [
      contains('chikuuTurnBy(-1)'),
      contains('chikuuTurnBy(1)'),
      contains('chikuuZoom(1.25)'),
      contains('chikuuZoom(0.8)'),
      contains("chikuuMood('hello')"),
      contains('chikuuSay()'),
    ]);
    expect(runs.every((r) => r.startsWith('surya: ')), isTrue);
    await t.pump(const Duration(seconds: 3));
    expect(runs.last, contains("chikuuMood('neutral')"), reason: 'calms down after hello');
  });
}
