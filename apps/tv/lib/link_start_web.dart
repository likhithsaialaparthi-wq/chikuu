import 'package:chikuu_core/chikuu_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'relay_link.dart';
import 'relay_socket_web.dart';
import 'stage/stage_model.dart';
import 'stage_link.dart';

/// Optional override: `flutter build web --dart-define=RELAY_URL=wss://<host>/relay` (see WEB.md).
const _relayOverride = String.fromEnvironment('RELAY_URL');

/// The relay on the server the page came from (https → wss), so one build works on any host;
/// a page opened from a file or another origin falls back to [defaultRelayUrl].
String relayUrlFor(Uri page) {
  if (_relayOverride.isNotEmpty) return _relayOverride;
  if (page.scheme != 'http' && page.scheme != 'https') return defaultRelayUrl;
  return page.replace(scheme: page.scheme == 'https' ? 'wss' : 'ws', path: '/relay', query: '', fragment: '').toString().replaceAll(RegExp(r'[?#]+$'), '');
}

Future<StageLink> startLink(StageModel stage, SharedPreferences prefs) async {
  final link = RelayLink(stage, prefs, relayUrl: relayUrlFor(Uri.base), connect: openWebRelaySocket);
  await link.start();
  return link;
}
