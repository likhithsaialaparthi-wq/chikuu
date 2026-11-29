import 'package:shared_preferences/shared_preferences.dart';

import 'discovery_responder.dart';
import 'link_server.dart';
import 'stage/stage_model.dart';
import 'stage_link.dart';

Future<StageLink> startLink(StageModel stage, SharedPreferences prefs) async {
  final link = LinkServer(stage, prefs);
  await holdMulticastLock(); // so broadcast finds from the phone get through
  await link.start();
  return link;
}
