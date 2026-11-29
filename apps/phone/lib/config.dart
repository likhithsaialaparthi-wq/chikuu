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
abstract final class AppConfig {
  static const backendUrl = String.fromEnvironment('BACKEND_URL');
  static const backendToken = String.fromEnvironment('BACKEND_TOKEN');
  static const defaultTvPort = 47800;

  /// Content library root (LIBRARY-API.md). Same value later for S3/CDN.
  /// Default: the backend's /library/. Empty = bundled core only.
  static const _libraryUrl = String.fromEnvironment('LIBRARY_URL');
  static String get libraryUrl =>
      _libraryUrl.isNotEmpty ? _libraryUrl : (backendUrl.isEmpty ? '' : '${backendUrl.replaceFirst(RegExp(r'/+$'), '')}/library/');

  static bool get hasBackend => backendUrl.isNotEmpty;

  /// ws:// or wss:// form of the backend URL.
  static String get backendWs => backendUrl.replaceFirst(RegExp('^http'), 'ws');
}
