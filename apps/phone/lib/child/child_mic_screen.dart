// Child-mic screen (LLD 5, 9; 03-screens.html "Repeat after me"): one big
// hold-to-talk button, a small friend, word dots, skip after 10 s, two
// pictures in choice, yes/no in confirm. The button wobbles when the gate is
// closed ("Wait for Surya to finish").
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import 'word_card.dart';

class ChildMicScreen extends StatefulWidget {
  final AppController app;
  final SessionView view;
  const ChildMicScreen({super.key, required this.app, required this.view});
  @override
  State<ChildMicScreen> createState() => _ChildMicScreenState();
}

class _ChildMicScreenState extends State<ChildMicScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _wobble =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  int _lastWobble = 0;
  final _practice = TextEditingController();

  @override
  void didUpdateWidget(covariant ChildMicScreen old) {
    super.didUpdateWidget(old);
    if (widget.view.wobble != _lastWobble) {
      _lastWobble = widget.view.wobble;
      _wobble.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _wobble.dispose();
    super.dispose();
  }

  SessionMachine get m => widget.app.machine;

  void _down() {
    final fake = widget.app.practice;
    if (fake != null) fake.nextUtterance = _practice.text;
    if (widget.view.state == SState.confirm) {
      m.confirmButtonDown();
    } else {
      m.buttonDown();
    }
  }

  void _up() {
    if (widget.view.state == SState.confirm) {
      m.confirmButtonUp();
    } else {
      m.buttonUp();
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final lang = widget.app.sessionLang;
    final w = v.word;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF4DC),
      body: SafeArea(
        child: Column(children: [
          // top bar: friend, dots, pause (parent)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
            child: Row(children: [
              Image.asset('assets/surya.png', height: 56),
              const SizedBox(width: 8),
              Expanded(child: _dots(v)),
              IconButton(
                tooltip: v.state == SState.paused ? 'Resume' : 'Pause',
                icon: Icon(v.state == SState.paused ? Icons.play_circle : Icons.pause_circle, color: C.kidInk, size: 36),
                onPressed: v.state == SState.paused ? m.resumeTapped : m.pauseTapped,
              ),
            ]),
          ),
          if (v.waitingForTv)
            Container(
              width: double.infinity,
              color: C.sky,
              padding: const EdgeInsets.all(8),
              child: const Text('Waiting for the TV…', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          Expanded(child: Center(child: _middle(v, w, lang))),
          if (v.state == SState.listening || v.state == SState.confirm) _micArea(v),
          if (widget.app.practice != null && (v.state == SState.listening || v.state == SState.confirm))
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: TextField(
                controller: _practice,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Practice mode: what the child says (then hold the button)',
                ),
              ),
            ),
          if (v.partialText != null && v.partialText!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('“${v.partialText}”', style: const TextStyle(color: C.pMute, fontStyle: FontStyle.italic)),
            ),
          const SizedBox(height: 12),
        ]),
      ),
    );
  }

  Widget _dots(SessionView v) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < v.wordCount; i++)
            Container(
              width: 14,
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < v.wordIndex ? C.leaf : (i == v.wordIndex ? C.mango : Colors.white),
                border: Border.all(color: C.kidInk.withValues(alpha: 0.3)),
              ),
            ),
        ],
      );

  Widget _middle(SessionView v, Word? w, String lang) {
    switch (v.state) {
      case SState.paused:
        return const Text('Paused', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: C.kidInk));
      case SState.choice:
        final ch = v.choices ?? const [];
        return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          for (final c in ch)
            GestureDetector(
              onTap: () => m.tapChoice(c.id),
              child: WordCard(word: c, lang: lang, size: 150, showText: false),
            ),
        ]);
      case SState.confirm:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (w != null) WordCard(word: w, lang: lang, size: 170),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _bigRound(Icons.check, C.leaf, () => m.confirmAnswer(true)),
            const SizedBox(width: 32),
            _bigRound(Icons.replay, C.pink, () => m.confirmAnswer(false)),
          ]),
        ]);
      case SState.greeting:
        return const Text('👋', style: TextStyle(fontSize: 96));
      default:
        if (w == null) return const SizedBox.shrink();
        final reveal = v.state == SState.feedback;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          WordCard(word: w, lang: lang, size: 200, hidden: !reveal), // hidden until said (03-screens)
          const SizedBox(height: 12),
          if (v.state == SState.listening)
            Text(v.gateOpen ? 'Now you say it!' : 'Listen to Surya…',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: C.kidInk)),
        ]);
    }
  }

  Widget _bigRound(IconData icon, Color color, VoidCallback onTap) => Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(20), child: Icon(icon, color: Colors.white, size: 44)),
        ),
      );

  Widget _micArea(SessionView v) {
    final pressing = v.pressing;
    final open = v.gateOpen || v.state == SState.confirm;
    return Column(children: [
      AnimatedBuilder(
        animation: _wobble,
        builder: (context, child) {
          final t = _wobble.value;
          final dx = sin(t * pi * 6) * 12 * (1 - t);
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: GestureDetector(
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _up,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: pressing ? 168 : 150,
            height: pressing ? 168 : 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: open ? (pressing ? C.leaf : C.mango) : Colors.grey.shade400,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: Icon(Icons.mic, color: Colors.white, size: pressing ? 84 : 72),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        pressing ? 'I am listening…' : (open ? 'Hold and say it' : 'Wait for Surya to finish'),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.kidInk),
      ),
      if (v.showSkip && v.state == SState.listening)
        TextButton.icon(onPressed: m.skipTapped, icon: const Icon(Icons.skip_next), label: const Text('Another one')),
    ]);
  }
}
