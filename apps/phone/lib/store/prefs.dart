// On-phone storage (LLD 14, simplified for the demo): shared_preferences
// instead of Drift + secure storage. Holds no audio and no transcripts.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A parent who can open the parent space: a name and a hashed 4-digit PIN.
typedef ParentProfile = ({String name, String pinHash});

class Prefs {
  final SharedPreferences _p;
  Prefs._(this._p);

  static Future<Prefs> open() async => Prefs._(await SharedPreferences.getInstance());

  String get phoneId {
    var id = _p.getString('phone_id');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
      _p.setString('phone_id', id);
    }
    return id;
  }

  // consent (version + time + named services)
  bool get hasConsent => _p.getString('consent') != null;
  Future<void> saveConsent() => _p.setString(
      'consent',
      jsonEncode({
        'version': '1',
        'accepted_at': DateTime.now().millisecondsSinceEpoch,
        'scopes': ['Sarvam', 'Wispr', 'Google'],
      }));

  // child profile
  String get nickname => _p.getString('nickname') ?? '';
  set nickname(String v) => _p.setString('nickname', v);
  String get ageBand => _p.getString('age_band') ?? '3-5';
  set ageBand(String v) => _p.setString('age_band', v);
  String get lang => _p.getString('lang') ?? 'te';
  set lang(String v) => _p.setString('lang', v);

  // first open done (the start animation says "Welcome back!" after it)
  bool get openedBefore => _p.getBool('opened_before') ?? false;
  set openedBefore(bool v) => _p.setBool('opened_before', v);

  // library filter (ParentFilter json; phone only, never sent)
  String? get libraryFilter => _p.getString('library_filter');
  Future<void> setLibraryFilter(String v) => _p.setString('library_filter', v);

  // the parent's friend renames and voices (FriendOverrides json; phone only, never sent)
  String? get friendOverrides => _p.getString('friend_overrides');
  Future<void> setFriendOverrides(String v) => _p.setString('friend_overrides', v);

  // TV
  String? get tvHost => _p.getString('tv_host');
  int? get tvPort => _p.getInt('tv_port');
  String? get tvToken => _p.getString('tv_token');
  String? get tvName => _p.getString('tv_name');

  /// The TV's stable id from discovery: finds it again when its address or port changes.
  String? get tvId => _p.getString('tv_id');
  Future<void> saveTv({required String host, required int port, String? id}) async {
    await _p.setString('tv_host', host);
    await _p.setInt('tv_port', port);
    if (id != null) await _p.setString('tv_id', id);
    await _p.remove('tv_relay'); // a TV is either on the Wi-Fi or behind the relay
  }

  /// True when the saved TV is reached through the server relay (by its id).
  bool get tvRelay => (_p.getBool('tv_relay') ?? false) && tvId != null;

  /// Saves a TV reached through the relay: its id, no address. A different
  /// TV than the saved one drops the old token (it belongs to that TV).
  Future<void> saveRelayTv(String id) async {
    if (tvId != id) await _p.remove('tv_token');
    await _p.remove('tv_host');
    await _p.remove('tv_port');
    await _p.setString('tv_id', id);
    await _p.setBool('tv_relay', true);
  }

  Future<void> setTvToken(String? t) => t == null ? _p.remove('tv_token') : _p.setString('tv_token', t);
  Future<void> setTvName(String n) => _p.setString('tv_name', n);
  Future<void> forgetTv() async {
    for (final k in ['tv_host', 'tv_port', 'tv_token', 'tv_name', 'tv_id', 'tv_relay']) {
      await _p.remove(k);
    }
  }

  // word progress: needs-practice ids per language
  List<String> needsPractice(String lang) => _p.getStringList('np_$lang') ?? const [];
  Future<void> setNeedsPractice(String lang, List<String> ids) => _p.setStringList('np_$lang', ids);

  // parent profiles (PIN lock for the parent space; phone only, never sent)
  List<ParentProfile> get parentProfiles {
    final raw = _p.getString('parent_profiles');
    if (raw == null) return const [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['name'] is String && e['pin'] is String) (name: e['name'] as String, pinHash: e['pin'] as String)
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Adds the parent, or replaces the PIN of the parent with the same name.
  Future<void> saveParentProfile(String name, String pin) {
    final list = [
      for (final p in parentProfiles)
        if (p.name != name) p,
      (name: name, pinHash: hashPin(pin)),
    ];
    return _p.setString('parent_profiles', jsonEncode([for (final p in list) {'name': p.name, 'pin': p.pinHash}]));
  }

  bool checkPin(String name, String pin) => parentProfiles.any((p) => p.name == name && p.pinHash == hashPin(pin));

  /// One-way hash of a PIN (the PIN itself is never stored).
  static String hashPin(String pin) => sha256.convert(utf8.encode('chikuu-parent-pin:$pin')).toString();

  // parent switches (stored only; nothing calls a live voice service)
  bool get aiVoiceOn => _p.getBool('ai_voice_on') ?? false;
  set aiVoiceOn(bool v) => _p.setBool('ai_voice_on', v);
  // live talk with the friend (test only; needs BACKEND_URL and BACKEND_TOKEN)
  bool get liveTalkOn => _p.getBool('live_talk_on') ?? false;
  set liveTalkOn(bool v) => _p.setBool('live_talk_on', v);
  bool get useTv => _p.getBool('use_tv') ?? true;
  set useTv(bool v) => _p.setBool('use_tv', v);

  Future<void> deleteEverything() => _p.clear();
}
