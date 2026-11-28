// The stage contract. A renderer draws the friend(s) from a [StageModel] and
// never talks to the network. To swap in 3D later, implement
// [FriendRenderer] (for example with a GLB view) and pass it to [Stage].
// Scenes, cards and captions stay the same.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import 'stage_model.dart';
import 'scenes.dart';

/// Draws one friend. Must read only [model] (pose/mouth/listening/react).
abstract class FriendRenderer {
  const FriendRenderer();
  Widget build(BuildContext context, StageModel model, String actor);
}

class Stage extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  final Map<String, Word> words;
  final void Function(String wordId) onTap;
  const Stage({super.key, required this.model, required this.friend, required this.words, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final scene = switch (model.scene) {
          SceneName.waiting => WaitingScene(model: model, friend: friend),
          SceneName.goodnight => GoodnightScene(model: model, friend: friend),
          SceneName.summary => SummaryScene(model: model, friend: friend, words: words),
          SceneName.twoChoice => TwoChoiceScene(model: model, friend: friend, words: words, onTap: onTap),
          _ => RoomScene(model: model, friend: friend, words: words),
        };
        return AnimatedSwitcher(duration: const Duration(milliseconds: 400), child: KeyedSubtree(key: ValueKey(model.scene), child: scene));
      },
    );
  }
}
