// The parent's library filter (LIBRARY-API section 6, spec section 7).
// Stored on the phone only; never sent anywhere.
import 'dart:convert';

import 'models.dart';

class ParentFilter {
  final int ageMin, ageMax;

  /// Chosen traditions / regions. Empty = no specific choice: only topics
  /// tagged "all" match.
  final Set<String> traditions, regions;

  /// Topic ids and areas switched off by hand.
  final Set<String> offTopics, offAreas;

  /// Extra languages the parent has switched on. A one-language topic
  /// (`lang`) is offered when its language is the session language or is on here.
  final Set<String> langs;

  const ParentFilter({
    this.ageMin = 3,
    this.ageMax = 8,
    this.traditions = const {},
    this.regions = const {},
    this.offTopics = const {},
    this.offAreas = const {},
    this.langs = const {},
  });

  static bool _tagMatch(List<String> tags, Set<String> chosen) =>
      tags.isEmpty || tags.contains('all') || tags.any(chosen.contains);

  /// Age ranges overlap AND tradition AND region AND language AND not switched off.
  bool matches(TopicTags t, String lang) =>
      t.agesMin <= ageMax &&
      t.agesMax >= ageMin &&
      _tagMatch(t.tradition, traditions) &&
      _tagMatch(t.region, regions) &&
      (t.languages.contains(lang) || (t.lang != null && (t.lang == lang || langs.contains(t.lang)))) &&
      !offTopics.contains(t.id) &&
      !offAreas.contains(t.area);

  /// Matching topics, the ones for [month] (1-12) first. Months only sort.
  List<TopicTags> apply(List<TopicTags> all, String lang, int month) {
    final key = _months[month - 1];
    final out = all.where((t) => matches(t, lang)).toList();
    int rank(TopicTags t) => t.months.contains(key) ? 0 : 1;
    out.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      return r != 0 ? r : a.titleFor('en').compareTo(b.titleFor('en')); // parent side is English
    });
    return out;
  }

  static const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

  ParentFilter copyWith(
          {int? ageMin, int? ageMax, Set<String>? traditions, Set<String>? regions, Set<String>? offTopics, Set<String>? offAreas, Set<String>? langs}) =>
      ParentFilter(
        ageMin: ageMin ?? this.ageMin,
        ageMax: ageMax ?? this.ageMax,
        traditions: traditions ?? this.traditions,
        regions: regions ?? this.regions,
        offTopics: offTopics ?? this.offTopics,
        offAreas: offAreas ?? this.offAreas,
        langs: langs ?? this.langs,
      );

  String encode() => jsonEncode({
        'ageMin': ageMin,
        'ageMax': ageMax,
        'traditions': traditions.toList(),
        'regions': regions.toList(),
        'offTopics': offTopics.toList(),
        'offAreas': offAreas.toList(),
        'langs': langs.toList(),
      });

  static ParentFilter decode(String? s) {
    if (s == null) return const ParentFilter();
    try {
      final j = jsonDecode(s) as Map;
      return ParentFilter(
        ageMin: (j['ageMin'] as num?)?.toInt() ?? 3,
        ageMax: (j['ageMax'] as num?)?.toInt() ?? 8,
        traditions: strList(j['traditions']).toSet(),
        regions: strList(j['regions']).toSet(),
        offTopics: strList(j['offTopics']).toSet(),
        offAreas: strList(j['offAreas']).toSet(),
        langs: strList(j['langs']).toSet(),
      );
    } catch (_) {
      return const ParentFilter();
    }
  }
}

/// English names of library languages for parent screens (parent side is English only).
const Map<String, String> kLangNamesEn = {'en': 'English', 'te': 'Telugu', 'hi': 'Hindi', 'kn': 'Kannada'};

/// Distinct non-"all" values of a tag across topics, for the filter chips.
List<String> tagValues(List<TopicTags> topics, List<String> Function(TopicTags) f) =>
    ({for (final t in topics) ...f(t)}..remove('all')).toList()..sort();
