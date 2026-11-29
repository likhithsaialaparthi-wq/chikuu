// TV scenes (LLD 17): tv-room/card, two-choice, waiting, summary, goodnight.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import 'stage.dart';
import 'stage_model.dart';

const _emoji = {
  'mango': '🥭', 'banana': '🍌', 'apple': '🍎', 'grapes': '🍇', 'guava': '🍐',
  'elephant': '🐘', 'cat': '🐱', 'dog': '🐶', 'cow': '🐄', 'bird': '🐦', 'fish': '🐟', 'monkey': '🐒',
};

const _ink = Color(0xFF2B1B4A);

String _wordText(Map<String, Word> words, String id, String? lang) {
  final w = words[id];
  if (w == null) return id;
  return w.displayFor(lang ?? 'te');
}

class _Room extends StatelessWidget {
  final Widget child;
  final bool dim;
  const _Room({required this.child, this.dim = false});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dim
              ? const [Color(0xFF141B3A), Color(0xFF0B0F24)]
              : const [Color(0xFFFFE9B8), Color(0xFFFFD27A), Color(0xFFE8A85C)],
          stops: dim ? null : const [0, 0.72, 1],
        ),
      ),
      child: child,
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(36),
        border: Border.all(color: focus ? const Color(0xFF3BB273) : const Color(0xFFFF8A1F), width: focus ? 14 : 8),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 30, offset: Offset(0, 10))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_emoji[id] ?? '⭐', style: TextStyle(fontSize: size * 0.42)),
        const SizedBox(height: 8),
        FittedBox(
          child: Text(_wordText(words, id, lang),
              style: TextStyle(
                fontSize: size * 0.17,
                fontWeight: FontWeight.w800,
                color: speaking ? const Color(0xFFFF8A1F) : _ink, // highlighted while spoken
              )),
        ),
      ]),
    );
  }
}

String? _langOf(StageModel m) => m.caption?.lang;

/// Every friend on stage ([StageModel.actors]) side by side in fixed slots;
/// the speaker is drawn last (in front) and full size, the others a little
/// smaller beside it.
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

class _Caption extends StatelessWidget {
  final StageModel model;
  const _Caption({required this.model});
  @override
  Widget build(BuildContext context) {
    final c = model.caption;
    final speaking = model.mouthTimeMs() != null;
    return AnimatedOpacity(
      opacity: c != null && speaking ? 1 : 0.0,
      duration: const Duration(milliseconds: 200),
      child: Container(
        margin: const EdgeInsets.only(bottom: 36),
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(40)),
        child: Text(c == null ? '' : model.registry.render(c.text, c.lang), style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: _ink)),
      ),
    );
  }
}

class RoomScene extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  final Map<String, Word> words;
  const RoomScene({super.key, required this.model, required this.friend, required this.words});

  @override
  Widget build(BuildContext context) {
    final card = model.cardShow;
    return _Room(
      child: Stack(children: [
        Positioned(
          left: 0,
          right: card == null ? 0 : null,
          width: card == null ? null : MediaQuery.of(context).size.width * 0.5,
          top: 40,
          bottom: 60,
          child: FriendGroup(model: model, friend: friend),
        ),
        if (card != null)
          Positioned(
            right: 80,
            top: 0,
            bottom: 0,
            child: Center(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(card),
                tween: Tween(begin: 0.6, end: 1),
                duration: const Duration(milliseconds: 380),
                curve: Curves.elasticOut,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: WordCardTv(words: words, id: card, lang: _langOf(model), speaking: model.mouthTimeMs() != null),
              ),
            ),
          ),
        if (model.listening)
          Positioned(
            left: 60,
            top: 40,
            child: _ListeningBadge(level: model.level),
          ),
        if (model.paused)
          const Positioned(
            right: 50,
            top: 40,
            child: Icon(Icons.pause_circle, size: 90, color: Colors.white),
          ),
        Align(alignment: Alignment.bottomCenter, child: _Caption(model: model)),
      ]),
    );
  }
}

