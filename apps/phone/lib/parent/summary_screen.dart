// Summary (LLD 11): the written template on screen; the spoken version is
// played by the session. Export JSON has no transcripts, audio or nickname.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/controller.dart';
import '../app/theme.dart';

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
      appBar: AppBar(title: const Text('Today with Surya'), automaticallyImplyLeading: false),
      body: r == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Center(child: Image.asset('assets/surya.png', height: 120)),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(r.text(name: app.wordName), style: const TextStyle(fontSize: 17, height: 1.5)),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(children: [
                  for (final w in r.words)
                    ListTile(
                      dense: true,
                      title: Text(app.wordName(w.wordId), style: const TextStyle(fontSize: 18)),
                      subtitle: Text('tries ${w.tries} · misses ${w.misses}'),
                      trailing: _chip(w),
                    ),
                ]),
              ),
              const SizedBox(height: 16),
              if (!live) ...[
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy export (JSON)'),
                  onPressed: () {
                    final j = jsonEncode(r.toExportJson('s${DateTime.now().millisecondsSinceEpoch}'));
                    Clipboard.setData(ClipboardData(text: j));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                  },
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () {
                    onDone?.call();
                    app.refresh();
                  },
                  child: const Text('Done'),
                ),
              ] else
                const Center(child: Text('Surya is saying goodnight…', style: TextStyle(color: C.pMute))),
            ]),
    );
  }

  Widget _chip(WordProgress w) {
    final (label, color) = switch (w.result) {
      WordResult.learned => ('learned', C.leaf),
      WordResult.helped => ('helped', C.sky),
      WordResult.notYet => ('not yet', C.sun),
      WordResult.skipped => ('skipped', C.pLine),
      null => ('—', C.pLine),
    };
    return Chip(label: Text(w.needsPractice ? '$label · practise' : label), backgroundColor: color.withValues(alpha: 0.35));
  }
}
