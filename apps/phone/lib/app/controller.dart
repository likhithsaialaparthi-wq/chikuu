// Wires the session machine (chikuu_core) to the phone: voice, TV link,
// speech providers and storage. This is the "director" glue (LLD 1:
// session_director.dart).
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../link/tv_finder.dart';
import '../link/tv_link.dart';
import '../speech/sarvam.dart';
import '../speech/voice_out.dart';
import '../store/prefs.dart';
import '../library/friend_settings.dart';
import '../library/library_sync.dart';
import '../library/models.dart';
import '../library/parent_filter.dart';
import 'content.dart';

class AppController extends ChangeNotifier implements SessionPorts {
  final Prefs prefs;
  Content content;
  late final TvLink link;
  late final VoiceOut voice;
  late final SessionMachine machine;
  late final SpeechProvider childSpeech;
  final Stopwatch _clock = Stopwatch()..start();

  /// Practice mode (no backend): the fake provider; the child screen types.
  FakeSpeechProvider? get practice => childSpeech is FakeSpeechProvider ? childSpeech as FakeSpeechProvider : null;

  String sessionLang = 'te';

  /// Background library update (null when no library URL is set).
  final LibrarySync? sync;

  /// The parent's topic filter (phone only).
  ParentFilter filter;

  /// Last sync outcome, for the parent screen.
  SyncResult? lastSync;
  bool syncing = false;

  AppController(this.prefs, Content loaded, {this.sync, TvFinder? finder, String? relayUrl})
      : content = loaded.withOverrides(FriendOverrides.decode(prefs.friendOverrides)),
        filter = _initialFilter(prefs) {
    link = TvLink(prefs, finder: finder, relayUrl: relayUrl);
    link.registry = () => content.registry;
    voice = VoiceOut(
        sendTv: link.send,
        tvNowMs: () => link.tvNowMs,
        voiceFor: (actor) => content.registry.byId(actor)?.voice ?? FriendVoice.standard);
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
    if (prefs.tvHost != null || prefs.tvRelay) unawaited(link.resume()); // Wi-Fi TV, or a TV behind the relay (by id)
  }

  // ---- library -------------------------------------------------------------

  /// Fills friend tokens for the session language. Use on every text shown or spoken.
  String renderText(String text, [String? lang]) => content.render(text, lang ?? sessionLang);

  /// Updates the library from the server; on change, reloads content.
  Future<SyncResult?> syncLibrary() async {
    final s = sync;
    final store = content.store;
    if (s == null || store == null || syncing) return lastSync;
    syncing = true;
    notifyListeners();
    try {
      final r = await s.sync();
      lastSync = r;
      if (r == SyncResult.updated) {
        store.clearCache();
        content = (await Content.load(store)).withOverrides(content.overrides);
        link.sendFriends();
      }
    } catch (_) {
      lastSync = SyncResult.failed; // keep the content already loaded
    } finally {
      syncing = false;
      notifyListeners();
    }
    return lastSync;
  }

  // ---- the parent's friend settings (rename and voice; phone only) ----------

  /// Replaces [id]'s rename/voice override; null (Reset) removes it. Applies at
  /// once: every screen re-renders and a linked TV gets the friends again.
  Future<void> setFriendOverride(String id, FriendOverride? o) async {
    final next = content.overrides.withFriend(id, o);
    content = content.withOverrides(next);
    await prefs.setFriendOverrides(next.encode());
    link.sendFriends();
    notifyListeners();
  }

  /// Says the voice sample (`voices.sample[lang]` with [name]) with [v] on the phone.
  Future<void> playFriendSample(String name, String lang, FriendVoice v) =>
      voice.sample(content.voices.sampleFor(lang, name), lang, v);

  /// Saved filter, else the child's age band from the profile.
  static ParentFilter _initialFilter(Prefs p) {
    if (p.libraryFilter != null) return ParentFilter.decode(p.libraryFilter);
    final a = p.ageBand.split('-').map(int.tryParse).toList();
    return a.length == 2 && a[0] != null && a[1] != null ? ParentFilter(ageMin: a[0]!, ageMax: a[1]!) : const ParentFilter();
  }

  Map<String, String> get imageUrls => content.imageUrls;

  /// The lead friend's name for parent-screen labels (English UI).
  String get leadName => content.registry.lead?.name('en') ?? 'your friend';

  Future<List<TopicTags>> allTopics() async => await content.store?.topics() ?? const [];

  /// Topics the parent's filter allows in [lang], this month's first.
  Future<List<TopicTags>> suggestedTopics(String lang) async => filter.apply(await allTopics(), lang, DateTime.now().month);

  Future<void> setFilter(ParentFilter f) async {
    filter = f;
    await prefs.setLibraryFilter(f.encode());
    notifyListeners();
  }

  Word? word(String? id) => id == null ? null : content.word(id);
  String wordName(String id) => content.word(id)?.displayFor(sessionLang) ?? id;

  String? _lessonTitle(List<String> ids) {
    final names = [
      for (final id in ids)
        for (final c in content.categories)
          if (c.id == id) c.labelFor(sessionLang),
    ];
    return names.isEmpty ? null : names.take(3).join(' · ');
  }

  Future<void> startPlan({required List<Word> words, required int minutes, required List<String> categoryIds}) async {
    await voice.setLang(sessionLang);
    machine.planConfirmed(SessionPlan(
      words: words,
      minutes: minutes,
      lang: langTags[sessionLang]!,
      age: AgeBand.parse(prefs.ageBand),
      categoryIds: categoryIds,
      // the TV's title band: the chosen categories in the play language ("Animals · Fruits")
      title: _lessonTitle(categoryIds),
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
      await voice.play(text, actor: _actorFor(l), card: card, pose: pose);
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

  /// The friend who says [l]: the library line's speaker, else the machine's
  /// actor when it is a known friend, else the lead friend.
  String _actorFor(LineReq l) {
    final lib = content.line(l.kind, sessionLang).actor;
    if (lib != null) return lib;
    return content.registry.byId(l.actor) != null ? l.actor : content.leadId;
  }

  String _lineText(LineReq l) => content.render(_lineTemplate(l), sessionLang);

  String _lineTemplate(LineReq l) {
    var t = content.line(l.kind, sessionLang).text;
    if (l.wordId != null) t = t.replaceAll('{w}', wordName(l.wordId!));
    if (l.kind == LineKind.summary) {
      final r = machine.view.report;
      final learned = r?.learned.map(wordName).join('… ') ?? '';
      final practice = r?.needsPractice.map(wordName).join('… ') ?? '';
      if (learned.isEmpty && practice.isEmpty) return content.line(LineKind.goodTry, sessionLang).text.replaceAll('{w}', '');
      t = t.replaceAll('{learned}', learned.isEmpty ? '…' : learned).replaceAll('{practice}', practice.isEmpty ? '…' : practice);
    }
    return t;
  }

  void refresh() => notifyListeners();

  Future<void> deleteEverything() async {
    await link.forget();
    await prefs.deleteEverything();
    content = content.withOverrides(FriendOverrides.none);
    machine.hasConsent = false;
    notifyListeners();
  }
}
