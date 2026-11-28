// Content model for words.json (LLD 15.2).

enum AgeBand {
  a3to5('3-5'),
  a6to8('6-8');

  final String label;
  const AgeBand(this.label);
  static AgeBand parse(String s) => s.startsWith('3') ? a3to5 : a6to8;
}

class WordLang {
  final String? script;
  final String roman;
  final List<String> aliases;
  final String? audio;
  const WordLang({this.script, required this.roman, required this.aliases, this.audio});

  factory WordLang.fromJson(Map<String, Object?> j) => WordLang(
        script: j['script'] as String?,
        roman: j['roman'] as String,
        aliases: ((j['aliases'] as List?) ?? const []).cast<String>(),
        audio: j['audio'] as String?,
      );

  /// What to show on a card: the script if there is one, otherwise the roman form.
  String get display => script ?? roman;
}

class Word {
  final String id;
  final String? image;
  final List<String> categories;
  final Map<String, WordLang> langs; // 'te' | 'hi' | 'en'

  const Word({required this.id, this.image, this.categories = const [], required this.langs});

  factory Word.fromJson(Map<String, Object?> j) {
    final langs = <String, WordLang>{};
    for (final l in const ['te', 'hi', 'en']) {
      final v = j[l];
      if (v is Map) langs[l] = WordLang.fromJson(v.cast<String, Object?>());
    }
    return Word(
      id: j['id'] as String,
      image: j['image'] as String?,
      categories: ((j['categories'] as List?) ?? const []).cast<String>(),
      langs: langs,
    );
  }

  static List<Word> listFromJson(List<Object?> j) =>
      j.map((e) => Word.fromJson((e as Map).cast<String, Object?>())).toList();

  /// Aliases for a session language ('te' | 'hi' | 'en'); always includes the roman form.
  List<String> aliasesFor(String lang) {
    final l = langs[lang];
    if (l == null) return const [];
    return {l.roman, ...l.aliases, ?l.script}.toList();
  }

  String displayFor(String lang) => langs[lang]?.display ?? id;
}

/// Short language code from a locale tag: 'te-IN' -> 'te'.
String shortLang(String lang) => lang.split(RegExp('[-_]')).first.toLowerCase();
