// Envelope codec (LLD section 2.1): {"v":1, "t":"cue", "id":"c7f2-42", "body":{...}}
import 'dart:convert';
import 'dart:math';

import 'packets.dart';

const int protocolVersion = 1;
const int maxFrameBytes = 16 * 1024;

/// Makes envelope ids: `<connectionId>-<counter>`, connectionId = 4 random hex chars.
class PacketIds {
  final String connectionId;
  int _n = 0;
  PacketIds({Random? random})
      : connectionId = (random ?? Random.secure())
            .nextInt(0x10000)
            .toRadixString(16)
            .padLeft(4, '0');
  String next() => '$connectionId-${++_n}';
}

sealed class Decoded {
  const Decoded();
}

class DecodedPacket extends Decoded {
  final String id;
  final Packet packet;
  const DecodedPacket(this.id, this.packet);
}

/// `v` was not 1. The TV replies error{code:"version"} and closes.
class DecodedVersionMismatch extends Decoded {
  final Object? v;
  const DecodedVersionMismatch(this.v);
}

/// Unknown `t`: log and ignore.
class DecodedUnknown extends Decoded {
  final String t;
  const DecodedUnknown(this.t);
}

class DecodedMalformed extends Decoded {
  final String reason;
  const DecodedMalformed(this.reason);
}

class Codec {
  final PacketIds ids;
  Codec({PacketIds? ids}) : ids = ids ?? PacketIds();

  /// Encodes [p] into one text frame. Throws [ArgumentError] above 16 KB.
  String encode(Packet p) {
    final s = jsonEncode({'v': protocolVersion, 't': p.type, 'id': ids.next(), 'body': p.toBody()});
    if (utf8.encode(s).length > maxFrameBytes) {
      throw ArgumentError('frame over $maxFrameBytes bytes (${p.type})');
    }
    return s;
  }

  static Decoded decode(String frame) {
    if (utf8.encode(frame).length > maxFrameBytes) return const DecodedMalformed('frame too big');
    Object? j;
    try {
      j = jsonDecode(frame);
    } on FormatException catch (e) {
      return DecodedMalformed('bad json: ${e.message}');
    }
    if (j is! Map) return const DecodedMalformed('not an object');
    final m = j.cast<String, Object?>();
    if (m['v'] != protocolVersion) return DecodedVersionMismatch(m['v']);
    final t = m['t'];
    final id = m['id'];
    final body = m['body'] ?? const <String, Object?>{};
    if (t is! String || id is! String || body is! Map) {
      return const DecodedMalformed('envelope fields');
    }
    try {
      final p = Packet.fromBody(t, body.cast<String, Object?>());
      if (p == null) return DecodedUnknown(t);
      return DecodedPacket(id, p);
    } on FormatException catch (e) {
      return DecodedMalformed('$t: ${e.message}');
    } on TypeError catch (e) {
      return DecodedMalformed('$t: $e');
    }
  }
}
