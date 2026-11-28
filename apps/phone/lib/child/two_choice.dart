// Two-picture choice view (Stitch "two_choice_quiz"): a prompt bubble from
// Surya and two big numbered cards. Tapping a card calls [onTap] with its id.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';
import 'word_card.dart';

class TwoChoice extends StatelessWidget {
  final List<Word> choices;
  final Word? target;
  final String lang;
  final void Function(String wordId) onTap;
  const TwoChoice({super.key, required this.choices, required this.target, required this.lang, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = target;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(
            width: 64,
            height: 64,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
                shape: BoxShape.circle, color: Colors.white, border: Border.all(color: C.orange, width: 3)),
            child: Image.asset('assets/surya.png', fit: BoxFit.contain),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: cardBox(radius: 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t == null ? 'Which one?' : 'Which one is ${t.displayFor(lang)}?',
                    style: headStyle(size: 20, color: C.pAmber)),
                if (t != null && lang != 'en' && t.langs['en'] != null)
                  Text('Which one is the ${t.langs['en']!.display}?', style: bodyStyle(size: 15, color: C.pMute)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        for (var i = 0; i < choices.length; i++) ...[
          _card(i + 1, choices[i]),
          const SizedBox(height: 14),
        ],
      ]),
    );
  }

  Widget _card(int n, Word w) {
    final shown = w.displayFor(lang);
    final roman = w.langs[lang]?.roman;
    final en = lang == 'en' ? null : w.langs['en']?.display;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: () => onTap(w.id),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: cardBox(radius: 28),
          child: Row(children: [
            Stack(children: [
              Container(
                width: 112,
                height: 112,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: kTilePeach, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pLine)),
                child: Text(wordEmoji[w.id] ?? '⭐', style: const TextStyle(fontSize: 56)),
              ),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                  child: Text('$n', style: headStyle(size: 15, color: C.pAmber)),
                ),
              ),
            ]),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(shown, style: headStyle(size: 26, weight: FontWeight.w800)),
                if (roman != null && roman != shown) Text(roman, style: bodyStyle(size: 17, color: C.pMute)),
                if (en != null) Text('($en)', style: bodyStyle(size: 17, color: C.pMute)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
