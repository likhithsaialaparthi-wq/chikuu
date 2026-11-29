// TV scenes (LLD 17): tv-room/card, two-choice, waiting, summary, goodnight,
// in the phone kid side's look: cream screen, wavy title band, the friend on
// the left (drawn by FriendLayer, see stage.dart), a speech bubble with what
// the friend says and the cards on the right.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../ui/tv_theme.dart';
import 'stage.dart';
import 'stage_layout.dart';
import 'stage_model.dart';

const _emoji = {
  'mango': '🥭', 'banana': '🍌', 'apple': '🍎', 'grapes': '🍇', 'guava': '🍐',
  'elephant': '🐘', 'cat': '🐱', 'dog': '🐶', 'cow': '🐄', 'bird': '🐦', 'fish': '🐟', 'monkey': '🐒',
};

String _wordText(Map<String, Word> words, String id, String? lang) {
  final w = words[id];
  if (w == null) return id;
  return w.displayFor(lang ?? 'te');
}

String? _langOf(StageModel m) => m.caption?.lang;

/// Soft wave along the bottom of the title band (as on the phone).
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..lineTo(0, s.height * 0.88)
    ..quadraticBezierTo(s.width * 0.25, s.height, s.width * 0.5, s.height * 0.91)
    ..quadraticBezierTo(s.width * 0.75, s.height * 0.81, s.width, s.height * 0.93)
    ..lineTo(s.width, 0)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}

/// The cream screen with the wavy orange title band across the top.
class _Cream extends StatelessWidget {
  final StageLayout layout;
  final Widget child;
  final List<Widget> trailing;

  /// The lesson title (null: "Chikuu").
  final String? title;
  const _Cream({required this.layout, required this.child, this.trailing = const [], this.title});
  @override
  Widget build(BuildContext context) {
    final l = layout;
    return ColoredBox(
      color: C.pBg,
      child: Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: l.band,
          child: ClipPath(
            clipper: _WaveClipper(),
            child: Container(
              color: C.orange,
              padding: EdgeInsets.fromLTRB(l.pad, 0, l.pad, l.band * 0.16),
              child: Row(children: [
                // the lesson title from the phone (Scene.title), else the app name
                Expanded(child: Text(title ?? 'Chikuu', maxLines: 1, overflow: TextOverflow.ellipsis, style: headStyle(size: 64, scale: l.s, color: C.pCard))),
                ...trailing,
              ]),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

class WordCardTv extends StatelessWidget {
  final Map<String, Word> words;
  final String id;
  final String? lang;
  final bool focus;
  final bool speaking;
  final double size;
  const WordCardTv({super.key, required this.words, required this.id, this.lang, this.focus = false, this.speaking = false, this.size = 380});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: size,
      padding: EdgeInsets.all(size * 0.06),
      decoration: cardBox(
        radius: size * 0.1,
        line: focus ? C.orange : C.pLine,
        lineWidth: focus ? size * 0.03 : size * 0.012,
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_emoji[id] ?? '⭐', style: TextStyle(fontSize: size * 0.40)),
        SizedBox(height: size * 0.02),
        FittedBox(
          child: Text(_wordText(words, id, lang),
              // highlighted while spoken
              style: headStyle(size: size * 0.15, color: speaking ? C.orange : C.pInk)),
        ),
      ]),
    );
  }
}

/// Every friend on stage ([StageModel.actors]) side by side in fixed slots;
/// the speaker is drawn last (in front) and full size, the others a little
/// smaller beside it. Used when the stage has no 3D friends.
class FriendGroup extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  const FriendGroup({super.key, required this.model, required this.friend});

  @override
  Widget build(BuildContext context) {
    final ids = model.actors;
    if (ids.isEmpty) return const SizedBox.shrink();
    if (ids.length == 1) return friend.build(context, model, ids.first);
    final speaker = model.speaker;
    final order = [for (final id in ids) if (id != speaker) id, ?speaker];
    return LayoutBuilder(builder: (context, c) {
      // slots overlap by a quarter so the friends stand close together
      final slot = c.maxWidth / (ids.length * 0.75 + 0.25);
      return Stack(children: [
        for (final id in order)
          Positioned(
            key: ValueKey(id),
            left: ids.indexOf(id) * slot * 0.75,
            width: slot,
            top: 0,
            bottom: 0,
            child: AnimatedScale(
              scale: id == speaker ? 1 : 0.82,
              alignment: Alignment.bottomCenter,
              duration: const Duration(milliseconds: 250),
              child: friend.build(context, model, id),
            ),
          ),
      ]);
    });
  }
}

