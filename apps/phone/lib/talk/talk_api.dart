// Live talk's safe server routes (chikuu/server, /talk/*):
//
//   POST /talk/register  X-App-Key: <APP_KEY>  {installId}  -> {token, exp}
//   POST /talk/reply     Bearer <install token>             -> {reply, lang, flagged, reason?, lineId?, sig, exp}
//   POST /talk/tts       Bearer <install token>             -> audio/wav
//
// The install token lasts 30 days; it is stored on the phone with a random
// install id (made once) and fetched again when it has expired or a route
// answers 401. Only the child's transcript (nickname replaced by {child}) and
// the conversation so far are sent; the server picks the friend's voice.
// `sig` ("<exp>.<hmac>") is opaque: sent back exactly as received; `exp` is
// Unix seconds. /talk/tts answers a bad or expired sig with 401 bad_sig (no
// new registration: the friend says the fallback line).
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import 'tts_client.dart' show wavDurationMs;

/// One message of the conversation so far (kept in memory only). A friend
/// turn keeps the server's [sig]: the server drops unsigned friend turns.
@immutable
class TalkTurn {
  final String role; // 'user' | 'friend'
  final String text;
  final String? sig;
  const TalkTurn.user(this.text)
      : role = 'user',
        sig = null;
  const TalkTurn.friend(this.text, {this.sig}) : role = 'friend';

  Map<String, String> toJson() => {'role': role, 'text': text, 'sig': ?sig};

  @override
  bool operator ==(Object other) => other is TalkTurn && other.role == role && other.text == text && other.sig == sig;
  @override
  int get hashCode => Object.hash(role, text, sig);
  @override
  String toString() => 'TalkTurn($role, $text)';
}

/// The friend's approved line. [sig] and [exp] go back to the TTS route
/// unchanged with [text], so the server speaks only lines it approved.
@immutable
class FriendReply {
  final String text;
  final String lang;
  final bool flagged;
  final String? reason;
  final String? lineId;
  final String? sig;
  final Object? exp;
  const FriendReply(this.text, {required this.lang, this.flagged = false, this.reason, this.lineId, this.sig, this.exp});

  /// The safety filter thinks the child may be upset: the parent gets a note.
  bool get distress => flagged && (reason == 'distress' || lineId == 'tell_grownup');
}

/// A route failed: [kind] is `timeout`, `network`, `empty`, `bad_audio`,
/// `register_<status>` or `http_<status>` (never the child's words).
class TalkException implements Exception {
  final String kind;
  const TalkException(this.kind);
  @override
  String toString() => 'TalkException($kind)';
}

/// The friend's brain and voice for one talk session.
abstract interface class TalkBackend {
  /// The friend's reply to [text] (nickname already replaced by `{child}`).
  /// [scrub] lists spellings of the child's nickname for the server to remove.
  Future<FriendReply> reply(
      {required String text, required String lang, required List<TalkTurn> history, List<String> scrub, int? age});

  /// WAV bytes of [reply] spoken in the friend's voice.
  Future<Uint8List> speak(FriendReply reply);

  /// Frees the connection; the backend is not used afterwards.
  void close();
}

/// An install token and when it stops working.
@immutable
class InstallToken {
  final String token;
  final DateTime exp;
  const InstallToken(this.token, this.exp);
}

/// Where the install id and token live on the phone.
abstract interface class TalkTokenStore {
  /// The install id, made (random) and saved on first use.
  Future<String> installId();
  Future<InstallToken?> read();
  Future<void> write(InstallToken? t);
}

/// [TalkTokenStore] in the app's shared preferences (the store [Prefs] uses).
class PrefsTalkTokenStore implements TalkTokenStore {
  static const _idKey = 'talk_install_id', _tokenKey = 'talk_token', _expKey = 'talk_token_exp';

