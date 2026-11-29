import 'package:chikuu_core/chikuu_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'relay_link.dart';
import 'relay_socket_web.dart';
import 'stage/stage_model.dart';
import 'stage_link.dart';

/// `flutter build web --dart-define=RELAY_URL=wss://<host>/relay` (see WEB.md).
const relayUrl = String.fromEnvironment('RELAY_URL', defaultValue: defaultRelayUrl);

Future<StageLink> startLink(StageModel stage, SharedPreferences prefs) async {
  final link = RelayLink(stage, prefs, relayUrl: relayUrl, connect: openWebRelaySocket);
  await link.start();
  return link;
}