/// "A", "A and B", "A, B and C" (for English text).
String _names(StageModel m) {
  final n = [for (final id in m.actors) m.registry.byId(id)?.name('en') ?? id];
  if (n.length < 2) return n.join();
  return '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
}

/// A white speech bubble with a tail on its left, pointing at the friend.
/// Longer text gets smaller type and scrolls inside the bubble.
class SpeechBubble extends StatelessWidget {
  final String text;
  final double scale;
  const SpeechBubble(this.text, {super.key, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final n = text.length;
    final size = n <= 40 ? 56.0 : (n <= 90 ? 46.0 : 38.0);
    final s = scale;
    return CustomPaint(
      painter: _BubblePainter(s),
      child: Padding(
        padding: EdgeInsets.fromLTRB(56 * s, 24 * s, 36 * s, 24 * s),
        child: SingleChildScrollView(child: Text(text, style: headStyle(size: size, scale: s))),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  final double s;
  _BubblePainter(this.s);
  @override
  void paint(Canvas canvas, Size size) {
    final tail = 26 * s, r = 44 * s;
    final body = RRect.fromLTRBR(tail, 0, size.width, size.height, Radius.circular(r));
    final mid = size.height * 0.55;
    final path = Path()
      ..addRRect(body)
      ..moveTo(tail + 1, mid - 22 * s)
      ..lineTo(0, mid + 12 * s)
      ..lineTo(tail + 1, mid + 12 * s)
      ..close();
    canvas.drawShadow(path, C.shadow, 8 * s, false);
    canvas.drawPath(path, Paint()..color = C.pCard);
    canvas.drawRRect(
      body,
      Paint()
        ..color = C.pLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 * s,
    );
  }

  @override
  bool shouldRepaint(_BubblePainter old) => old.s != s;
}

/// The right side of a lesson scene: what the friend says on top, [child] below.
class _LessonRight extends StatelessWidget {
  final StageModel model;
  final StageLayout layout;
  final Widget child;
  const _LessonRight({required this.model, required this.layout, required this.child});
  @override
  Widget build(BuildContext context) {
    final r = layout.right;
    final c = model.caption;
    final say = c == null || model.paused ? '' : model.registry.render(c.text, c.lang);
    return Stack(children: [
      Positioned.fromRect(
        rect: r,
        child: Column(children: [
          // the bubble's lower edge sits about level with the friend's face
          SizedBox(
            height: r.height * 0.40,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: AnimatedOpacity(
                opacity: say.isEmpty ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: say.isEmpty ? const SizedBox.shrink() : SpeechBubble(say, key: const ValueKey('speech-bubble'), scale: layout.s),
              ),
            ),
          ),
          SizedBox(height: layout.pad / 2),
          Expanded(child: child),
        ]),
      ),
    ]);
  }
}

class RoomScene extends StatelessWidget {
  final StageModel model;
  final Map<String, Word> words;
  final StageLayout layout;
  const RoomScene({super.key, required this.model, required this.words, required this.layout});

  @override
  Widget build(BuildContext context) {
    final card = model.cardShow;
    final s = layout.s;
    return _Cream(
      title: model.title,
      layout: layout,
      trailing: [
        if (model.listening) _ListeningBadge(level: model.level, scale: s),
        if (model.paused) Padding(padding: EdgeInsets.only(left: 24 * s), child: Icon(Icons.pause_circle, size: 90 * s, color: C.pCard)),
      ],
      child: _LessonRight(
        model: model,
        layout: layout,
        child: card == null
            ? const SizedBox.shrink()
            : LayoutBuilder(builder: (context, c) {
                final size = (c.maxWidth * 0.7).clamp(0.0, c.maxHeight / 0.82);
                return Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(card),
                      tween: Tween(begin: 0.6, end: 1),
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.elasticOut,
                      builder: (_, k, child) => Transform.scale(scale: k, child: child),
                      child: WordCardTv(
                          words: words, id: card, lang: _langOf(model), speaking: model.mouthTimeMs() != null, size: size),
                    ),
                  ),
                );
              }),
      ),
    );
  }
}