  @override
  Future<String> installId() async {
    final p = await SharedPreferences.getInstance();
    final had = p.getString(_idKey);
    if (had != null && had.isNotEmpty) return had;
    final id = newInstallId();
    await p.setString(_idKey, id);
    return id;
  }

  @override
  Future<InstallToken?> read() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString(_tokenKey), exp = p.getInt(_expKey);
    if (t == null || t.isEmpty || exp == null) return null;
    return InstallToken(t, DateTime.fromMillisecondsSinceEpoch(exp));
  }

  @override
  Future<void> write(InstallToken? t) async {
    final p = await SharedPreferences.getInstance();
    if (t == null) {
      await p.remove(_tokenKey);
      await p.remove(_expKey);
    } else {
      await p.setString(_tokenKey, t.token);
      await p.setInt(_expKey, t.exp.millisecondsSinceEpoch);
    }
  }
}

/// 128 random bits as hex.
String newInstallId([Random? rnd]) {
  final r = rnd ?? Random.secure();
  return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// `{exp}` from the server as a time: epoch seconds or milliseconds, or an ISO date.
DateTime? parseExp(Object? exp) {
  if (exp is num) {
    final n = exp.toInt();
    return DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000);
  }
  if (exp is String) {
    final n = int.tryParse(exp);
    return n != null ? parseExp(n) : DateTime.tryParse(exp);
  }
  return null;
}

/// Base URL without trailing slashes; throws [ArgumentError] when a release
/// build is given a non-https backend.
String _checkedBase(String baseUrl, bool release) {
  if (!AppConfig.backendAllowed(baseUrl, release: release)) {
    throw ArgumentError.value(baseUrl, 'baseUrl', 'release builds talk only to https backends');
  }
  return baseUrl.replaceFirst(RegExp(r'/+$'), '');
}

/// The phone's install token: registers with the app key, keeps the token
/// until it expires (or a route refuses it), one registration at a time.
class InstallAuth {
  final String _base;
  final String appKey;
  final TalkTokenStore store;
  final Duration timeout;
  final DateTime Function() _now;
  final http.Client _http;

  /// A token this close to its expiry is fetched again.
  static const margin = Duration(minutes: 5);

  InstallAuth({
    required String baseUrl,
    required this.appKey,
    required this.store,
    http.Client? client,
    this.timeout = const Duration(seconds: 6),
    DateTime Function()? now,
    bool release = kReleaseMode,
  })  : _base = _checkedBase(baseUrl, release),
        _http = client ?? http.Client(),
        _now = now ?? DateTime.now;

  InstallToken? _token;
  bool _loaded = false;

  /// The server turned live talk off for this phone: the install was revoked
  /// (403 at /talk/register) or the server has no AI model (501 at
  /// /talk/reply). Live talk shows as unavailable until the app restarts.
  bool off = false;
  Future<String>? _registering;

  /// A valid install token (registers when there is none or it expired).
  Future<String> token() async {
    if (!_loaded) {
      _token ??= await store.read();
      _loaded = true;
    }
    final t = _token;
    if (t != null && t.exp.isAfter(_now().add(margin))) return t.token;
    return _registering ??= _register().whenComplete(() => _registering = null);
  }

  /// [refused] was turned away (401): forget it and register again (once,
  /// even when several calls were refused together).
  Future<String> renew(String refused) {
    if (_token?.token == refused) {
      _token = null;
      unawaited(store.write(null).catchError((_) {}));
    }
    _loaded = true;
    return token();
  }

