// Child-mic screen (LLD 5, 9; 03-screens.html "Repeat after me"): one big
// hold-to-talk button, a small friend, word dots, skip after 10 s, two
// pictures in choice, yes/no in confirm. The button wobbles when the gate is
// closed ("Wait for Surya to finish").
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../app/controller.dart';
import '../app/theme.dart';
import 'two_choice.dart';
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
    final light = v.state == SState.choice; // the two-choice view is the cream one
    final fg = light ? C.pInk : Colors.white;
    return Scaffold(
      backgroundColor: light ? kCardCream : null,
      body: Container(
        decoration: light
            ? null
            : const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF2B2018), C.tvDark, Color(0xFF4A3728)],
                ),
              ),
        child: SafeArea(
          child: Column(children: [
            // top bar: word stars, pause (parent)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                Expanded(child: _dots(v, light)),
                const SizedBox(width: 12),
                Material(
                  color: light ? C.pAmberSoft : Colors.white.withValues(alpha: 0.12),
                  shape: CircleBorder(side: BorderSide(color: light ? C.pLine : Colors.white24)),
                  child: IconButton(
                    tooltip: v.state == SState.paused ? 'Resume' : 'Pause',
                    icon: Icon(v.state == SState.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, color: fg, size: 30),
                    onPressed: v.state == SState.paused ? m.resumeTapped : m.pauseTapped,
                  ),
                ),
              ]),
            ),
            if (v.waitingForTv)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                color: C.biscuit,
                padding: const EdgeInsets.all(8),
                child: Text('Waiting for the TV…', textAlign: TextAlign.center, style: bodyStyle(size: 15, weight: FontWeight.w700)),
              ),
            if (!light)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  width: 84,
                  height: 84,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: C.biscuit, border: Border.all(color: C.orange, width: 3)),
                  child: Image.asset('assets/surya.png', fit: BoxFit.contain),
                ),
              ),
            Expanded(child: Center(child: _middle(v, w, lang))),
            if (v.state == SState.listening || v.state == SState.confirm) _micArea(v),
            if (widget.app.practice != null && (v.state == SState.listening || v.state == SState.confirm))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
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
                child: Text('“${v.partialText}”', style: bodyStyle(color: light ? C.pMute : Colors.white70).copyWith(fontStyle: FontStyle.italic)),
              ),
            const SizedBox(height: 12),
          ]),
        ),
      ),
    );
  }

  /// Progress as stars in a pill (one per word).
  Widget _dots(SessionView v, bool light) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: light ? C.pAmberSoft : Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: light ? C.pLine : Colors.white24),
          ),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < v.wordCount; i++)
                Icon(i < v.wordIndex ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 26, color: i <= v.wordIndex ? C.orange : (light ? C.pMute : Colors.white54)),
              if (v.wordCount > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text('${(v.wordIndex + 1).clamp(1, v.wordCount)}/${v.wordCount}',
                      style: headStyle(size: 16, color: light ? C.pAmber : Colors.white)),
                ),
            ],
          ),
        ),
      );

  Widget _middle(SessionView v, Word? w, String lang) {
    switch (v.state) {
      case SState.paused:
        return Text('Paused', style: headStyle(size: 32, weight: FontWeight.w800, color: Colors.white));
      case SState.choice:
        return TwoChoice(choices: v.choices ?? const [], target: w, lang: lang, onTap: m.tapChoice);
      case SState.confirm:
        return Column(mainAxisSize: MainAxisSize.min, children: [
          if (w != null) WordCard(word: w, lang: lang, size: 150),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            _bigRound(Icons.check, C.green, () => m.confirmAnswer(true)),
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
          WordCard(word: w, lang: lang, size: 190, hidden: !reveal), // hidden until said (03-screens)
          const SizedBox(height: 12),
          if (v.state == SState.listening)
            Text(v.gateOpen ? 'Now you say it!' : 'Listen to ${widget.app.leadName}…',
                style: headStyle(size: 22, color: Colors.white)),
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
    final face = open ? (pressing ? C.green : C.orange) : const Color(0xFF7A6956);
    final edge = open ? (pressing ? const Color(0xFF3A7A3D) : C.orangeDeep) : const Color(0xFF5C4C3C);
    return Column(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.mic_none, color: Colors.white70, size: 20),
          const SizedBox(width: 8),
          Text(
            pressing ? 'I am listening…' : (open ? 'Hold and say it' : 'Wait for ${widget.app.leadName} to finish'),
            style: bodyStyle(size: 16, weight: FontWeight.w600, color: Colors.white),
          ),
        ]),
      ),
      const SizedBox(height: 12),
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
              color: face,
              boxShadow: [BoxShadow(color: edge, offset: Offset(0, pressing ? 4 : 8))],
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.mic, color: Colors.white, size: pressing ? 72 : 64),
              Text('TALK', style: headStyle(size: 18, weight: FontWeight.w800, color: Colors.white).copyWith(letterSpacing: 1)),
            ]),
          ),
        ),
      ),
      if (v.showSkip && v.state == SState.listening)
        TextButton.icon(
          onPressed: m.skipTapped,
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          icon: const Icon(Icons.skip_next),
          label: const Text('Another one'),
        ),
    ]);
  }
}
