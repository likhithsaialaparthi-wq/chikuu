// A picture card. The word's library picture when it exists (downloaded on
// first show), else a soft tile with an emoji and the word in script
// (Stitch "child_play_screen_studio_refined").
import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../library/library_image.dart';

const Map<String, String> wordEmoji = {
  'mango': '🥭', 'banana': '🍌', 'apple': '🍎', 'grapes': '🍇', 'guava': '🍐',
  'elephant': '🐘', 'cat': '🐱', 'dog': '🐶', 'cow': '🐄', 'bird': '🐦', 'fish': '🐟', 'monkey': '🐒',
};

/// Very light peach used for the card body and the picture tile (child screens).
const kCardCream = Color(0xFFFFF8F5);
const kTilePeach = Color(0xFFFFF1E6);

class WordCard extends StatelessWidget {
  final Word word;
  final String lang;
  final double size;
  final bool hidden;
  final bool showText;
  const WordCard({super.key, required this.word, required this.lang, this.size = 180, this.hidden = false, this.showText = true});

  @override
  Widget build(BuildContext context) {
    final shown = word.displayFor(lang);
    final roman = word.langs[lang]?.roman;
    final en = lang == 'en' ? null : word.langs['en']?.display;
    final sub = [
      if (roman != null && roman != shown) roman,
      ?en,
    ].join('  •  ');
    return AnimatedScale(
      scale: hidden ? 0.92 : 1,
      duration: const Duration(milliseconds: 250),
      child: Container(
        width: size * 1.6,
        padding: EdgeInsets.all(size * 0.1),
        decoration: BoxDecoration(
          color: kCardCream,
          borderRadius: BorderRadius.circular(size * 0.22),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: size * 0.95,
            height: size * 0.95,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: kTilePeach,
              borderRadius: BorderRadius.circular(size * 0.16),
              border: Border.all(color: C.pLine),
            ),
            child: hidden
                ? Text('?', style: TextStyle(fontSize: size * 0.4, color: C.orange, fontWeight: FontWeight.w800))
                : LibraryImage(
                    path: word.image, // core pack path as given (LIBRARY-API section 4)
                    size: size * 0.95,
                    placeholder: Text(wordEmoji[word.id] ?? '⭐',
                        style: TextStyle(fontSize: size * 0.4, color: C.orange, fontWeight: FontWeight.w800)),
                  ),
          ),
          if (showText && !hidden) ...[
            SizedBox(height: size * 0.08),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(shown, style: headStyle(size: size * 0.2, weight: FontWeight.w800)),
            ),
            if (sub.isNotEmpty)
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(sub, style: bodyStyle(size: size * 0.09, color: C.pAmber, weight: FontWeight.w600)),
              ),
          ],
        ]),
      ),
    );
  }
}
