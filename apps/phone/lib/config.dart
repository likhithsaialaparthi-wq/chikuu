// Build-time config (LLD 21). Pass with --dart-define; nothing secret is in code.
//
//   flutter build apk --debug \
//     --dart-define=BACKEND_URL=http://192.168.1.35:8787 \
//     --dart-define=BACKEND_TOKEN=<CHIKUU_DEV_TOKEN from chikuu/server/.env>
//
// With no BACKEND_URL the app runs in practice mode: the child's words are
// typed on the phone (fake speech provider) so a session can be rehearsed.
//
// LIBRARY_URL (optional) points at the content library; default BACKEND_URL/library/.
// RELAY_URL (optional) is the server relay for TVs shown by code (web TV on
// Samsung/LG); default: the library's host at /relay, else chikuu.nohumans.in.
//
// Live talk needs BACKEND_URL and APP_KEY (the app's key for the server's
// /talk/register; passed at build time from an environment variable, see
// tool/build_release.cmd). Release builds talk only to https/wss backends.
// Debug builds only: TALK_DEV=true uses the old /dev/chat and /dev/tts routes
// with BACKEND_TOKEN instead, for local testing.
import 'package:chikuu_core/chikuu_core.dart' show defaultRelayUrl;
import 'package:flutter/foundation.dart' show kReleaseMode;

abstract final class AppConfig {
  static const backendUrl = String.fromEnvironment('BACKEND_URL');
  static const backendToken = String.fromEnvironment('BACKEND_TOKEN');
  static const appKey = String.fromEnvironment('APP_KEY');

  /// Debug builds only: live talk over the test routes /dev/* (BACKEND_TOKEN).
  static const talkDev = !kReleaseMode && bool.fromEnvironment('TALK_DEV') && backendToken != '';

  /// [url] may carry the child's words: https always; http only outside
  /// [release] builds (a phone on the home network talking to a dev server).
  static bool backendAllowed(String url, {bool release = kReleaseMode}) {
    final scheme = Uri.tryParse(url)?.scheme;
    return scheme == 'https' || (scheme == 'http' && !release);
  }
  static const defaultTvPort = 47800;

  /// Content library root (LIBRARY-API.md). Same value later for S3/CDN.
  /// Default: the backend's /library/. Empty = bundled core only.
  static const _libraryUrl = String.fromEnvironment('LIBRARY_URL');
  static String get libraryUrl =>
      _libraryUrl.isNotEmpty ? _libraryUrl : (backendUrl.isEmpty ? '' : '${backendUrl.replaceFirst(RegExp(r'/+$'), '')}/library/');

  static bool get hasBackend => backendUrl.isNotEmpty;

  /// ws:// or wss:// form of the backend URL.
  static String get backendWs => backendUrl.replaceFirst(RegExp('^http'), 'ws');

  /// The server relay (chikuu_core protocol/relay.dart) for "Use a TV code".
  static const _relayUrl = String.fromEnvironment('RELAY_URL');
  static String get relayUrl => relayUrlFor(relay: _relayUrl, library: libraryUrl);

  /// [relay] when given; else the [library] URL's host with https->wss,
  /// http->ws and path /relay; else [defaultRelayUrl].
  static String relayUrlFor({String relay = '', String library = ''}) {
    if (relay.isNotEmpty) return relay;
    final u = Uri.tryParse(library);
    if (u == null || u.host.isEmpty) return defaultRelayUrl;
    final scheme = switch (u.scheme) { 'https' => 'wss', 'http' => 'ws', _ => null };
    if (scheme == null) return defaultRelayUrl;
    return Uri(scheme: scheme, host: u.host, port: u.hasPort ? u.port : null, path: '/relay').toString();
  }
}
