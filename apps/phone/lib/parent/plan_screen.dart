// Parent plan screen (LLD 10): typed or spoken plan -> confirm card.
// Spoken plans go through the same Sarvam relay (Wispr is not approved yet,
// so the badge says Sarvam). Never used without confirmation.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../config.dart';
import '../plan/plan_parser.dart';
import '../speech/sarvam.dart';

class PlanScreen extends StatefulWidget {
  final AppController app;
  const PlanScreen({super.key, required this.app});
  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  final _text = TextEditingController();
  ParsedPlan? _plan;
  List<Word> _words = const [];
  int _minutes = 10;
  bool _busy = false;
  bool _askButtons = false;
  // voice
  SarvamProvider? _voice;
  StreamSubscription<SpeechEvent>? _sub;
  bool _listening = false;
  String _live = '';

  String get lang => widget.app.sessionLang;
  List<Category> get cats => widget.app.content.categories;

  @override
  void initState() {
    super.initState();
    if (AppConfig.hasBackend) {
      _voice = SarvamProvider(wsBase: AppConfig.backendWs, token: AppConfig.backendToken);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _voice?.cancel();
    super.dispose();
  }

  Future<void> _understand(String transcript) async {
    setState(() {
      _busy = true;
      _askButtons = false;
    });
    var p = parsePlanLocally(transcript, lang, cats);
    if (!p.found) p = await parsePlanRemote(transcript, lang, cats);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (p.found) {
        _setPlan(p);
      } else {
        _plan = null;
        _askButtons = true; // still nothing -> category buttons
      }
    });
  }

  void _setPlan(ParsedPlan p) {
    _plan = p;
    _minutes = p.minutes ?? 10;
    _words = pickWords(widget.app.content, p.categoryIds, widget.app.prefs.needsPractice(lang));
  }

  // hold to speak the plan
  void _down() {
    final v = _voice;
    if (v == null) return;
    _live = '';
    _sub?.cancel();
    _sub = v
        .listen(ListenRequest(
          turnId: 'plan${DateTime.now().millisecondsSinceEpoch}',
          lang: langTags[lang]!,
          hints: [for (final c in cats) ...c.namesFor(lang)].take(50).toList(),
        ))
        .listen((e) {
      switch (e) {
        case SpeechPartial(:final alts):
          setState(() => _live = alts.first.text);
        case SpeechFinal(:final alts):
          final t = alts.isEmpty ? '' : alts.first.text;
          setState(() {
            _listening = false;
            _live = t;
            _text.text = t;
          });
          if (t.trim().isNotEmpty) _understand(t);
        case SpeechError(:final kind):
          if (kind != SpeechErrorKind.aborted) {
            setState(() {
              _listening = false;
              _live = 'Could not hear that (${kind.name}). Type it instead.';
            });
          }
        default:
          break;
      }
    });
    v.begin();
    setState(() => _listening = true);
  }

  void _up() {
    if (_listening) _voice?.finish();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's plan"),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => widget.app.machine.endByParent()),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('What shall ${widget.app.prefs.nickname.isEmpty ? 'your child' : widget.app.prefs.nickname} learn today?',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('Say or type it, for example "Today, fruits, 10 minutes" or "aaj janwar".',
              style: TextStyle(color: C.pMute)),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            decoration: InputDecoration(
              hintText: 'Today, fruits…',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => _understand(_text.text)),
            ),
            onSubmitted: _understand,
          ),
          if (_voice != null) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTapDown: (_) => _down(),
              onTapUp: (_) => _up(),
              onTapCancel: _up,
              child: Container(
                height: 64,
                decoration: BoxDecoration(
                  color: _listening ? C.pTeal : C.pTealSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.center,
                child: Text(_listening ? 'Listening… let go when done' : 'Hold to say the plan',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: _listening ? Colors.white : C.pTeal)),
              ),
            ),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.graphic_eq, size: 16, color: C.pMute),
              const SizedBox(width: 4),
              const Text('Listening with Sarvam', style: TextStyle(color: C.pMute, fontSize: 12)),
              const SizedBox(width: 8),
              Expanded(child: Text(_live, style: const TextStyle(fontStyle: FontStyle.italic), overflow: TextOverflow.ellipsis)),
            ]),
          ],
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_askButtons) ...[
            const SizedBox(height: 16),
            const Text("I didn't catch that. Pick one:", style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(spacing: 8, children: [
              for (final c in cats)
                ActionChip(
                  label: Text(c.labelFor(lang)),
                  onPressed: () => setState(() {
                    _askButtons = false;
                    _setPlan(ParsedPlan([c.id], _minutes));
                  }),
                ),
            ]),
          ],
          if (_plan != null && _words.isNotEmpty) ...[
            const SizedBox(height: 16),
            _confirmCard(),
          ],
        ],
      ),
    );
  }

  Widget _confirmCard() {
    final p = _plan!;
    final names = p.categoryIds.map((id) => cats.firstWhere((c) => c.id == id).labelFor(lang)).join(', ');
    return Card(
      color: C.pTealSoft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p.guessed) const Text('I think you meant…', style: TextStyle(color: C.pAmber, fontWeight: FontWeight.w600)),
          Text('Today: $names', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(_words.map((w) => w.displayFor(lang)).join(' · '), style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 8),
          Row(children: [
            const Text('Minutes: '),
            for (final m in [5, 10, 15])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(label: Text('$m'), selected: _minutes == m, onSelected: (_) => setState(() => _minutes = m)),
              ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton(
                onPressed: () => widget.app.startPlan(words: _words, minutes: _minutes, categoryIds: p.categoryIds),
                child: const Text('Okay, start'),
              ),
            ),
            const SizedBox(width: 8),
            TextButton(onPressed: () => setState(() => _plan = null), child: const Text('Change')),
          ]),
        ]),
      ),
    );
  }
}