class _ListeningBadge extends StatelessWidget {
  final double level;
  final double scale;
  const _ListeningBadge({required this.level, required this.scale});
  @override
  Widget build(BuildContext context) {
    final s = scale;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 24 * s, vertical: 12 * s),
      decoration: BoxDecoration(color: C.pCard, borderRadius: BorderRadius.circular(40 * s)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.hearing, size: 40 * s, color: C.grape),
        SizedBox(width: 12 * s),
        for (var i = 0; i < 5; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            width: 10 * s,
            height: (12 + 40 * (level * (1 - (i - 2).abs() * 0.25)).clamp(0.0, 1.0)) * s,
            margin: EdgeInsets.symmetric(horizontal: 3 * s),
            decoration: BoxDecoration(color: C.grape, borderRadius: BorderRadius.circular(5 * s)),
          ),
      ]),
    );
  }
}

class TwoChoiceScene extends StatelessWidget {
  final StageModel model;
  final Map<String, Word> words;
  final void Function(String) onTap;
  final StageLayout layout;
  const TwoChoiceScene({super.key, required this.model, required this.words, required this.onTap, required this.layout});

  @override
  Widget build(BuildContext context) {
    final ch = model.choices ?? const [];
    return _Cream(
      title: model.title,
      layout: layout,
      child: _LessonRight(
        model: model,
        layout: layout,
        child: ch.isEmpty
            ? const SizedBox.shrink()
            : LayoutBuilder(builder: (context, c) {
                final gap = layout.pad;
                final col = (c.maxWidth - gap * (ch.length - 1)) / ch.length;
                final size = (col * 0.92).clamp(0.0, c.maxHeight / 0.82);
                return Row(children: [
                  for (var i = 0; i < ch.length; i++) ...[
                    if (i > 0) SizedBox(width: gap),
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: GestureDetector(
                            onTap: () => onTap(ch[i]),
                            child: WordCardTv(words: words, id: ch[i], lang: _langOf(model), focus: i == model.choiceFocus, size: size),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]);
              }),
      ),
    );
  }
}

class WaitingScene extends StatelessWidget {
  final StageModel model;
  final StageLayout layout;
  const WaitingScene({super.key, required this.model, required this.layout});
  @override
  Widget build(BuildContext context) => _Cream(
        title: model.title,
        layout: layout,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(layout.pad, 0, layout.pad, 44 * layout.s),
            child: Text(
                model.actors.isEmpty
                    ? 'Waiting for the phone…'
                    : '${_names(model)} ${model.actors.length > 1 ? 'are' : 'is'} waiting for the phone…',
                textAlign: TextAlign.center,
                maxLines: 2,
                style: headStyle(size: 48, scale: layout.s)),
          ),
        ),
      );
}

class SummaryScene extends StatelessWidget {
  final StageModel model;
  final Map<String, Word> words;
  final StageLayout layout;
  const SummaryScene({super.key, required this.model, required this.words, required this.layout});
  @override
  Widget build(BuildContext context) {
    final r = layout.right;
    final s = layout.s;
    return _Cream(
      title: model.title,
      layout: layout,
      child: Stack(children: [
        Positioned.fromRect(
          rect: r,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                width: r.width,
                padding: EdgeInsets.all(40 * s),
                decoration: cardBox(radius: 44 * s, lineWidth: 4 * s),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('⭐ Well done! ⭐', textAlign: TextAlign.center, style: headStyle(size: 68, scale: s, color: C.green)),
                  SizedBox(height: 24 * s),
                  Wrap(spacing: 28 * s, runSpacing: 20 * s, alignment: WrapAlignment.center, children: [
                    for (final id in model.shownCards)
                      Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_emoji[id] ?? '⭐', style: TextStyle(fontSize: 96 * s)),
                        Text(_wordText(words, id, _langOf(model)), style: headStyle(size: 36, scale: s)),
                      ]),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class GoodnightScene extends StatelessWidget {
  final StageModel model;
  final StageLayout layout;
  const GoodnightScene({super.key, required this.model, required this.layout});
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: C.pInk,
        child: Stack(children: [
          for (final p in const [Offset(0.1, 0.1), Offset(0.3, 0.2), Offset(0.7, 0.08), Offset(0.85, 0.25), Offset(0.55, 0.15)])
            Positioned(
              left: layout.w * p.dx,
              top: layout.h * p.dy,
              child: Text('✦', style: TextStyle(fontSize: 40 * layout.s, color: C.sun)),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: 44 * layout.s),
              child: Text('శుభరాత్రి · शुभ रात्रि · Good night', style: headStyle(size: 48, scale: layout.s, color: C.pBg)),
            ),
          ),
        ]),
      );
}
