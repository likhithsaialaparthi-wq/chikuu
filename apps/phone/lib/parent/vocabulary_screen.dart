// Word list for parents, grouped by category (Stitch "vocabulary_vault").
// Only real data: the words in the chosen language and the ones marked for practice.
import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../child/word_card.dart';

class VocabularyScreen extends StatefulWidget {
  final AppController app;
  const VocabularyScreen({super.key, required this.app});
  @override
  State<VocabularyScreen> createState() => _VocabularyScreenState();
}

class _VocabularyScreenState extends State<VocabularyScreen> {
  String? _cat; // null = all

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final lang = app.prefs.lang;
    final all = app.content.words.where((w) => w.langs.containsKey(lang)).toList();
    final practice = app.prefs.needsPractice(lang).toSet();
    final cats = app.content.categories.where((c) => all.any((w) => w.categories.contains(c.id))).toList();
    final shown = _cat == null ? all : all.where((w) => w.categories.contains(_cat)).toList();
    final love = shown.where((w) => practice.contains(w.id)).toList();

    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(title: Text('Word Vault', style: headStyle(size: 20))),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Row(children: [
          StatusPill('Language: ${langNames[lang] ?? lang}'),
        ]),
        const SizedBox(height: 10),
        Text('Words in the game', style: headStyle(size: 28)),
        const SizedBox(height: 4),
        Text('${all.length} words available in ${langNames[lang] ?? lang}',
            style: bodyStyle(size: 15, color: C.pMute)),
        const SizedBox(height: 16),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('All (${all.length})', _cat == null, () => setState(() => _cat = null)),
            for (final c in cats)
              _chip('${c.labelFor('en')} (${all.where((w) => w.categories.contains(c.id)).length})', _cat == c.id,
                  () => setState(() => _cat = c.id)),
          ]),
        ),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: cardBox(radius: 24),
            child: Text('No words in this group yet.', style: bodyStyle(color: C.pMute)),
          )
        else
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(radius: 24),
            child: Wrap(spacing: 10, runSpacing: 12, children: [
              for (final w in shown) _tile(w, lang, practice.contains(w.id)),
            ]),
          ),
        if (love.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: cardBox(color: C.pAmberSoft, radius: 24, shadow: false),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.favorite_border, color: C.orange),
                const SizedBox(width: 8),
                Expanded(child: Text('Needs a little love', style: headStyle(size: 20))),
              ]),
              const SizedBox(height: 6),
              Text('${app.leadName} will gently bring these back in the next story.',
                  style: bodyStyle(size: 14, color: C.pMute)),
              const SizedBox(height: 12),
              for (final w in love)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: cardBox(radius: 16, shadow: false),
                  child: Row(children: [
                    Text(wordEmoji[w.id] ?? '⭐', style: const TextStyle(fontSize: 24)),
                    const SizedBox(width: 12),
                    Expanded(child: Text(w.displayFor(lang), style: headStyle(size: 18))),
                    const StatusPill('Practise', fg: C.pAmber, bg: C.pAmberSoft),
                  ]),
                ),
            ]),
          ),
        ],
      ]),
    );
  }

  Widget _tile(Word w, String lang, bool practise) => Stack(clipBehavior: Clip.none, children: [
        WordCard(word: w, lang: lang, size: 70),
        if (practise)
          const Positioned(
            right: 4,
            top: 4,
            child: Icon(Icons.favorite, size: 20, color: C.orange),
          ),
      ]);

  Widget _chip(String label, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? C.orange : Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: on ? C.orange : C.pLine, width: 1.5),
            ),
            child: Text(label,
                style: bodyStyle(size: 15, weight: FontWeight.w700, color: on ? Colors.white : C.pInk)),
          ),
        ),
      );
}