  Future<String> _register() async {
    if (off) throw const TalkException('unavailable');
    final http.Response r;
    try {
      r = await _http
          .post(Uri.parse('$_base/talk/register'),
              headers: {'X-App-Key': appKey, 'content-type': 'application/json'},
              body: jsonEncode({'installId': await store.installId()}))
          .timeout(timeout);
    } on TimeoutException {
      throw const TalkException('timeout');
    } catch (_) {
      throw const TalkException('network');
    }
    if (r.statusCode == 403) {
      off = true;
      throw const TalkException('revoked');
    }
    if (r.statusCode != 200) throw TalkException('register_${r.statusCode}');
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final token = j is Map ? j['token'] : null;
      final exp = parseExp(j is Map ? j['exp'] : null);
      if (token is String && token.isNotEmpty && exp != null) {
        final t = _token = InstallToken(token, exp);
        await store.write(t);
        return token;
      }
    } catch (_) {}
    throw const TalkException('register_empty');
  }
}

/// `/talk/reply` and `/talk/tts` for the friend [friendId].
class SafeTalkBackend implements TalkBackend {
  final String _base;
  final String friendId;
  final InstallAuth auth;
  final Duration timeout;
  final http.Client _http;

  SafeTalkBackend({
    required String baseUrl,
    required this.friendId,
    required this.auth,
    http.Client? client,
    this.timeout = const Duration(seconds: 6),
    bool release = kReleaseMode,
  })  : _base = _checkedBase(baseUrl, release),
        _http = client ?? http.Client();

  /// The server takes `te`, not `te-IN` (speech-to-text keeps the -IN form).
  static String _serverLang(String lang) => lang.split('-').first;

  @override
  void close() => _http.close();

  @override
  Future<FriendReply> reply(
      {required String text,
      required String lang,
      required List<TalkTurn> history,
      List<String> scrub = const [],
      int? age}) async {
    final r = await _post('/talk/reply', {
      'friendId': friendId,
      'lang': _serverLang(lang),
      'age': ?age,
      'text': text,
      'history': [for (final t in history) t.toJson()],
      'scrub': scrub,
    });
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (j is Map) {
        final reply = j['reply'], sig = j['sig'];
        if (reply is String && reply.trim().isNotEmpty) {
          return FriendReply(
            reply,
            lang: j['lang'] is String ? j['lang'] as String : lang,
            flagged: j['flagged'] == true,
            reason: j['reason'] is String ? j['reason'] as String : null,
            lineId: j['lineId'] is String ? j['lineId'] as String : null,
            sig: sig is String ? sig : null,
            exp: j['exp'],
          );
        }
      }
    } catch (_) {}
    throw const TalkException('empty');
  }

  @override
  Future<Uint8List> speak(FriendReply reply) async {
    final r = await _post('/talk/tts', {
      'friendId': friendId,
      'lang': _serverLang(reply.lang),
      'text': reply.text,
      'sig': reply.sig,
      'exp': reply.exp,
    });
    if (wavDurationMs(r.bodyBytes) == null) throw const TalkException('bad_audio');
    return r.bodyBytes;
  }

  /// POST with the install token; a 401 renews the token and tries once more.
  Future<http.Response> _post(String path, Map<String, Object?> body) async {
    final uri = Uri.parse('$_base$path');
    final json = jsonEncode(body);
    var token = await auth.token();
    for (var attempt = 0;; attempt++) {
      final http.Response r;
      try {
        r = await _http
            .post(uri, headers: {'Authorization': 'Bearer $token', 'content-type': 'application/json'}, body: json)
            .timeout(timeout);
      } on TimeoutException {
        throw const TalkException('timeout');
      } catch (_) {
        throw const TalkException('network');
      }
      if (r.statusCode == 401 && _errorCode(r) == 'bad_sig') throw const TalkException('bad_sig'); // not the token
      if (r.statusCode == 401 && attempt == 0) {
        token = await auth.renew(token);
        continue;
      }
      if (r.statusCode == 501) {
        auth.off = true;
        throw const TalkException('unavailable');
      }
      if (r.statusCode != 200) throw TalkException('http_${r.statusCode}');
      return r;
    }
  }

  static String? _errorCode(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final e = j is Map ? j['error'] : null;
      final code = e is Map ? e['code'] : e;
      return code is String ? code : null;
    } catch (_) {
      return null;
    }
  }
}
