// The stage contract. A renderer draws the friend(s) from a [StageModel] and
// never talks to the network. The friend sits in its own layer above the
// scenes ([FriendLayer]), so a scene change moves it instead of rebuilding
// it (a 3D friend's page is not reloaded). Friends with a bundled 3D page
// ([pages3d]) are drawn in 3D; [friend] draws the rest in 2D.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import 'friend_layer.dart';
import 'scenes.dart';
import 'stage_layout.dart';
import 'stage_model.dart';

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

  /// Friend ids with a bundled 3D page (see friend_3d_view.dart). Empty: every friend in 2D.
  final Set<String> pages3d;

  /// Remote keys for the 3D friend (see friend_layer.dart).
  final FriendRemote? remote;
  const Stage(
      {super.key,
      required this.model,
      required this.friend,
      required this.words,
      required this.onTap,
      this.pages3d = const {},
      this.remote});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final layout = StageLayout(box.biggest, model.scene);
        final scene = switch (model.scene) {
          SceneName.waiting => WaitingScene(model: model, layout: layout),
          SceneName.goodnight => GoodnightScene(model: model, layout: layout),
          SceneName.summary => SummaryScene(model: model, words: words, layout: layout),
          SceneName.twoChoice => TwoChoiceScene(model: model, words: words, onTap: onTap, layout: layout),
          _ => RoomScene(model: model, words: words, layout: layout),
        };
        return Stack(children: [
          Positioned.fill(
            child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 400), child: KeyedSubtree(key: ValueKey(model.scene), child: scene)),
          ),
          AnimatedPositioned.fromRect(
            rect: layout.friend,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOut,
            child: FriendLayer(model: model, friend: friend, pages3d: pages3d, layout: layout, remote: remote),
          ),
        ]);
      }),
    );
  }
}
