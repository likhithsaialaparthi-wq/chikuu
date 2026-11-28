// A picture card. Word images (content/images/*.webp) are not in the APK yet,
// so the card shows a coloured tile with an emoji and the word in script.
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';

const Map<String, String> wordEmoji = {
  'mango': '🥭', 'banana': '🍌', 'apple': '🍎', 'grapes': '🍇', 'guava': '🍐',
  'elephant': '🐘', 'cat': '🐱', 'dog': '🐶', 'cow': '🐄', 'bird': '🐦', 'fish': '🐟', 'monkey': '🐒',
};

class WordCard extends StatelessWidget {
  final Word word;
  final String lang;
  final double size;
  final bool hidden;
  final bool showText;
  const WordCard({super.key, required this.word, required this.lang, this.size = 180, this.hidden = false, this.showText = true});

  @override
  Widget build(BuildContext context) {
    final colors = [C.sun, C.sky, C.pink, C.leaf, C.grape, C.mango];
    final color = colors[word.id.hashCode.abs() % colors.length];
    return AnimatedScale(
      scale: hidden ? 0.9 : 1,
      duration: const Duration(milliseconds: 250),
      child: Container(
        width: size,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: color, width: 6),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 4))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: size * 0.55,
            child: Center(
              child: Text(hidden ? '?' : (wordEmoji[word.id] ?? '⭐'),
                  style: TextStyle(fontSize: size * 0.4, color: C.kidInk, fontWeight: FontWeight.w800)),
            ),
          ),
          if (showText && !hidden)
            FittedBox(
              child: Text(word.displayFor(lang),
                  style: TextStyle(fontSize: size * 0.16, fontWeight: FontWeight.w800, color: C.kidInk)),
            ),
        ]),
      ),
    );
  }
}
