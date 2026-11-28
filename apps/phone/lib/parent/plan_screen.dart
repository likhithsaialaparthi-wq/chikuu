// Parent plan screen (LLD 10): typed or spoken plan -> confirm card.
// Spoken plans go through the same Sarvam relay (Wispr is not approved yet,
// so the badge says Sarvam). Never used without confirmation.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart' hide Card;
import 'package:flutter/material.dart';

import '../app/content.dart';
import '../app/controller.dart';
import '../app/theme.dart';
import '../child/word_card.dart' show wordEmoji;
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
    final nick = widget.app.prefs.nickname.isEmpty ? 'your child' : widget.app.prefs.nickname;
    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's plan"),
        leading: IconButton(icon: const Icon(Icons.close), onPressed: () => widget.app.machine.endByParent()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(shape: BoxShape.circle, color: C.biscuit, border: Border.all(color: C.pLine, width: 2)),
                padding: const EdgeInsets.all(6),
                child: Image.asset('assets/surya.png', fit: BoxFit.contain),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('What shall $nick learn today?', style: headStyle(size: 19)),
                  const SizedBox(height: 4),
                  Text('Say or type it, for example "Today, fruits, 10 minutes" or "aaj janwar".',
                      style: bodyStyle(size: 14, color: C.pMute)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: cardBox(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.mic_none, color: C.orange, size: 22),
                const SizedBox(width: 8),
                Text('Plan quick-setup', style: headStyle(size: 18)),
                const Spacer(),
                if (_voice != null) const StatusPill('Sarvam'),
              ]),
              if (_voice != null) ...[
                const SizedBox(height: 16),
                Center(
                  child: GestureDetector(
                    onTapDown: (_) => _down(),
                    onTapUp: (_) => _up(),
                    onTapCancel: _up,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 88,
                      height: 88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _listening ? C.orange : C.biscuit,
                        border: Border.all(color: C.orange.withValues(alpha: 0.5), width: 3),
                      ),
                      child: Icon(Icons.mic, size: 40, color: _listening ? Colors.white : C.orange),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                        color: C.pBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.pLine)),
                    child: Text(_listening ? 'Listening… let go when done' : 'Hold to say the plan',
                        style: bodyStyle(size: 14, weight: FontWeight.w600, color: C.pMute)),
                  ),
                ),
                if (_live.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(_live,
                      textAlign: TextAlign.center,
                      style: bodyStyle(size: 14, color: C.pMute).copyWith(fontStyle: FontStyle.italic),
                      overflow: TextOverflow.ellipsis),
                ],
              ],
              const SizedBox(height: 14),
              const Divider(color: C.pLine, height: 1),
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                decoration: InputDecoration(
                  hintText: 'Today, fruits…',
                  filled: true,
                  fillColor: C.pBg,
                  prefixIcon: const Icon(Icons.search, color: C.pMute),
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.arrow_forward, color: C.orange), onPressed: () => _understand(_text.text)),
                ),
                onSubmitted: _understand,
              ),
            ]),
          ),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (_askButtons) ...[
            const SizedBox(height: 20),
            Text("I didn't catch that. Pick one:", style: headStyle(size: 16)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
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

  Widget _wordRow(Word w) {
    final roman = w.langs[lang]?.roman;
    final shown = w.displayFor(lang);
    final en = lang == 'en' ? null : w.langs['en']?.display;
    final sub = [
      ?en,
      if (roman != null && roman != shown) roman,
    ].join('  ·  ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: C.pBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.pLine)),
      child: Row(children: [
        Text(wordEmoji[w.id] ?? '⭐', style: const TextStyle(fontSize: 26)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(shown, style: headStyle(size: 19)),
            if (sub.isNotEmpty) Text(sub, style: bodyStyle(size: 13, color: C.pMute)),
          ]),
        ),
      ]),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback? onTap) => Material(
        color: Colors.white,
        shape: CircleBorder(side: BorderSide(color: onTap == null ? C.pLine : C.orange.withValues(alpha: 0.5), width: 1.5)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(width: 44, height: 44, child: Icon(icon, color: onTap == null ? C.pLine : C.orange)),
        ),
      );

  Widget _confirmCard() {
    final p = _plan!;
    final names = p.categoryIds.map((id) => cats.firstWhere((c) => c.id == id).labelFor(lang)).join(', ');
    const steps = [5, 10, 15];
    final lower = steps.where((s) => s < _minutes).toList();
    final upper = steps.where((s) => s > _minutes).toList();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: cardBox(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (p.guessed) Text('I think you meant…', style: bodyStyle(size: 14, weight: FontWeight.w700, color: C.pAmber)),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text("Today's Plan: $names", style: headStyle(size: 21)),
              const SizedBox(height: 4),
              Text('${_words.length} words staged for pronunciation & voice comprehension',
                  style: bodyStyle(size: 14, color: C.pMute)),
            ]),
          ),
          const SizedBox(width: 8),
          StatusPill('${_words.length} words', fg: C.pMute, bg: C.biscuit),
        ]),
        const SizedBox(height: 14),
        for (final w in _words) _wordRow(w),
        const SizedBox(height: 4),
        const Divider(color: C.pLine, height: 1),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Session Duration', style: headStyle(size: 16)),
              Text('Minutes per session', style: bodyStyle(size: 13, color: C.pMute)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: C.biscuit, borderRadius: BorderRadius.circular(30), border: Border.all(color: C.pLine)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _stepBtn(Icons.remove, lower.isNotEmpty ? () => setState(() => _minutes = lower.last) : null),
              SizedBox(width: 64, child: Text('$_minutes mins', textAlign: TextAlign.center, style: headStyle(size: 16))),
              _stepBtn(Icons.add, upper.isNotEmpty ? () => setState(() => _minutes = upper.first) : null),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        BigButton(
          label: 'Okay, start',
          icon: Icons.arrow_forward,
          onPressed: () => widget.app.startPlan(words: _words, minutes: _minutes, categoryIds: p.categoryIds),
        ),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: () => setState(() => _plan = null), child: const Text('Change')),
      ]),
    );
  }
}
