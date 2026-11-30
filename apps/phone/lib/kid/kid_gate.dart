// The grown-up hand-over before Kid mode when no parent PIN is set: a big
// button a grown-up holds for two seconds (a quick tap does nothing).
import 'package:flutter/material.dart';

import '../app/theme.dart';

/// How long the grown-up holds the hand-over button.
const Duration kGrownUpHold = Duration(seconds: 2);

class GrownUpHoldButton extends StatefulWidget {
  final VoidCallback onDone;
  const GrownUpHoldButton({super.key, required this.onDone});

  @override
  State<GrownUpHoldButton> createState() => _GrownUpHoldButtonState();
}

class _GrownUpHoldButtonState extends State<GrownUpHoldButton> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this, duration: kGrownUpHold)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _let() {
    if (!_hold.isCompleted) _hold.reset(); // letting go early starts again
  }

  @override
  Widget build(BuildContext context) => Center(
        child: Listener(
          onPointerDown: (_) => _hold.forward(),
          onPointerUp: (_) => _let(),
          onPointerCancel: (_) => _let(),
          child: SizedBox(
            width: 180,
            height: 180,
            child: AnimatedBuilder(
              animation: _hold,
              builder: (context, _) => Stack(fit: StackFit.expand, children: [
                CircularProgressIndicator(
                  value: _hold.value,
                  strokeWidth: 10,
                  backgroundColor: C.pLine,
                  color: C.orange,
                ),
                Container(
                  margin: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(color: C.orange, shape: BoxShape.circle),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.touch_app, color: Colors.white, size: 52),
                    Text('Hold', style: headStyle(size: 22, color: Colors.white)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}
