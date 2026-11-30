// Debug only (dev_talk_backend.dart): the friend's reply spoken by Sarvam through the
// backend's dev-only `POST /dev/tts` (WAV back), in the on-screen friend's voice.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:http/http.dart' as http;

class TtsException implements Exception {
  final String kind; // timeout | network | http_<status> | bad_audio
  const TtsException(this.kind);
  @override
  String toString() => 'TtsException($kind)';
}

abstract interface class TtsClient {
  /// WAV bytes of [text] in [lang] (te-IN ...) with [voice]. Throws [TtsException].
  Future<Uint8List> synth({required String text, required String lang, required FriendVoice voice});

  /// Frees the connection; the client is not used afterwards.
  void close();
}

/// `POST {base}/dev/tts`: speaker for the language, pitch, pace, loudness; 24 kHz WAV.
class DevTtsClient implements TtsClient {
  final String baseUrl;
  final String token;
  final Duration timeout;
  final http.Client _http;

  /// The route takes at most this many characters.
  static const maxChars = 500;

  DevTtsClient({required this.baseUrl, required this.token, http.Client? client, this.timeout = const Duration(seconds: 10)})
      : _http = client ?? http.Client();

  @override
  void close() => _http.close();

  @override
  Future<Uint8List> synth({required String text, required String lang, required FriendVoice voice}) async {
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/dev/tts');
    final speaker = voice.speakers[lang.split('-').first];
    final cut = text.length > maxChars ? text.substring(0, maxChars) : text;
    final http.Response r;
    try {
      r = await _http
          .post(uri,
              headers: {'Authorization': 'Bearer $token', 'content-type': 'application/json'},
              body: jsonEncode({
                'text': cut,
                'lang': lang,
                'speaker': ?speaker,
                'pitch': voice.pitch,
                'pace': voice.pace,
                'loudness': voice.loudness,
                'sampleRate': 24000,
              }))
          .timeout(timeout);
    } on TimeoutException {
      throw const TtsException('timeout');
    } catch (_) {
      throw const TtsException('network');
    }
    if (r.statusCode != 200) throw TtsException('http_${r.statusCode}');
    if (wavDurationMs(r.bodyBytes) == null) throw const TtsException('bad_audio');
    return r.bodyBytes;
  }
}

/// Length of a PCM WAV in milliseconds from its header (fmt + data chunks),
/// or null when [wav] is not a readable WAV.
int? wavDurationMs(Uint8List wav) {
  if (wav.length < 12) return null;
  String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
  final b = ByteData.sublistView(wav);
  int? byteRate;
  var at = 12;
  while (at + 8 <= wav.length) {
    final id = tag(at);
    var size = b.getUint32(at + 4, Endian.little);
    final body = at + 8;
    if (id == 'fmt ' && body + 12 <= wav.length) {
      byteRate = b.getUint32(body + 8, Endian.little);
    } else if (id == 'data') {
      if (byteRate == null || byteRate == 0) return null;
      // a streamed WAV may leave the data size unset: count to the end of the file
      if (size == 0 || size == 0xFFFFFFFF || body + size > wav.length) size = wav.length - body;
      return (size * 1000 / byteRate).round();
    }
    at = body + size + (size.isOdd ? 1 : 0);
  }
  return null;
}
