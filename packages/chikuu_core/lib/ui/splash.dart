// Start animation shared by the phone and the TV (no button).
// A cream sky with a turning sun (Surya's side), a crescent moon (Vennela's
// side) and two clouds. Surya and Vennela hop in from the bottom corners in
// three shrinking arcs, land side by side, wave hello, then cheer; the
// "Chikuu" letters drop in one by one. Then a soft fade shows the app.
// The bunnies are made from their Gemini pose pictures, bundled as frames
// (assets/splash/<friend>_<clip>/NN.webp, 15 fps) so it works offline.
// A tap or a remote's OK (Select/Enter) skips to the fade. With the device's reduce-motion setting on: the
// bunnies stand still in place and only the fades play.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const kSplashCream = Color(0xFFFFF4E0);

const _fps = 15.0;
const _helloFrames = 36, _cheerFrames = 35;

/// Width / height of each friend's frames.
const _aspect = {'surya': 0.7568, 'vennela': 0.71};

String _frame(String friend, String clip, int i) =>
    'packages/chikuu_core/assets/splash/${friend}_$clip/${i.toString().padLeft(2, '0')}.webp';

const _letters = [
  ('C', Color(0xFFE0453A)),
  ('h', Color(0xFFF28B30)),
  ('i', Color(0xFFE8B21F)),
  ('k', Color(0xFF4DB37E)),
  ('u', Color(0xFF3E9BD6)),
  ('u', Color(0xFF9B7BDB)),
];

/// Seconds: when the letters start dropping, and each one's delay and fall.
const _lettersAt = 2.4, _letterStep = 0.08, _letterFall = 0.8;

/// Seconds: Vennela starts after Surya; the hops, landings, hello and cheer follow.
const _suryaDelay = 0.1, _vennelaDelay = 0.35;
const _hopDurs = [0.55, 0.45, 0.38], _land = 0.12;
const _hopsEnd = 0.55 + 0.45 + 0.38 + 3 * _land;
const _helloLen = _helloFrames / _fps, _cheerLen = _cheerFrames / _fps;

/// The animation ends when Vennela's cheer has played, plus a short hold and the fade.
const _hold = 0.3, _fade = 0.5;
const _playEnd = _vennelaDelay + _hopsEnd + _helloLen + _cheerLen;
const kSplashDuration = Duration(milliseconds: ((_playEnd + _hold + _fade) * 1000) ~/ 1);

/// Shows [child] with the splash on top until it has played once.
class SplashGate extends StatefulWidget {
  final Widget child;

  /// false: show [child] straight away (the TV web page shows its pairing code first).
  final bool play;
  const SplashGate({super.key, required this.child, this.play = true});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  late bool _done = !widget.play;

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      if (!_done) Splash(onDone: () => setState(() => _done = true)),
    ]);
  }
}

class Splash extends StatefulWidget {
  final VoidCallback onDone;
  const Splash({super.key, required this.onDone});

  /// True while a splash is on screen (the remote's OK then only skips it).
  static bool get showing => _showing > 0;
  static int _showing = 0;

  @override
  State<Splash> createState() => _SplashState();
}

