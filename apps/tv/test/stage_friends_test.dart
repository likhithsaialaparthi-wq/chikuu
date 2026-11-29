// The stage draws every friend from the registry (APP-LIBRARY-SPEC section
// 10): both bundled friends in the room, and a renamed or brand-new friend
// with no code change.
import 'dart:convert';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/stage/friend_registry_renderer.dart';
import 'package:chikuu_tv/stage/stage.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:chikuu_tv/stage/surya_2d.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpStage(WidgetTester t, StageModel model, FriendRenderer friend) async {
  await t.binding.setSurfaceSize(const Size(1920, 1080));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(MaterialApp(home: Stage(model: model, friend: friend, words: const {}, onTap: (_) {})));
  await t.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('tv-room draws both friends of the bundled two-friend registry', (t) async {
    final bundled = FriendRegistry.fromJson(jsonDecode(File('assets/library/characters.json').readAsStringSync()));
    expect(bundled.friends.length, 2);
    final model = StageModel(registry: bundled)..apply(const Scene(SceneName.tvRoom)); // one-friend cast
    expect(model.actors, [for (final f in bundled.friends) f.id]);

    await pumpStage(t, model, const FriendRegistryRenderer(builtIn: {Surya2D.id: Surya2D()}));

    // the friend with built-in drawings uses them; the one without art gets a placeholder
    final drawn = find.byWidgetPredicate(
        (w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName.startsWith('assets/surya/'));
    expect(drawn, findsOneWidget);
    expect(find.byType(FriendPlaceholder), findsOneWidget);
    final other = bundled.friends.firstWhere((f) => f.id != Surya2D.id);
    expect(find.text(other.name('en')), findsOneWidget);
    expect(find.text(other.name('en')[0]), findsOneWidget);
  });

  testWidgets('a renamed and a brand-new friend show their names with no code change', (t) async {
    final reg = FriendRegistry.fromJson({
      'friends': [
        {'id': 'vennela', 'names': {'en': 'Sunny'}},
        {'id': 'tara', 'names': {'en': 'Tara', 'te': 'తార'}},
      ]
    });
    final model = StageModel(registry: reg)..apply(const Scene(SceneName.tvRoom));
    await pumpStage(t, model, const FriendRegistryRenderer());

    expect(find.byType(FriendPlaceholder), findsNWidgets(2));
    for (final s in ['Sunny', 'S', 'Tara', 'T']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }

    // tara speaks: she is the speaker, her name follows the caption language,
    // and the caption's {id} token is rendered
    model.apply(Cue(
        cueId: 'c1', actor: 'tara', lineId: 'l', at: model.nowMs, durMs: 60000, caption: const Caption('{tara}!', 'te')));
    await t.pump(const Duration(milliseconds: 100));
    expect(model.speaker, 'tara');
    expect(find.text('తార'), findsOneWidget);
    expect(find.text('తార!'), findsOneWidget);

    // an actor that is not in the registry falls back to the lead
    model.apply(Cue(cueId: 'c2', actor: 'nobody', lineId: 'l', at: model.nowMs, durMs: 1000));
    expect(model.speaker, 'vennela');
  });

  test('a cast naming two known friends is used as given; an empty friends list keeps the registry', () {
    final reg = FriendRegistry.fromJson({
      'friends': [
        {'id': 'a', 'names': {'en': 'A'}},
        {'id': 'b', 'names': {'en': 'B'}},
        {'id': 'c', 'names': {'en': 'C'}},
      ]
    });
    final model = StageModel(registry: reg)..apply(const Scene(SceneName.tvRoom, cast: ['c', 'a']));
    expect(model.actors, ['c', 'a']);
    model.apply(const Scene(SceneName.tvRoom, cast: ['b']));
    expect(model.actors, ['a', 'b', 'c']);
    model.setRegistry(const FriendRegistry([]));
    expect(model.registry, same(reg));
  });
}
