// What the kid activities show, read from the phone's library: topics the
// parent's filter allows (in the play language), their packs, and the
// questions, story pages and picture items inside them. Text is in the
// topic's play language with English fallback; {friend} tokens are filled here.
import '../app/controller.dart';
import '../library/library_image.dart';
import '../library/models.dart';

/// A picture of a pack image: the preferred file and the real-photo fallback.
typedef KidPicture = ({String path, String? fallback});

KidPicture? kidPicture(TopicPack pack, String? imageId, Map<String, String> urls) {
  if (imageId == null) return null;
  final ref = pack.images[imageId] ?? ImageRef(imageId);
  return (path: LibraryImages.packImagePath(ref, urls), fallback: LibraryImages.packImageFallback(ref, urls));
}

/// The short word of an ITEM (its first accepted answer), else its id in words.
String itemWord(Entry e, String lang) {
  final a = e.accept[lang] ?? e.accept['en'];
  if (a != null && a.isNotEmpty) return a.first;
  return e.id.replaceAll('-', ' ');
}

class KidOption {
  final String id, label;
  final KidPicture? picture;
  const KidOption(this.id, this.label, this.picture);
}

class KidQuestion {
  final String text, answer;
  final KidPicture? picture;
  final List<KidOption> options;

  /// The pack's kind lines (`KIND cheer*` / `KIND retry*`), rendered; may be empty.
  final List<String> cheers, retries;
  const KidQuestion(this.text, this.answer, this.picture, this.options, this.cheers, this.retries);
}

class KidPage {
  final String text;
  final KidPicture? picture;
  const KidPage(this.text, this.picture);
}

class KidStory {
  final String title;
  final List<KidPage> pages;
  const KidStory(this.title, this.pages);
}

class KidItem {
  final String word, text;
  final KidPicture? picture;
  const KidItem(this.word, this.text, this.picture);
}

class KidLibrary {
  final AppController app;
  KidLibrary(this.app);

  /// Most topic packs opened for one activity.
  static const maxTopics = 12;

  String get _lang => app.prefs.lang;

  /// Allowed topics of [areas], taken in turn from each area (so a mix is mixed), with their packs.
  Future<List<TopicPack>> _packs(Set<String> areas) async {
    final store = app.content.store;
    if (store == null) return const [];
    final allowed = app.filter.apply(await app.allTopics(), _lang, DateTime.now().month);
    final byArea = <String, List<TopicTags>>{
      for (final a in areas) a: [for (final t in allowed) if (t.area == a) t]
    };
    final picked = <TopicTags>[];
    for (var i = 0; picked.length < maxTopics; i++) {
      final row = [for (final l in byArea.values) if (i < l.length) l[i]];
      if (row.isEmpty) break;
      picked.addAll(row);
    }
    final out = <TopicPack>[];
    for (final t in picked.take(maxTopics)) {
      final p = await store.topicPack(t.id);
      if (p != null) out.add(p);
    }
    return out;
  }

  String _text(Entry e, String lang) => app.renderText(e.textFor(lang), lang);

  Iterable<Entry> _entries(TopicPack p) => p.blocks.expand((b) => b.entries);

  /// Tap-to-answer questions (`ASK` with `options` and an `answer` among them),
  /// one from each topic in turn.
  Future<List<KidQuestion>> questions(Set<String> areas) async {
    final urls = app.imageUrls;
    final perTopic = <List<KidQuestion>>[];
    for (final p in await _packs(areas)) {
      final lang = p.tags.playLang(_lang);
      final items = {for (final e in _entries(p)) if (e.kind == 'ITEM') e.id: e};
      final kinds = [for (final e in _entries(p)) if (e.kind == 'KIND') e];
      List<String> kind(String prefix) => [
            for (final k in kinds)
              if (k.id.startsWith(prefix) && _text(k, lang).isNotEmpty) _text(k, lang)
          ];
      final cheers = kind('cheer'), retries = kind('retry');
      perTopic.add([
        for (final e in _entries(p))
          if (e.kind == 'ASK' && e.options.length > 1 && e.answer != null && e.options.contains(e.answer) && _text(e, lang).isNotEmpty)
            KidQuestion(
              _text(e, lang),
              e.answer!,
              kidPicture(p, e.image, urls),
              [
                for (final o in e.options.take(4))
                  KidOption(
                    o,
                    items[o] != null ? app.renderText(itemWord(items[o]!, lang), lang) : o.replaceAll('-', ' '),
                    kidPicture(p, items[o]?.image ?? (p.images.containsKey(o) ? o : null), urls),
                  ),
              ],
              cheers,
              retries,
            ),
      ]);
    }
    return _interleave(perTopic);
  }

  /// Story blocks with pages (`PAGE` entries), in topic order.
  Future<List<KidStory>> stories() async {
    final urls = app.imageUrls;
    return [
      for (final p in await _packs({'stories'}))
        for (final b in p.blocks)
          if (b.entries.any((e) => e.kind == 'PAGE'))
            KidStory(
              app.renderText(b.titleFor(p.tags.playLang(_lang)), p.tags.playLang(_lang)),
              [
                for (final e in b.entries)
                  if (e.kind == 'PAGE') KidPage(_text(e, p.tags.playLang(_lang)), kidPicture(p, e.image, urls)),
              ],
            ),
    ];
  }

  /// Picture items (`ITEM` entries with an image): one from each topic in turn,
  /// or with [mix] false topic after topic (an alphabet stays in order).
  Future<List<KidItem>> items(Set<String> areas, {bool mix = true}) async {
    final urls = app.imageUrls;
    final perTopic = [
      for (final p in await _packs(areas))
        [
          for (final e in _entries(p))
            if (e.kind == 'ITEM' && e.image != null)
              KidItem(
                app.renderText(itemWord(e, p.tags.playLang(_lang)), p.tags.playLang(_lang)),
                _text(e, p.tags.playLang(_lang)),
                kidPicture(p, e.image, urls),
              ),
        ],
    ];
    return mix ? _interleave(perTopic) : perTopic.expand((l) => l).toList();
  }

  static List<T> _interleave<T>(List<List<T>> lists) {
    final out = <T>[];
    for (var i = 0; out.length < lists.fold(0, (n, l) => n + l.length); i++) {
      for (final l in lists) {
        if (i < l.length) out.add(l[i]);
      }
    }
    return out;
  }
}
