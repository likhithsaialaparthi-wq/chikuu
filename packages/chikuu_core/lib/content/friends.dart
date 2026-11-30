// The friend registry (content/characters.json, LIBRARY-API.md section 9).
// Text that names a friend holds `{id}`; [FriendRegistry.render] swaps in the
// friend's name for the language at the last step before text is shown or
// spoken. The registry decides names, so friends can be renamed or replaced
// without a code change.

/// Placeholders the app fills itself; never friend ids.
const Set<String> kReservedTokens = {'word', 'w', 'learned', 'practice'};

/// A friend's voice settings (LIBRARY-API.md section 9): the Sarvam speaker
/// per language plus pitch, pace and loudness. Values are clamped to Sarvam's
/// ranges.
class FriendVoice {
  static const pitchMin = -0.5, pitchMax = 0.5;
  static const paceMin = 0.5, paceMax = 2.0;
  static const loudnessMin = 0.1, loudnessMax = 2.5;

  /// lang -> Sarvam speaker id. A language not listed uses the backend default.
  final Map<String, String> speakers;
  final double pitch, pace, loudness;

  const FriendVoice({this.speakers = const {}, this.pitch = 0, this.pace = 1, this.loudness = 1});

  /// No speakers, pitch 0, pace 1, loudness 1.
  static const standard = FriendVoice();

  static double clampPitch(num v) => v.toDouble().clamp(pitchMin, pitchMax);
  static double clampPace(num v) => v.toDouble().clamp(paceMin, paceMax);
  static double clampLoudness(num v) => v.toDouble().clamp(loudnessMin, loudnessMax);

  factory FriendVoice.fromJson(Object? j) {
    if (j is! Map) return standard;
    num? n(String k) => j[k] is num ? j[k] as num : null;
    return FriendVoice(
      speakers: _strMap(j['speakers']),
      pitch: clampPitch(n('pitch') ?? 0),
      pace: clampPace(n('pace') ?? 1),
      loudness: clampLoudness(n('loudness') ?? 1),
    );
  }

  Map<String, Object?> toJson() => {'speakers': speakers, 'pitch': pitch, 'pace': pace, 'loudness': loudness};
}

class Friend {
  final String id;
  final String gender;
  final Map<String, String> names;

  /// Pose key (neutral, happy, thinking, surprised, cheer, wave, sleep) -> art id.
  final Map<String, String> art;
  final String personality;
  final String role;
  final FriendVoice voice;

  const Friend({
    required this.id,
    this.gender = '',
    required this.names,
    this.art = const {},
    this.personality = '',
    this.role = '',
    this.voice = FriendVoice.standard,
  });

  String name(String lang) => names[lang] ?? names['en'] ?? id;

  factory Friend.fromJson(Map<String, Object?> j) => Friend(
        id: j['id'] as String,
        gender: (j['gender'] as String?) ?? '',
        names: _strMap(j['names']),
        art: _strMap(j['art']),
        personality: (j['personality'] as String?) ?? '',
        role: (j['role'] as String?) ?? '',
        voice: FriendVoice.fromJson(j['voice']),
      );

  /// The same friend with other names or voice (the parent's rename, on the phone).
  Friend copyWith({Map<String, String>? names, FriendVoice? voice}) => Friend(
        id: id,
        gender: gender,
        names: names ?? this.names,
        art: art,
        personality: personality,
        role: role,
        voice: voice ?? this.voice,
      );

  /// What the TV needs (no personality text).
  Map<String, Object?> toLinkJson() => {'id': id, 'gender': gender, 'names': names, 'art': art};
}

class FriendRegistry {
  final List<Friend> friends;
  const FriendRegistry(this.friends);

  /// Reads the `characters.json` object (or a core pack's `characters`).
  /// Accepts `{"friends": [...]}` or a bare list. Bad entries are skipped.
  factory FriendRegistry.fromJson(Object? j) {
    final list = j is Map ? j['friends'] : j;
    if (list is! List) return const FriendRegistry([]);
    final out = <Friend>[];
    for (final e in list) {
      if (e is! Map || e['id'] is! String) continue;
      final id = e['id'] as String;
      if (kReservedTokens.contains(id)) continue;
      out.add(Friend.fromJson(e.cast<String, Object?>()));
    }
    return FriendRegistry(out);
  }

  bool get isEmpty => friends.isEmpty;

  /// The first friend: the greeting speaker and the default actor.
  Friend? get lead => friends.isEmpty ? null : friends.first;

  Friend? byId(String id) {
    for (final f in friends) {
      if (f.id == id) return f;
    }
    return null;
  }

  static final RegExp _token = RegExp(r'\{([A-Za-z0-9_-]+)\}');

  /// Replaces `{id}` with the friend's name in [lang] (fallback `en`).
  /// Leaves reserved placeholders and unknown `{x}` alone.
  String render(String text, String lang) {
    if (!text.contains('{')) return text;
    return text.replaceAllMapped(_token, (m) {
      final f = byId(m.group(1)!);
      return f == null ? m.group(0)! : f.name(lang);
    });
  }

  List<Object?> toLinkJson() => [for (final f in friends) f.toLinkJson()];
}

Map<String, String> _strMap(Object? o) {
  if (o is! Map) return const {};
  return {
    for (final e in o.entries)
      if (e.key is String && e.value is String) e.key as String: e.value as String
  };
}