class _ListeningBadge extends StatelessWidget {
  final double level;
  const _ListeningBadge({required this.level});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(40)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.hearing, size: 40, color: Color(0xFF7B5CFF)),
          const SizedBox(width: 12),
          for (var i = 0; i < 5; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 80),
              width: 10,
              height: 12 + 40 * (level * (1 - (i - 2).abs() * 0.25)).clamp(0.0, 1.0),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(color: const Color(0xFF7B5CFF), borderRadius: BorderRadius.circular(5)),
            ),
        ]),
      );
}

class TwoChoiceScene extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  final Map<String, Word> words;
  final void Function(String) onTap;
  const TwoChoiceScene({super.key, required this.model, required this.friend, required this.words, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ch = model.choices ?? const [];
    return _Room(
      child: Stack(children: [
        Positioned(left: 0, top: 120, bottom: 60, width: MediaQuery.of(context).size.width * 0.3,
            child: FriendGroup(model: model, friend: friend)),
        Positioned.fill(
          left: MediaQuery.of(context).size.width * 0.28,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (var i = 0; i < ch.length; i++)
              GestureDetector(
                onTap: () => onTap(ch[i]),
                child: WordCardTv(words: words, id: ch[i], lang: _langOf(model), focus: i == model.choiceFocus, size: 340),
              ),
          ]),
        ),
        Align(alignment: Alignment.bottomCenter, child: _Caption(model: model)),
      ]),
    );
  }
}

class WaitingScene extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  const WaitingScene({super.key, required this.model, required this.friend});
  @override
  Widget build(BuildContext context) => _Room(
        child: Column(children: [
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 40), child: FriendGroup(model: model, friend: friend))),
          Padding(
            padding: const EdgeInsets.only(bottom: 50),
            child: Text(
                model.actors.isEmpty
                    ? 'Waiting for the phone…'
                    : '${_names(model)} ${model.actors.length > 1 ? 'are' : 'is'} waiting for the phone…',
                style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w700, color: _ink)),
          ),
        ]),
      );
}

class SummaryScene extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  final Map<String, Word> words;
  const SummaryScene({super.key, required this.model, required this.friend, required this.words});
  @override
  Widget build(BuildContext context) => _Room(
        child: Row(children: [
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.all(40), child: FriendGroup(model: model, friend: friend))),
          Expanded(
            flex: 3,
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(color: const Color(0xFF2E5E4E), borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFF8B5A2B), width: 16)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('⭐ Well done! ⭐', style: TextStyle(fontSize: 52, color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 20),
                  Wrap(spacing: 16, runSpacing: 16, children: [
                    for (final id in model.shownCards)
                      Column(children: [
                        Text(_emoji[id] ?? '⭐', style: const TextStyle(fontSize: 80)),
                        Text(_wordText(words, id, _langOf(model)), style: const TextStyle(fontSize: 30, color: Colors.white)),
                      ]),
                  ]),
                ]),
              ),
            ),
          ),
        ]),
      );
}

class GoodnightScene extends StatelessWidget {
  final StageModel model;
  final FriendRenderer friend;
  const GoodnightScene({super.key, required this.model, required this.friend});
  @override
  Widget build(BuildContext context) => _Room(
        dim: true,
        child: Stack(children: [
          for (final p in const [Offset(0.1, 0.1), Offset(0.3, 0.2), Offset(0.7, 0.08), Offset(0.85, 0.25), Offset(0.55, 0.15)])
            Positioned(
              left: MediaQuery.of(context).size.width * p.dx,
              top: MediaQuery.of(context).size.height * p.dy,
              child: const Text('✦', style: TextStyle(fontSize: 34, color: Color(0xFFFFF3B0))),
            ),
          Positioned.fill(
            top: 80,
            child: Opacity(opacity: 0.85, child: FriendGroup(model: model, friend: friend)),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: 40),
              child: Text('శుభరాత్రి · शुभ रात्रि · Good night', style: TextStyle(fontSize: 40, color: Color(0xFFFFF3B0))),
            ),
          ),
        ]),
      );
}
