// Start animation shared by the phone and the TV (no button).
// The picture shows straight away; a slow gentle zoom, soft sparkles, a
// "Namaste!" (first open) or "Welcome back!" title in the child's language
// drawn in the sky, then a soft fade that reveals the app underneath.
// A tap skips it. With the device's reduce-motion setting on: no zoom or
// sparkles, only the fades.
import 'dart:math' as math;

import 'package:flutter/material.dart';

const kSplashCream = Color(0xFFFFF4E3);

/// "Namaste!" (first open) or "Welcome back!" in the child's language (English fallback).
/// The te/hi/kn texts still need a native speaker's check.
String splashTitle(String lang, {bool welcomeBack = false}) => welcomeBack
    ? const {
          'te': 'మళ్ళీ స్వాగతం!',
          'hi': 'फिर से स्वागत है!',
          'kn': 'ಮರಳಿ ಸ್ವಾಗತ!',
          'en': 'Welcome back!',
        }[lang] ??
        'Welcome back!'
    : const {
          'te': 'నమస్తే!',
          'hi': 'नमस्ते!',
          'kn': 'ನಮಸ್ತೆ!',
          'en': 'Namaste!',
        }[lang] ??
        'Namaste!';

/// Shows [child] with the splash on top until it has played once.
class SplashGate extends StatefulWidget {
  final Widget child;
  final ImageProvider image;
  final String lang;
  final Duration duration;
  const SplashGate({super.key, required this.child, required this.image, required this.lang, this.duration = const Duration(milliseconds: 3200), this.welcomeBack = false});

  /// Title says "Welcome back!" instead of "Namaste!".
  final bool welcomeBack;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      if (!_done)
        Splash(image: widget.image, lang: widget.lang, duration: widget.duration, welcomeBack: widget.welcomeBack, onDone: () => setState(() => _done = true)),
    ]);
  }
}

class Splash extends StatefulWidget {
  final ImageProvider image;
  final String lang;
  final Duration duration;
  final VoidCallback onDone;
  const Splash({super.key, required this.image, required this.lang, required this.onDone, this.duration = const Duration(milliseconds: 3200), this.welcomeBack = false});
  final bool welcomeBack;

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  /// The last 15% is the fade-out; a tap jumps there.
  static const _outStart = 0.85;

  void _skip() {
    if (_c.value < _outStart) {
      _c.value = _outStart;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Its own Material: the splash sits above the app's Scaffold, and text with no
    // Material ancestor is drawn with Flutter's yellow "missing style" underline.
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
      key: const Key('splash'),
      behavior: HitTestBehavior.opaque,
      onTap: _skip,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          const fadeIn = 1.0; // the picture shows straight away (no fade from cream)
          final fadeOut = 1 - Curves.easeIn.transform(_seg(t, _outStart, 1)); // reveal the app
          final zoom = calm ? 1.0 : 1.0 + 0.06 * Curves.easeInOut.transform(t);
          final title = Curves.easeOut.transform(_seg(t, 0.25, 0.45));
          return Opacity(
            opacity: fadeOut,
            child: ColoredBox(
              color: kSplashCream,
              child: Stack(fit: StackFit.expand, children: [
                Opacity(
                  opacity: fadeIn,
                  child: ClipRect(
                    child: Transform.scale(
                      scale: zoom,
                      child: Image(image: widget.image, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
                  ),
                ),
                if (!calm) IgnorePointer(child: CustomPaint(painter: _Sparkles(t, fadeIn))),
                Align(
                  alignment: const Alignment(0, -0.78), // the calm sky at the top
                  child: Opacity(
                    opacity: title * fadeIn,
                    child: Transform.translate(
                      offset: Offset(0, calm ? 0 : 12 * (1 - title)),
                      child: Text(
                        splashTitle(widget.lang, welcomeBack: widget.welcomeBack),
                        key: const Key('splash-title'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: MediaQuery.sizeOf(context).shortestSide * 0.13,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF7A3E12),
                          shadows: const [Shadow(color: Color(0xCCFFF4E3), blurRadius: 18)],
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
      ),
    );
  }
}

/// A few soft four-point sparkles drifting up and twinkling.
class _Sparkles extends CustomPainter {
  final double t, alpha;
  _Sparkles(this.t, this.alpha);

  static final List<List<double>> _seeds = () {
    final r = math.Random(7);
    return List.generate(14, (_) => [r.nextDouble(), r.nextDouble(), r.nextDouble(), 0.6 + r.nextDouble() * 0.8]);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide;
    for (final s in _seeds) {
      final x = s[0] * size.width + math.sin((t * 2 + s[2]) * math.pi) * unit * 0.02;
      final y = (s[1] - t * 0.08 * s[3]) * size.height;
      final tw = 0.5 + 0.5 * math.sin((t * 6 * s[3] + s[2] * 2) * math.pi);
      final r = unit * 0.012 * s[3] * (0.6 + 0.4 * tw);
      final paint = Paint()
        ..color = Color.fromRGBO(255, 248, 220, alpha * (0.35 + 0.65 * tw))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.4);
      final path = Path()
        ..moveTo(x, y - r * 2)
        ..quadraticBezierTo(x, y, x + r * 2, y)
        ..quadraticBezierTo(x, y, x, y + r * 2)
        ..quadraticBezierTo(x, y, x - r * 2, y)
        ..quadraticBezierTo(x, y, x, y - r * 2)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_Sparkles old) => old.t != t || old.alpha != alpha;
}
