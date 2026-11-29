// Summary (LLD 11): the written template on screen; the spoken version is
// played by the session. Export JSON has no transcripts, audio or nickname.
// Layout follows Stitch "session_summary".
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../child/word_card.dart';

class SummaryScreen extends StatelessWidget {
  final AppController app;
  final SessionReport? report;
  final bool live; // still speaking (summary/goodnight)
  final VoidCallback? onDone;
  const SummaryScreen({super.key, required this.app, required this.report, this.live = false, this.onDone});

  @override
  Widget build(BuildContext context) {
    final r = report;
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(
        title: Text('Today with ${app.leadName}', style: headStyle(size: 20)),
        automaticallyImplyLeading: false,
      ),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              _hero(r),
              const SizedBox(height: 16),
              _learned(r),
              const SizedBox(height: 16),
              _practise(r),
              const SizedBox(height: 20),
              if (!live) ...[
                BigButton(
                  label: 'Done',
                  icon: Icons.check_circle_outline,
                  onPressed: () {
                    onDone?.call();
                    app.refresh();
                  },
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    foregroundColor: C.pInk,
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: C.pLine, width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  icon: const Icon(Icons.copy, size: 20),
                  label: Text('Copy export (JSON)', style: bodyStyle(size: 16, weight: FontWeight.w700)),
                  onPressed: () {
                    final j = jsonEncode(r.toExportJson('s${DateTime.now().millisecondsSinceEpoch}'));
                    Clipboard.setData(ClipboardData(text: j));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                  },
                ),
              ] else
                Center(child: Text('${app.leadName} is saying goodnight…', style: bodyStyle(color: C.pMute))),
            ]),
    );
  }

  Widget _hero(SessionReport r) {
    final nick = app.prefs.nickname.trim();
    final lang = langNames[r.lang] ?? r.lang;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: cardBox(radius: 28),
      child: Column(children: [
        Container(
          height: 150,
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(24)),
          child: Image.asset('assets/surya.png', fit: BoxFit.contain),
        ),
        const SizedBox(height: 14),
        const StatusPill('Session Completed!', fg: C.orange, bg: C.biscuit),
        const SizedBox(height: 10),
        Text(nick.isEmpty ? 'Great Job!' : 'Great Job, $nick!', textAlign: TextAlign.center, style: headStyle(size: 28)),
        const SizedBox(height: 6),
        if (r.minutes > 0)
          Text('${r.minutes} minutes of fun $lang vocabulary', textAlign: TextAlign.center, style: bodyStyle(size: 16, color: C.pMute)),
        const SizedBox(height: 12),
        Text(r.text(name: app.wordName),
            textAlign: TextAlign.center, style: bodyStyle(size: 16, color: C.pInk).copyWith(height: 1.5)),
      ]),
    );
  }

  Widget _learned(SessionReport r) {
    final ids = r.learned;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: cardBox(radius: 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.check_circle_outline, color: C.green),
          const SizedBox(width: 10),
          Expanded(child: Text('Words Learned Today', style: headStyle(size: 20))),
          StatusPill('${ids.length} learned'),
        ]),
        const SizedBox(height: 14),
        if (ids.isEmpty)
          Text('No new words yet today. That is okay!', style: bodyStyle(color: C.pMute))
        else
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final id in ids)
              if (app.word(id) != null) WordCard(word: app.word(id)!, lang: r.lang, size: 70),
          ]),
      ]),
    );
  }

  Widget _practise(SessionReport r) {
    final ws = r.words.where((w) => w.needsPractice).toList();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: cardBox(radius: 28),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.refresh, color: C.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Words to practise again', style: headStyle(size: 20)),
              Text('Gentle next-session reinforcement', style: bodyStyle(size: 14, color: C.pMute)),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        if (ws.isEmpty)
          Text('Nothing to practise. Lovely!', style: bodyStyle(color: C.pMute))
        else
          for (final w in ws)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kCardCream,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: C.pLine),
              ),
              child: Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Text(wordEmoji[w.wordId] ?? '⭐', style: const TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(app.wordName(w.wordId), style: headStyle(size: 20)),
                    Text('tries ${w.tries} · misses ${w.misses}', style: bodyStyle(size: 13, color: C.pMute)),
                  ]),
                ),
                _chip(w),
              ]),
            ),
      ]),
    );
  }

  Widget _chip(WordProgress w) {
    final (label, fg, bg) = switch (w.result) {
      WordResult.learned => ('learned', C.green, C.greenSoft),
      WordResult.helped => ('Almost got it!', C.green, C.greenSoft),
      WordResult.notYet => ("Let's try tomorrow!", C.pAmber, C.pAmberSoft),
      WordResult.skipped => ('skipped', C.pMute, C.biscuit),
      null => ('—', C.pMute, C.biscuit),
    };
    return StatusPill(label, fg: fg, bg: bg);
  }
}
