// Relay protocol v1: TV and phone meet through the server when they are not
// on the same Wi-Fi (a TV running the web app in its browser cannot accept
// connections). Both connect out to `wss://<host>/relay`:
//
//   TV:    /relay?role=tv&id=<tvId>        -> {"relay":"code","code":"1234"}
//   phone: /relay?role=phone&code=1234     -> {"relay":"joined","id":"<tvId>","code":"1234"}
//          /relay?role=phone&id=<tvId>        (same answer; TV gets {"relay":"phone-joined"})
//
// Control frames are JSON objects with a "relay" key; every other text frame
// is a normal codec frame (codec.dart), piped verbatim between TV and phone.
// Errors: {"relay":"error","reason":"no-tv"|"bad-request"|"slow-down"}, then
// close. A new phone replaces the old one (old phone gets "replaced"). Phone
// leaves -> TV gets "phone-left"; TV leaves -> phone gets "tv-left".
import 'dart:convert';

/// The relay used when no RELAY_URL is given at build time.
const String defaultRelayUrl = 'wss://chikuu.nohumans.in/relay';

/// Reasons in a relay error frame.
abstract final class RelayReason {
  static const noTv = 'no-tv', badRequest = 'bad-request', slowDown = 'slow-down';
}

/// Where the TV connects: `<base>?role=tv&id=<tvId>`.
Uri relayTvUri(String base, String tvId) => _withQuery(base, {'role': 'tv', 'id': tvId});

/// Where the phone connects: by the code the TV shows, or (reconnect) by the
/// TV's id. Exactly one of [code] and [id] is given.
Uri relayPhoneUri(String base, {String? code, String? id}) {
  if ((code == null) == (id == null)) throw ArgumentError('give exactly one of code and id');
  return _withQuery(base, {'role': 'phone', 'code': ?code, 'id': ?id});
}

Uri _withQuery(String base, Map<String, String> q) {
  final u = Uri.parse(base);
  return u.replace(queryParameters: {...u.queryParameters, ...q});
}

/// A relay control frame (not a codec frame).
sealed class RelayControl {
  const RelayControl();
  Map<String, Object?> toJson();
}

/// To the TV: the 4-digit code it shows (kept for this connection).
class RelayCode extends RelayControl {
  final String code;
  const RelayCode(this.code);
  @override
  Map<String, Object?> toJson() => {'relay': 'code', 'code': code};
}

/// To the phone: it reached the TV [id], whose code is [code].
class RelayJoined extends RelayControl {
  final String id, code;
  const RelayJoined({required this.id, required this.code});
  @override
  Map<String, Object?> toJson() => {'relay': 'joined', 'id': id, 'code': code};
}

/// To the TV: a phone joined (a new one replaces the old one).
class RelayPhoneJoined extends RelayControl {
  const RelayPhoneJoined();
  @override
  Map<String, Object?> toJson() => {'relay': 'phone-joined'};
}

/// To the TV: the phone left.
class RelayPhoneLeft extends RelayControl {
  const RelayPhoneLeft();
  @override
  Map<String, Object?> toJson() => {'relay': 'phone-left'};
}

/// To the phone: the TV left.
class RelayTvLeft extends RelayControl {
  const RelayTvLeft();
  @override
  Map<String, Object?> toJson() => {'relay': 'tv-left'};
}

/// To the old phone: another phone joined this TV.
class RelayReplaced extends RelayControl {
  const RelayReplaced();
  @override
  Map<String, Object?> toJson() => {'relay': 'replaced'};
}

/// The relay refused ([RelayReason]); it closes the socket after this.
class RelayError extends RelayControl {
  final String reason;
  const RelayError(this.reason);
  @override
  Map<String, Object?> toJson() => {'relay': 'error', 'reason': reason};
}

/// A control frame of a kind this version does not know (ignored).
class RelayUnknown extends RelayControl {
  final String kind;
  const RelayUnknown(this.kind);
  @override
  Map<String, Object?> toJson() => {'relay': kind};
}

/// One text frame for [c].
String encodeRelayControl(RelayControl c) => jsonEncode(c.toJson());

/// True when [frame] is a relay control frame (a JSON object with a "relay"
/// key); false for codec frames and anything else.
bool isRelayControl(String frame) => _controlMap(frame) != null;

/// The control frame in [frame], or null when it is not one (a codec frame,
/// junk). A control frame with missing fields is a [RelayUnknown].
RelayControl? parseRelayControl(String frame) {
  final m = _controlMap(frame);
  if (m == null) return null;
  final kind = m['relay'];
  if (kind is! String) return const RelayUnknown('');
  final code = m['code'], id = m['id'], reason = m['reason'];
  return switch (kind) {
    'code' when code is String && code.isNotEmpty => RelayCode(code),
    'joined' when id is String && id.isNotEmpty && code is String => RelayJoined(id: id, code: code),
    'phone-joined' => const RelayPhoneJoined(),
    'phone-left' => const RelayPhoneLeft(),
    'tv-left' => const RelayTvLeft(),
    'replaced' => const RelayReplaced(),
    'error' => RelayError(reason is String ? reason : ''),
    _ => RelayUnknown(kind),
  };
}

Map<String, Object?>? _controlMap(String frame) {
  // Cheap test first: codec frames are the common case and never carry "relay".
  if (!frame.contains('"relay"')) return null;
  try {
    final j = jsonDecode(frame);
    return j is Map<String, Object?> && j.containsKey('relay') ? j : null;
  } catch (_) {
    return null;
  }
}