class _SplashState extends State<Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: kSplashDuration)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  static final double _total = kSplashDuration.inMilliseconds / 1000;
  static final double _outStart = (_total - _fade) / _total;

  /// Frames asked to decode ahead of time (each once).
  final Set<String> _warm = {};

  @override
  void initState() {
    super.initState();
    _c; // starts the clock now, not on first layout
    Splash._showing++;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  /// A remote's OK skips (the app ignores OK while [Splash.showing], so it does not also act on the stage).
  bool _onKey(KeyEvent e) {
    final k = e.logicalKey;
    if (e is KeyDownEvent &&
        (k == LogicalKeyboardKey.select ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter ||
            k == LogicalKeyboardKey.gameButtonA)) {
      _skip();
    }
    return false;
  }

  void _skip() {
    if (_c.value < _outStart) {
      _c.value = _outStart;
      _c.forward();
    }
  }

  /// Decodes the next few frames before they are needed, so none is drawn late.
  void _ahead(_Bunny b) {
    final list = <String>[
      for (var k = 0; k < 4; k++)
        if (b.clip == 'hello') _frame(b.friend, 'hello', math.min(b.fi + k, _helloFrames - 1)) else _frame(b.friend, 'cheer', math.min(b.fi + k, _cheerFrames - 1)),
      if (b.clip == 'hello' && b.fi > _helloFrames - 6) _frame(b.friend, 'cheer', 0),
    ];
    for (final f in list) {
      if (_warm.add(f)) precacheImage(AssetImage(f), context, onError: (_, _) {});
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    Splash._showing--;
    _c.dispose();
    // Free the decoded frames: they are only shown once.
    for (final f in _warm) {
      AssetImage(f).evict();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        key: const Key('splash'),
        behavior: HitTestBehavior.opaque,
        onTap: _skip,
        child: LayoutBuilder(builder: (context, box) {
          final size = box.biggest;
          return AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value * _total;
              final fadeOut = 1 - Curves.easeIn.transform(((t - (_total - _fade)) / _fade).clamp(0.0, 1.0));
              final surya = _Bunny.at(calm ? _total : t, 'surya', -1, _suryaDelay, size);
              final vennela = _Bunny.at(calm ? _total : t, 'vennela', 1, _vennelaDelay, size);
              for (final b in [surya, vennela]) {
                if (b != null) _ahead(b);
              }
              return Opacity(
                opacity: fadeOut,
                child: ColoredBox(
                  color: kSplashCream,
                  child: Stack(fit: StackFit.expand, children: [
                    IgnorePointer(child: CustomPaint(painter: _Sky(calm ? 0 : t))),
                    _title(size, calm ? _total : t),
                    IgnorePointer(child: CustomPaint(painter: _Shadows([surya, vennela]))),
                    // Vennela first: Surya is drawn on top while both are in the air.
                    if (vennela != null) vennela.widget(),
                    if (surya != null) surya.widget(),
                  ]),
                ),
              );
            },
          );
        }),
      ),
    );
  }

  Widget _title(Size size, double t) {
    final vmin = size.shortestSide / 100;
    final fontSize = math.min(15 * vmin, 120.0);
    const drop = Cubic(0.3, 1.7, 0.5, 1);
    return Positioned(
      left: 0,
      right: 0,
      top: size.height * 0.09,
      child: Row(
        key: const Key('splash-title'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _letters.length; i++)
            () {
              final p = ((t - _lettersAt - i * _letterStep) / _letterFall).clamp(0.0, 1.0);
              final e = drop.transform(p);
              return Opacity(
                opacity: p.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, -60 * (1 - e)),
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * e,
                    child: Text(_letters[i].$1,
                        style: TextStyle(fontSize: fontSize, height: 1, fontWeight: FontWeight.w800, color: _letters[i].$2)),
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// One bunny at one moment: where it is, its squash/stretch and which frame it shows.
class _Bunny {
  final String friend;
  final double x, y, h, sx, sy, rot, air, ground;
  final String clip;
  final int fi;
  const _Bunny(this.friend, this.x, this.y, this.h, this.sx, this.sy, this.rot, this.air, this.ground, this.clip, this.fi);

  double get w => h * _aspect[friend]!;

  /// Hops in from its bottom corner ([side] -1 left, 1 right) in three shrinking arcs,
  /// lands, waves hello, then cheers (with a small jump) and holds the last frame.
  static _Bunny? at(double t, String friend, int side, double delay, Size size) {
    final W = size.width, H = size.height;
    final portrait = H > W;
    // About 20% bigger than the first version (user asked for bigger friends).
    final h = portrait ? math.min(H * 0.6, W * 0.92) : math.min(H * 0.74, W * 0.44);
    final ground = H - (portrait ? H * 0.11 : H * 0.03);
    final fx = W / 2 + side * h * (portrait ? 0.3 : 0.4);
    final sx0 = side < 0 ? -h * 0.5 : W + h * 0.5;
    final hops = [
      Offset(sx0, ground + h * 0.55),
      Offset(W / 2 + side * W * 0.34, ground),
      Offset(W / 2 + side * W * 0.18, ground),
      Offset(fx, ground),
    ];
    final heights = [h * 0.55, h * 0.42, h * 0.26];
    var tt = t - delay;
    if (tt < 0) return null;
    for (var i = 0; i < 3; i++) {
      final d = _hopDurs[i];
      if (tt < d) {
        final p = tt / d, a = hops[i], b = hops[i + 1];
        final air = 4 * heights[i] * p * (1 - p);
        final stretch = math.sin(math.pi * p);
        final rot = -side * (0.28 * (1 - p) - 0.12 * p) * (i == 0 ? 1.4 : 1);
        return _Bunny(friend, a.dx + (b.dx - a.dx) * p, a.dy + (b.dy - a.dy) * p - air, h, 1 - 0.07 * stretch,
            1 + 0.10 * stretch, rot, air, ground, 'hello', 0);
      }
      tt -= d;
      if (tt < _land) {
        final q = math.sin(math.pi * tt / _land);
        final at = hops[i + 1];
        return _Bunny(friend, at.dx, at.dy, h, 1 + 0.12 * q, 1 - 0.16 * q, 0, 0, ground, 'hello', 0);
      }
      tt -= _land;
    }
    if (tt < _helloLen) {
      return _Bunny(friend, fx, ground, h, 1, 1, 0, 0, ground, 'hello', math.min(_helloFrames - 1, (tt * _fps).floor()));
    }
    final c = tt - _helloLen;
    final j = (c / 0.6).clamp(0.0, 1.0);
    final air = c < 0.6 ? 4 * h * 0.12 * j * (1 - j) : 0.0;
    return _Bunny(friend, fx, ground - air, h, 1, 1, 0, air, ground, 'cheer', math.min(_cheerFrames - 1, (c * _fps).floor()));
  }

  Widget widget() {
    final w = this.w;
    return Positioned(
      left: x - w / 2,
      top: y - h,
      width: w,
      height: h,
      child: Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.rotationZ(rot)..scaleByDouble(sx, sy, 1, 1),
        child: Image(
          key: Key('splash-$friend'),
          image: AssetImage(_frame(friend, clip, fi)),
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox(),
        ),
      ),
    );
  }
}

/// Soft floor shadows under the bunnies, smaller while they are in the air.
class _Shadows extends CustomPainter {
  final List<_Bunny?> bunnies;
  _Shadows(this.bunnies);

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in bunnies) {
      if (b == null || b.y > b.ground + 2) continue;
      final k = (1 - b.air / (b.h * 0.6)).clamp(0.35, 1.0);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(b.x, b.ground), width: b.w * 0.64 * k, height: b.h * 0.07 * k),
        Paint()..color = const Color(0xFF7A5A3A).withValues(alpha: 0.18 * k),
      );
    }
  }

  @override
  bool shouldRepaint(_Shadows old) => true;
}

