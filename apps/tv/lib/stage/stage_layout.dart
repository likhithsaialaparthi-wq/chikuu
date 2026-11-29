// Where things go on the landscape stage. Sizes are for a 1920x1080 screen,
// scaled by [s], so 1280x720 (and a 960x540 TV) get the same picture.
import 'dart:ui';

import 'package:chikuu_core/chikuu_core.dart';

import '../ui/tv_theme.dart';

class StageLayout {
  final Size size;
  final String scene;
  const StageLayout(this.size, this.scene);

  double get s => scaleFor(size);
  double get w => size.width;
  double get h => size.height;

  /// The lesson scenes: friend on the left, bubble and cards on the right.
  bool get isLesson => !{SceneName.waiting, SceneName.summary, SceneName.goodnight}.contains(scene);

  /// Height of the wavy title band (none at goodnight).
  double get band => scene == SceneName.goodnight ? 0 : 150 * s;
  double get pad => 48 * s;

  /// Where the friend stands.
  Rect get friend => switch (scene) {
        SceneName.waiting => Rect.fromLTRB(w * 0.25, band, w * 0.75, h - 150 * s),
        SceneName.goodnight => Rect.fromCenter(center: Offset(w / 2, h * 0.45), width: h * 0.62, height: h * 0.62),
        _ => Rect.fromLTRB(pad / 2, band, w * 0.44, h - pad),
      };

  /// The right side: speech bubble, word card, choices, summary board.
  Rect get right => Rect.fromLTRB(w * 0.44 + pad / 2, band, w - pad, h - pad);
}
