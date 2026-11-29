// The friend registry (content/characters.json, LIBRARY-API.md section 9).
// Text that names a friend holds `{id}`; [FriendRegistry.render] swaps in the
// friend's name for the language at the last step before text is shown or
// spoken. The registry decides names, so friends can be renamed or replaced
// without a code change.

/// Placeholders the app fills itself; never friend ids.
const Set<String> kReservedTokens = {'word', 'w', 'learned', 'practice'};

class Friend {
  final String id;
  final String gender;
  final Map<String, String> names;

  /// Pose key (neutral, happy, thinking, surprised, cheer, wave, sleep) -> art id.
  final Map<String, String> art;
  final String personality;
  final String role;

  const Friend({
    required this.id,
    this.gender = '',
    required this.names,
    this.art = const {},
    this.personality = '',
    this.role = '',
  });

  String name(String lang) => names[lang] ?? names['en'] ?? id;

  factory Friend.fromJson(Map<String, Object?> j) => Friend(
        id: j['id'] as String,
        gender: (j['gender'] as String?) ?? '',
        names: _strMap(j['names']),
        art: _strMap(j['art']),
        personality: (j['personality'] as String?) ?? '',
        role: (j['role'] as String?) ?? '',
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
