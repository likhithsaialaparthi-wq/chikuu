// Draws any friend from the registry (APP-LIBRARY-SPEC section 10). The actor
// id is looked up in [StageModel.registry]; the pose key picks an art id from
// the friend's `art` map, drawn from `assets/friends/<art id>.png` when that
// file is bundled. Without art, a built-in drawing for the id is used (today
// only Surya2D), else a placeholder: a soft circle with the first letter of
// the friend's name. A new or renamed friend needs no Dart change.
import 'package:flutter/material.dart';

import 'stage.dart';
import 'stage_model.dart';

class FriendRegistryRenderer extends FriendRenderer {
  /// Bundled art files (asset paths under `assets/friends/`).
  final Set<String> artAssets;

  /// Drawings used for a friend id that has no art files yet.
  final Map<String, FriendRenderer> builtIn;

  const FriendRegistryRenderer({this.artAssets = const {}, this.builtIn = const {}});

  static String artPath(String artId) => 'assets/friends/$artId.png';

  @override
  Widget build(BuildContext context, StageModel model, String actor) {
    final f = model.registry.byId(actor);
    if (f != null) {
      final pose = model.poseFor(actor);
      for (final id in [f.art[pose], f.art['neutral']]) {
        if (id != null && artAssets.contains(artPath(id))) {
          return Image.asset(artPath(id), key: ValueKey(id), fit: BoxFit.contain, gaplessPlayback: true);
        }
      }
    }
    final drawing = builtIn[actor];
    if (drawing != null) return drawing.build(context, model, actor);
    return FriendPlaceholder(model: model, actor: actor);
  }
}

/// Stand-in for a friend with no art: a circle in a colour taken from the id,
/// the name's first letter inside and the name underneath.
class FriendPlaceholder extends StatelessWidget {
  final StageModel model;
  final String actor;
  const FriendPlaceholder({super.key, required this.model, required this.actor});

  static Color colorFor(String id) {
    var h = 0;
    for (final c in id.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return HSLColor.fromAHSL(1, (h % 360).toDouble(), 0.6, 0.72).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final name = model.registry.byId(actor)?.name(model.lang) ?? actor;
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    final pose = model.poseFor(actor);
    final speaking = model.mouthTimeFor(actor) != null;
    final color = colorFor(actor);
    final lift = pose == 'cheer' ? -40.0 : 0.0;
    final tilt = model.listening ? 0.06 : (pose == 'thinking' ? -0.06 : 0.0);
    return LayoutBuilder(builder: (context, c) {
      final d = ((c.maxHeight - 64) / 1.08).clamp(16.0, c.maxWidth * 0.9);
      return Column(mainAxisAlignment: MainAxisAlignment.end, children: [
        AnimatedSlide(
          offset: Offset(0, lift / d),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          child: AnimatedRotation(
            turns: tilt / 6.283,
            duration: const Duration(milliseconds: 300),
            child: AnimatedScale(
              scale: speaking ? 1.06 : 1,
              duration: const Duration(milliseconds: 160),
              child: Container(
                width: d,
                height: d,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(color: Colors.white, width: d * 0.04),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 8))],
                ),
                child: Opacity(
                  opacity: pose == 'sleep' ? 0.6 : 1,
                  child: Text(letter,
                      style: TextStyle(fontSize: d * 0.5, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: d * 0.08),
        FittedBox(
          child: Text(name,
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Color(0xFF2B1B4A))),
        ),
      ]);
    });
  }
}