/// The sky: a slowly turning sun top-left, a crescent moon top-right and two clouds.
class _Sky extends CustomPainter {
  final double t;
  _Sky(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final vw = size.width / 100, vh = size.height / 100, vmin = size.shortestSide / 100;
    const gold = Color(0xFFFFC94D);

    // Sun: 11vmin disc with a pale ring and 8 rays, one turn every 18 s.
    final r = 5.5 * vmin;
    final sun = Offset(7 * vw + r, 6 * vh + r);
    canvas.save();
    canvas.translate(sun.dx, sun.dy);
    canvas.rotate(2 * math.pi * (t / 18));
    final ray = Paint()..color = gold;
    for (var i = 0; i < 8; i++) {
      canvas.save();
      canvas.rotate(i * math.pi / 4);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -9.5 * vmin), width: 1.2 * vmin, height: 3 * vmin), Radius.circular(vmin)),
          ray);
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, r + 1.6 * vmin, Paint()..color = const Color(0xFFFFE3A0));
    canvas.drawCircle(Offset.zero, r, Paint()..color = gold);
    canvas.restore();

    // Moon: a 10vmin disc's shadow, offset, minus the disc itself = a crescent.
    final mr = 5 * vmin;
    final mc = Offset(size.width - 8 * vw - mr, 7 * vh + mr);
    canvas.save();
    canvas.translate(mc.dx, mc.dy);
    canvas.rotate(-20 * math.pi / 180);
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: Offset(-2.4 * vmin, 1.5 * vmin), radius: mr)),
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: mr)),
    );
    canvas.drawPath(crescent, Paint()..color = const Color(0xFFFFD86B));
    canvas.restore();

    // Clouds.
    final white = Paint()..color = Colors.white;
    void cloud(double left, double top, double w, double h) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left, top, w, h), Radius.circular(h / 2)), white);
    cloud(24 * vw, 22 * vh, 13 * vmin, 4 * vmin);
    cloud(size.width - 24 * vw - 11 * vmin, 24 * vh, 11 * vmin, 3.4 * vmin);
  }

  @override
  bool shouldRepaint(_Sky old) => old.t != t;
}
