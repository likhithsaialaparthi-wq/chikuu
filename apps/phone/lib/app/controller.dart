// Wires the session machine (chikuu_core) to the phone: voice, TV link,
// speech providers and storage. This is the "director" glue (LLD 1:
// session_director.dart).
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../link/tv_link.dart';
import '../speech/sarvam.dart';
import '../speech/voice_out.dart';
import '../store/prefs.dart';
import 'content.dart';

class AppController extends ChangeNotifier implements SessionPorts {
  final Prefs prefs;
  final Content content;
  late final TvLink link;
  late final VoiceOut voice;
  late final SessionMachine machine;
  late final SpeechProvider childSpeech;
  final Stopwatch _clock = Stopwatch()..start();

  /// Practice mode (no backend): the fake provider; the child screen types.
  FakeSpeechProvider? get practice => childSpeech is FakeSpeechProvider ? childSpeech as FakeSpeechProvider : null;

  String sessionLang = 'te';

  AppController(this.prefs, this.content) {
    link = TvLink(prefs);
    voice = VoiceOut(sendTv: link.send, tvNowMs: () => link.tvNowMs);
    childSpeech = AppConfig.hasBackend
        ? SarvamProvider(wsBase: AppConfig.backendWs, token: AppConfig.backendToken)
        : FakeSpeechProvider(id: 'practice');
    machine = SessionMachine(
      ports: this,
      providers: [childSpeech],
      nowMs: () => _clock.elapsedMilliseconds,
      hasConsent: prefs.hasConsent,
    );
    link.onLinked = (linked) {
      if (linked && machine.state == SState.connecting) {
        machine.tvReady();
      } else {
        machine.setTvLinked(linked);
      }
    };
    link.onTap = machine.tapChoice;
    link.addListener(notifyListeners);
    if (prefs.tvHost != null) unawaited(link.resume());
  }

  Word? word(String? id) => id == null ? null : content.word(id);
  String wordName(String id) => content.word(id)?.displayFor(sessionLang) ?? id;

  Future<void> startPlan({required List<Word> words, required int minutes, required List<String> categoryIds}) async {
    await voice.setLang(sessionLang);
    machine.planConfirmed(SessionPlan(
      words: words,
      minutes: minutes,
      lang: langTags[sessionLang]!,
      age: AgeBand.parse(prefs.ageBand),
      categoryIds: categoryIds,
    ));
    if (link.isReady) machine.tvReady();
  }

  // ---- SessionPorts -----------------------------------------------------------

  @override
  Future<void> say(List<LineReq> lines) async {
    final gen = _voiceGen;
    for (final l in lines) {
      final text = _lineText(l);
      if (text.isEmpty) continue;
      final pose = switch (l.kind) {
        LineKind.cheer || LineKind.sayBack => 'cheer',
        LineKind.goodnight => 'wave',
        LineKind.greeting => 'wave',
        _ => null,
      };
      final card = switch (l.kind) {
        LineKind.prompt || LineKind.promptShort || LineKind.cheer || LineKind.sayBack || LineKind.choiceShow => l.wordId,
        _ => null,
      };
      await voice.play(text, actor: l.actor, card: card, pose: pose);
      if (gen != _voiceGen) break; // stopped
    }
  }

  int _voiceGen = 0;

  @override
  void stopVoice() {
    _voiceGen++;
    unawaited(voice.stop());
  }

  @override
  void sendTv(Packet p) => link.send(p);

  @override
  Future<void> saveConsent() => prefs.saveConsent();

  @override
  Future<void> saveReport(SessionReport r) async {
    await prefs.setNeedsPractice(sessionLang, r.needsPractice);
  }

  String _lineText(LineReq l) {
    final table = lineTexts[sessionLang] ?? lineTexts['en']!;
    var t = table[l.kind] ?? '';
    if (l.wordId != null) t = t.replaceAll('{w}', wordName(l.wordId!));
    if (l.kind == LineKind.summary) {
      final r = machine.view.report;
      final learned = r?.learned.map(wordName).join('… ') ?? '';
      final practice = r?.needsPractice.map(wordName).join('… ') ?? '';
      if (learned.isEmpty && practice.isEmpty) return table[LineKind.goodTry]!.replaceAll('{w}', '');
      t = t.replaceAll('{learned}', learned.isEmpty ? '…' : learned).replaceAll('{practice}', practice.isEmpty ? '…' : practice);
    }
    return t;
  }

  void refresh() => notifyListeners();

  Future<void> deleteEverything() async {
    await link.forget();
    await prefs.deleteEverything();
    machine.hasConsent = false;
    notifyListeners();
  }
}
