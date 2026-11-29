// Library models (content/LIBRARY-API.md, APP-LIBRARY-SPEC.md section 4).
// Tolerant fromJson: a missing optional field is null or empty, and fields
// the app does not know are ignored.
import 'package:chikuu_core/chikuu_core.dart';

import 'friend_settings.dart';

/// The library format this app reads. Compared with `format` and `minApp`.
const int kLibraryReader = 1;

Map<String, String> strMap(Object? o) => {
      if (o is Map)
        for (final e in o.entries)
          if (e.value is String) '${e.key}': e.value as String
    };

List<String> strList(Object? o) => o is List ? [for (final v in o) if (v is String) v] : const [];

int _int(Object? o, [int d = 0]) => o is num ? o.toInt() : d;

class LibPackRef {
  final String url, sha256;
  final int size;
  const LibPackRef(this.url, this.sha256, this.size);
  factory LibPackRef.fromJson(Map<String, Object?> j) =>
      LibPackRef(j['url'] as String, j['sha256'] as String, _int(j['size']));
}

class TopicTags {
  final String id;
  final Map<String, String> title;
  final int agesMin, agesMax;
  final String area, day;
  final List<String> months, tradition, region, languages;
  final int entries;
  final String updated;
  final LibPackRef pack;

  /// Set on a topic written in one language only (rhymes, riddles, alphabets,
  /// stories): it is played in this language whatever the session language.
  final String? lang;

  const TopicTags({
    required this.id,
    required this.title,
    required this.agesMin,
    required this.agesMax,
    this.area = '',
    this.day = '',
    this.months = const ['all'],
    this.tradition = const ['all'],
    this.region = const ['all'],
    this.languages = const [],
    this.entries = 0,
    this.updated = '',
    this.pack = const LibPackRef('', '', 0),
    this.lang,
  });

  /// The language to play this topic in for a session in [sessionLang].
  String playLang(String sessionLang) => lang ?? sessionLang;

  String titleFor(String lang) => title[lang] ?? title['en'] ?? id;

  factory TopicTags.fromJson(Map<String, Object?> j) {
    final ages = j['ages'] is List ? (j['ages'] as List) : const [];
    final counts = j['counts'] is Map ? (j['counts'] as Map) : const {};
    return TopicTags(
      id: j['id'] as String,
      title: strMap(j['title']),
      agesMin: ages.isNotEmpty ? _int(ages[0], 1) : 1,
      agesMax: ages.length > 1 ? _int(ages[1], 8) : 8,
      area: (j['area'] as String?) ?? '',
      day: (j['day'] as String?) ?? '',
      months: strList(j['months']),
      tradition: strList(j['tradition']),
      region: strList(j['region']),
      languages: strList(j['languages']),
      entries: _int(counts['entries']),
      updated: (j['updated'] as String?) ?? '',
      pack: j['url'] is String ? LibPackRef.fromJson(j) : const LibPackRef('', '', 0),
      lang: j['lang'] is String && (j['lang'] as String).isNotEmpty ? j['lang'] as String : null,
    );
  }
}

class Manifest {
  final int format, minApp;
  final String library;
  final List<String> languages;
  final Map<String, String> imageUrls;
  final LibPackRef core;
  final List<TopicTags> topics;

  /// Topic areas in display order; `name` is the English parent label.
  final List<Area> areas;
  const Manifest(this.format, this.minApp, this.library, this.languages, this.imageUrls, this.core, this.topics, [this.areas = const []]);

  factory Manifest.fromJson(Map<String, Object?> j) => Manifest(
        _int(j['format'], 1),
        _int(j['minApp'], 1),
        (j['library'] as String?) ?? '',
        strList(j['languages']),
        strMap(j['images']),
        LibPackRef.fromJson((j['core'] as Map).cast()),
        [
          for (final t in (j['topics'] as List?) ?? const [])
            if (t is Map) TopicTags.fromJson(t.cast())
        ],
        Area.listFromJson(j['areas']),
      );

  bool get readable => format <= kLibraryReader && minApp <= kLibraryReader;
}

class Area {
  final String id, name;
  const Area(this.id, this.name);
  static List<Area> listFromJson(Object? o) => [
        if (o is List)
          for (final a in o)
            if (a is Map && a['id'] is String) Area(a['id'] as String, (a['name'] as String?) ?? a['id'] as String)
      ];
  Map<String, String> toJson() => {'id': id, 'name': name};
}

class ImageRef {
  final String id, kind, shows;
  final bool graphic, real;
  const ImageRef(this.id, {this.kind = '', this.graphic = true, this.real = false, this.shows = ''});
  factory ImageRef.fromJson(String id, Map<String, Object?> j) => ImageRef(id,
      kind: (j['kind'] as String?) ?? '',
      graphic: j['graphic'] == true,
      real: j['real'] == true,
      shows: (j['shows'] as String?) ?? '');

