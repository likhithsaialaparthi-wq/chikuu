// The parent's friend settings (LIBRARY-API.md section 11): the voice list
// from the core pack (`voices`) and the parent's renames and voice choices
// (`friendOverrides`), stored on this phone only and merged over the core
// pack's friends. Nothing here is sent to a server.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';

/// One Sarvam speaker a parent can pick (content/voices.json).
class VoiceSpeaker {
  final String id, label, style;
  final bool suggested;
  const VoiceSpeaker({required this.id, required this.label, this.style = '', this.suggested = false});
}

/// The core pack's `voices`: speakers per language and the sample sentence.
class VoiceCatalog {
  /// lang -> sentence with `{name}`.
  final Map<String, String> sample;

  /// lang -> speakers, in file order.
  final Map<String, List<VoiceSpeaker>> speakers;

  const VoiceCatalog({this.sample = const {}, this.speakers = const {}});

  static const empty = VoiceCatalog();

  factory VoiceCatalog.fromJson(Object? j) {
    if (j is! Map) return empty;
    final sample = j['sample'];
    final speakers = j['speakers'];
    return VoiceCatalog(
      sample: {
        if (sample is Map)
          for (final e in sample.entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String
      },
      speakers: {
        if (speakers is Map)
          for (final e in speakers.entries)
            if (e.key is String && e.value is List)
              e.key as String: [
                for (final s in e.value as List)
                  if (s is Map && s['id'] is String)
                    VoiceSpeaker(
                      id: s['id'] as String,
                      label: (s['label'] as String?) ?? s['id'] as String,
                      style: (s['style'] as String?) ?? '',
                      suggested: s['suggested'] == true,
                    )
              ]
      },
    );
  }

  /// The label for a speaker id from any language's list, else the id.
  String labelOf(String id) {
    for (final list in speakers.values) {
      for (final s in list) {
        if (s.id == id) return s.label;
      }
    }
    return id;
  }

  /// The sample sentence in [lang] (else English) with the friend's name.
  String sampleFor(String lang, String name) => (sample[lang] ?? sample['en'] ?? '{name}').replaceAll('{name}', name);
}

/// Letters (any script) and spaces only; English needs 1-20 letters.
final RegExp _lettersAndSpaces = RegExp(r'^[\p{L}\p{M} ]+$', unicode: true);

/// Checks a name the parent typed. Returns the problem to show, or null when
/// the name is fine. [required] is true for English: a name must be given.
String? friendNameProblem(String name, {bool required = true}) {
  final t = name.trim();
  if (t.isEmpty) return required ? 'Type a name.' : null;
  if (!_lettersAndSpaces.hasMatch(t)) return 'Use letters and spaces only.';
  final letters = t.replaceAll(' ', '').runes.length;
  if (letters > 20) return 'Use 20 letters or fewer.';
  return null;
}

/// One friend's override. Every field is optional (null / empty = the library value).
class FriendOverride {
  /// lang -> name. `en` is the parent's English name; other languages optional.
  final Map<String, String> names;

  /// lang -> Sarvam speaker id.
  final Map<String, String> speakers;
  final double? pitch, pace, loudness;

  const FriendOverride({this.names = const {}, this.speakers = const {}, this.pitch, this.pace, this.loudness});

  bool get isEmpty => names.isEmpty && speakers.isEmpty && pitch == null && pace == null && loudness == null;

  factory FriendOverride.fromJson(Map j) {
    final v = j['voice'] is Map ? j['voice'] as Map : const {};
    double? n(Object? o, double Function(num) clamp) => o is num ? clamp(o) : null;
    return FriendOverride(
      names: _cleanMap(j['names']),
      speakers: _cleanMap(v['speakers']),
      pitch: n(v['pitch'], FriendVoice.clampPitch),
      pace: n(v['pace'], FriendVoice.clampPace),
      loudness: n(v['loudness'], FriendVoice.clampLoudness),
    );
  }

  Map<String, Object?> toJson() => {
        if (names.isNotEmpty) 'names': names,
        if (speakers.isNotEmpty || pitch != null || pace != null || loudness != null)
          'voice': {
            if (speakers.isNotEmpty) 'speakers': speakers,
            if (pitch != null) 'pitch': pitch,
            if (pace != null) 'pace': pace,
            if (loudness != null) 'loudness': loudness,
          },
      };

  /// [f] with this override merged over it.
  ///
  /// Names: when the override has an English name, every language shows the
  /// override's name for it, else that English name (a renamed friend is never
  /// called by the old name in another script). Without an English name, each
  /// language falls back to the library name. Voice: each field from the
  /// override, else the library value; speakers merge per language.
  Friend applyTo(Friend f) {
    final en = names['en'];
    final merged = en == null
        ? {...f.names, ...names}
        : {
            for (final lang in {...f.names.keys, ...names.keys}) lang: names[lang] ?? en,
          };
    final v = f.voice;
    return f.copyWith(
      names: merged,
      voice: FriendVoice(
        speakers: {...v.speakers, ...speakers},
        pitch: pitch ?? v.pitch,
        pace: pace ?? v.pace,
        loudness: loudness ?? v.loudness,
      ),
    );
  }
}

/// All the parent's overrides by friend id (`friendOverrides`).
class FriendOverrides {
  final Map<String, FriendOverride> byId;
  const FriendOverrides([this.byId = const {}]);

  static const none = FriendOverrides();

  /// Reads the stored JSON; unreadable input gives no overrides.
  factory FriendOverrides.decode(String? s) {
    if (s == null || s.isEmpty) return none;
    try {
      final j = jsonDecode(s);
      if (j is! Map) return none;
      return FriendOverrides({
        for (final e in j.entries)
          if (e.key is String && e.value is Map) e.key as String: FriendOverride.fromJson(e.value as Map)
      });
    } catch (_) {
      return none;
    }
  }

  String encode() => jsonEncode({for (final e in byId.entries) e.key: e.value.toJson()});

  FriendOverride? operator [](String id) => byId[id];

  /// A copy with [id]'s override replaced; null or empty removes it (Reset).
  FriendOverrides withFriend(String id, FriendOverride? o) => FriendOverrides({
        for (final e in byId.entries)
          if (e.key != id) e.key: e.value,
        if (o != null && !o.isEmpty) id: o,
      });

  /// The registry with every override merged in. Ids not in [r] are ignored.
  FriendRegistry applyTo(FriendRegistry r) {
    if (byId.isEmpty) return r;
    return FriendRegistry([for (final f in r.friends) byId[f.id]?.applyTo(f) ?? f]);
  }
}

/// String map with blank values dropped and values trimmed.
Map<String, String> _cleanMap(Object? o) => {
      if (o is Map)
        for (final e in o.entries)
          if (e.key is String && e.value is String && (e.value as String).trim().isNotEmpty)
            e.key as String: (e.value as String).trim()
    };
