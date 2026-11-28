// Watchdog (LLD 17): no packet for 5 s -> waiting; 2 min -> goodnight, then
// a dim idle screen. Any packet wakes it.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';

import 'link_server.dart';
import 'stage/stage_model.dart';

class Watchdog {
  final LinkServer link;
  final StageModel stage;
  Timer? _timer;
  Watchdog(this.link, this.stage);

  void start() {
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _check());
  }

  void _check() {
    if (stage.scene == SceneName.pairing) return;
    final quiet = stage.nowMs - link.lastPacketMs;
    if (quiet >= 120000) {
      if (stage.scene != SceneName.goodnight) stage.setScene(SceneName.goodnight);
    } else if (quiet >= 5000) {
      if (stage.scene != SceneName.waiting && stage.scene != SceneName.goodnight) stage.setScene(SceneName.waiting);
    }
  }

  void stop() => _timer?.cancel();
}