  /// LIBRARY-API section 4: graphic if its flag is set, else real.
  String get folder => graphic ? 'graphic' : 'real';
}

class Entry {
  final String kind, id;
  final String? activity, image, answer;
  final Map<String, String> text, q, a;
  final Map<String, List<String>> accept;
  final List<String> options;
  const Entry({
    required this.kind,
    required this.id,
    this.activity,
    this.image,
    this.answer,
    this.text = const {},
    this.q = const {},
    this.a = const {},
    this.accept = const {},
    this.options = const [],
  });

  factory Entry.fromJson(Map<String, Object?> j) => Entry(
        kind: (j['kind'] as String?) ?? '',
        id: (j['id'] as String?) ?? '',
        activity: j['activity'] as String?,
        image: j['image'] as String?,
        answer: j['answer'] is String ? j['answer'] as String : null,
        text: strMap(j['text']),
        q: strMap(j['q']),
        a: strMap(j['a']),
        accept: {
          if (j['accept'] is Map)
            for (final e in (j['accept'] as Map).entries) '${e.key}': strList(e.value)
        },
        options: strList(j['options']),
      );

  /// The words shown for this entry (story/lesson text or the child's question).
  String textFor(String lang) => text[lang] ?? text['en'] ?? q[lang] ?? q['en'] ?? '';
}

class Block {
  final String type;
  final int? n;
  final String? title, id;
  final Map<String, String>? storyTitle;
  final List<Entry> entries;
  const Block(this.type, this.entries, {this.n, this.title, this.id, this.storyTitle});

  factory Block.fromJson(Map<String, Object?> j) {
    final t = j['title'];
    return Block(
      (j['type'] as String?) ?? 'block',
      [
        for (final e in (j['entries'] as List?) ?? const [])
          if (e is Map) Entry.fromJson(e.cast())
      ],
      n: j['n'] is num ? (j['n'] as num).toInt() : null,
      title: t is String ? t : null,
      storyTitle: t is Map ? strMap(t) : null,
      id: j['id'] as String?,
    );
  }

  String titleFor(String lang) => storyTitle?[lang] ?? storyTitle?['en'] ?? title ?? (n == null ? type : '$type $n');
}

class TopicPack {
  final TopicTags tags;
  final String goal;
  final List<String> activities, teacherNotes;
  final Map<String, ImageRef> images;
  final List<Block> blocks;
  const TopicPack(this.tags, this.goal, this.activities, this.teacherNotes, this.images, this.blocks);

  factory TopicPack.fromJson(Map<String, Object?> j) => TopicPack(
        TopicTags.fromJson(j),
        (j['goal'] as String?) ?? '',
        strList(j['activities']),
        strList(j['teacherNotes']),
        {
          if (j['images'] is Map)
            for (final e in (j['images'] as Map).entries)
              if (e.value is Map) '${e.key}': ImageRef.fromJson('${e.key}', (e.value as Map).cast())
        },
        [
          for (final b in (j['blocks'] as List?) ?? const [])
            if (b is Map) Block.fromJson(b.cast())
        ],
      );
}

class LineDef {
  final String id, role, text;
  final List<String> tags;
  const LineDef(this.id, this.role, this.tags, this.text);
  factory LineDef.fromJson(Map<String, Object?> j) =>
      LineDef((j['id'] as String?) ?? '', (j['role'] as String?) ?? '', strList(j['tags']), (j['text'] as String?) ?? '');
}

class CorePack {
  final List<Word> words;
  final List<Map<String, Object?>> categories; // parsed to Category by Content
  final Map<String, List<LineDef>> lines; // lang -> lines
  final FriendRegistry characters;

  /// The voices a parent can pick for a friend (core pack `voices`).
  final VoiceCatalog voices;
  const CorePack(this.words, this.categories, this.lines, this.characters, {this.voices = VoiceCatalog.empty});

  factory CorePack.fromJson(Map<String, Object?> j) {
    final cats = j['categories'];
    final catList = cats is Map ? cats['categories'] : cats;
    return CorePack(
      Word.listFromJson((j['words'] as List?) ?? const []),
      [
        for (final c in (catList is List ? catList : const []))
          if (c is Map) c.cast<String, Object?>()
      ],
      {
        if (j['lines'] is Map)
          for (final e in (j['lines'] as Map).entries)
            '${e.key}': [
              for (final l in ((e.value is Map ? (e.value as Map)['lines'] : null) as List?) ?? const [])
                if (l is Map) LineDef.fromJson(l.cast())
            ]
      },
      FriendRegistry.fromJson(j['characters']),
      voices: VoiceCatalog.fromJson(j['voices']),
    );
  }
}
