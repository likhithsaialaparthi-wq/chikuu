// 2D Surya: the cut-out master image with pose swaps, breathing, bob, blink,
// a hop on cheer, a lean while listening, and a drawn mouth that opens while
// a cue plays (LLD 4.3 timing; no viseme tracks yet, so the mouth follows a
// syllable-like rhythm). Replaceable by a 3D renderer (see stage.dart).
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'stage.dart';
import 'stage_model.dart';

class Surya2D extends FriendRenderer {
  const Surya2D();

  /// The registry id these drawings belong to (used until final art exists).
  static const id = 'surya';

  @override
  Widget build(BuildContext context, StageModel model, String actor) => _SuryaView(model: model, actor: actor);
}

/// Mouth position in the cut-out image (fractions of width/height), measured
/// on assets/surya/idle.png.
const _mouthX = 0.344, _mouthY = 0.462, _mouthW = 0.09, _mouthH = 0.055;
const _aspect = 441 / 640;

class _SuryaView extends StatefulWidget {
  final StageModel model;
  final String actor;
  const _SuryaView({required this.model, required this.actor});
  @override
  State<_SuryaView> createState() => _SuryaViewState();
}

class _SuryaViewState extends State<_SuryaView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  double _t = 0; // seconds
  double _open = 0; // mouth spring
  int _nextBlinkMs = 2500;
  int _blinkUntil = 0;
  final _rng = Random(7);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      setState(() {
        final dt = d.inMicroseconds / 1e6 - _t;
        _t = d.inMicroseconds / 1e6;
        final target = _mouthTarget();
        // critically-damped-ish glide (~60 ms)
        _open += (target - _open) * (1 - exp(-dt / 0.06));
      });
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  double _mouthTarget() {
    final m = widget.model.mouthTimeFor(widget.actor);
    if (m == null) return 0;
    // syllable rhythm ~ 5 per second with variation; loudness-like envelope
    final s = (sin(m / 1000 * 2 * pi * 4.7) + 1) / 2;
    final s2 = (sin(m / 1000 * 2 * pi * 2.1 + 1.3) + 1) / 2;
    return 0.25 + 0.75 * s * (0.6 + 0.4 * s2);
  }

  String _pose(StageModel m) {
    final now = m.nowMs;
    final r = m.react;
    if (m.scene == SceneName.goodnight) return 'eyesclosed';
    if (r != null && now - r.atMs < 1400 && (r.kind == ReactKind.cheer || r.kind == ReactKind.giggle)) return 'cheer';
    final cue = m.cue;
    if (cue != null && m.mouthTimeFor(widget.actor) != null) {
      if (cue.pose == 'cheer') return 'cheer';
      if (cue.pose == 'wave') return 'wave';
      return 'idle';
    }
    // blink every 2-6 s for 140 ms
    if (now >= _nextBlinkMs) {
      _blinkUntil = now + 140;
      _nextBlinkMs = now + 2000 + _rng.nextInt(4000);
    }
    if (now < _blinkUntil) return 'eyesclosed';
    return 'idle';
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    final pose = _pose(m);
    final now = m.nowMs;
    // always alive: breathing (y-scale 1 ± 0.012 at 0.25 Hz), bob (±4 px at 0.5 Hz)
    final breathe = 1 + 0.012 * sin(_t * 2 * pi * 0.25);
    var bob = 4 * sin(_t * 2 * pi * 0.5);
    var tilt = 0.0;
    final r = m.react;
    if (r != null) {
      final age = (now - r.atMs) / 1000;
      if (r.kind == ReactKind.cheer && age < 0.6) bob -= 60 * sin(age / 0.6 * pi); // hop
      if (r.kind == ReactKind.think && age < 2) tilt = 0.08 * sin(min(age, 0.5) / 0.5 * pi / 2);
      if (r.kind == ReactKind.gasp && age < 0.5) bob -= 20 * sin(age / 0.5 * pi);
    }
    if (m.listening) tilt += 0.05 + 0.04 * m.level; // lean toward the child
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight;
      final w = h * _aspect;
      return Center(
        child: Transform.translate(
          offset: Offset(0, bob),
          child: Transform.rotate(
            angle: tilt,
            alignment: Alignment.bottomCenter,
            child: Transform(
              alignment: Alignment.bottomCenter,
              transform: Matrix4.diagonal3Values(1, breathe, 1),
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(children: [
                  Positioned.fill(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 120),
                      child: Image.asset('assets/surya/$pose.png',
                          key: ValueKey(pose), fit: BoxFit.contain, gaplessPlayback: true, filterQuality: FilterQuality.medium),
                    ),
                  ),
                  if (pose == 'idle' && _open > 0.02)
                    Positioned.fill(child: CustomPaint(painter: _MouthPainter(_open))),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _MouthPainter extends CustomPainter {
  final double open;
  _MouthPainter(this.open);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * _mouthX, cy = size.height * _mouthY;
    final w = size.width * _mouthW * (0.85 + 0.15 * open);
    final h = size.height * _mouthH * open;
    final rect = Rect.fromCenter(center: Offset(cx, cy + h * 0.25), width: w, height: max(2, h));
    final inside = Paint()..color = const Color(0xFF5A1A14);
    final lip = Paint()
      ..color = const Color(0xFF7A2E1F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(1.5, size.width * 0.006);
    final rr = RRect.fromRectXY(rect, w / 2, max(1, h / 2));
    canvas.drawRRect(rr, inside);
    if (open > 0.4) {
      final tongue = Rect.fromCenter(center: Offset(cx, rect.bottom - h * 0.22), width: w * 0.55, height: h * 0.35);
      canvas.drawOval(tongue, Paint()..color = const Color(0xFFD9706A));
    }
    canvas.drawRRect(rr, lip);
  }

  @override
  bool shouldRepaint(_MouthPainter old) => old.open != open;
}
