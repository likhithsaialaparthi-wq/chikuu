// TV discovery on the local network (replaces typing the TV's IP:port).
// The phone sends a find message by UDP broadcast to port 47801; every Chikuu
// TV that hears it answers the sender directly with its id, name and the
// port its WebSocket link is on right now. Separate from the WebSocket packet
// protocol (codec.dart), which does not change.
import 'dart:convert';

/// UDP port the TV listens on for find messages.
const int discoveryPort = 47801;
const int discoveryVersion = 1;

const String _findType = 'chikuu-find';
const String _tvType = 'chikuu-tv';

/// A TV's answer to a find message.
class TvAnnounce {
  /// Stable id of the TV (kept across restarts).
  final String id;
  final String name;

  /// The TV's current WebSocket port.
  final int port;
  const TvAnnounce({required this.id, required this.name, required this.port});

  @override
  bool operator ==(Object other) => other is TvAnnounce && other.id == id && other.name == name && other.port == port;
  @override
  int get hashCode => Object.hash(id, name, port);
  @override
  String toString() => 'TvAnnounce($id, $name, $port)';
}

/// The phone's find message, as datagram bytes.
List<int> encodeFind() => utf8.encode(jsonEncode({'t': _findType, 'v': discoveryVersion}));

/// True when [data] is a find message of this version. Anything else is ignored.
bool isFind(List<int> data) {
  final m = _decode(data);
  return m != null && m['t'] == _findType && m['v'] == discoveryVersion;
}

/// The TV's answer, as datagram bytes.
List<int> encodeTvAnnounce(TvAnnounce a) =>
    utf8.encode(jsonEncode({'t': _tvType, 'v': discoveryVersion, 'id': a.id, 'name': a.name, 'port': a.port}));

/// The TV's answer, or null for anything else (other type or version, bad
/// JSON, missing id, bad port).
TvAnnounce? parseTvAnnounce(List<int> data) {
  final m = _decode(data);
  if (m == null || m['t'] != _tvType || m['v'] != discoveryVersion) return null;
  final id = m['id'], name = m['name'], port = m['port'];
  if (id is! String || id.isEmpty || name is! String || port is! int || port < 1 || port > 65535) return null;
  return TvAnnounce(id: id, name: name, port: port);
}

Map<String, Object?>? _decode(List<int> data) {
  if (data.length > 2048) return null;
  try {
    final j = jsonDecode(utf8.decode(data));
    return j is Map<String, Object?> ? j : null;
  } catch (_) {
    return null;
  }
}
