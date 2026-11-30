// Debug only (dev_talk_backend.dart): the friend's answer comes from the backend's
// dev-only `POST /dev/chat` (server/src/chat.mjs). Only the child's
// transcript text is sent, never audio. The server answers as Surya's
// persona for every friend until it has a per-friend route.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// One message of the conversation so far (kept in memory only).
class ChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  const ChatMessage(this.role, this.content);

  Map<String, String> toJson() => {'role': role, 'content': content};

  @override
  bool operator ==(Object other) => other is ChatMessage && other.role == role && other.content == content;
  @override
  int get hashCode => Object.hash(role, content);
}

/// The chat route failed: [kind] is `timeout`, `refusal`, `empty`, `network`
/// or the server's error code (never the child's words).
class ChatException implements Exception {
  final String kind;
  const ChatException(this.kind);
  @override
  String toString() => 'ChatException($kind)';
}

abstract interface class ChatClient {
  /// The friend's reply to [text] in [lang] (te-IN, hi-IN, kn-IN, en-IN).
  /// Throws [ChatException] on any failure.
  Future<String> reply({required String text, required String lang, List<ChatMessage> history, int? age});

  /// Frees the connection; the client is not used afterwards.
  void close();
}

/// `POST {base}/dev/chat` with `reply: "native"` (the reply is in the child's language).
class DevChatClient implements ChatClient {
  final String baseUrl;
  final String token;
  final Duration timeout;
  final http.Client _http;

  DevChatClient({required this.baseUrl, required this.token, http.Client? client, this.timeout = const Duration(seconds: 8)})
      : _http = client ?? http.Client();

  @override
  void close() => _http.close();

  @override
  Future<String> reply({required String text, required String lang, List<ChatMessage> history = const [], int? age}) async {
    final uri = Uri.parse('${baseUrl.replaceFirst(RegExp(r'/+$'), '')}/dev/chat');
    final http.Response r;
    try {
      r = await _http
          .post(uri,
              headers: {'Authorization': 'Bearer $token', 'content-type': 'application/json'},
              body: jsonEncode({
                'text': text,
                'lang': lang,
                'reply': 'native',
                'history': [for (final m in history) m.toJson()],
                'age': ?age,
              }))
          .timeout(timeout);
    } on TimeoutException {
      throw const ChatException('timeout');
    } catch (_) {
      throw const ChatException('network');
    }
    if (r.statusCode != 200) throw ChatException(_errorCode(r));
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final reply = j is Map ? j['reply'] : null;
      if (reply is String && reply.trim().isNotEmpty) return reply.trim();
    } catch (_) {}
    throw const ChatException('empty');
  }

  static String _errorCode(http.Response r) {
    try {
      final j = jsonDecode(r.body);
      final e = j is Map ? j['error'] : null;
      final code = e is Map ? e['code'] : e;
      if (code is String && code.isNotEmpty) return code;
    } catch (_) {}
    return 'http_${r.statusCode}';
  }
}
