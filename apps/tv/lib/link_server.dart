// TV side of the link on Android TV (LLD 3.1, 2.3): WebSocket server on port
// 47800 at /ws. The phone finds the TV by UDP discovery
// (discovery_responder.dart), which answers with this server's current port.
// Pairing, heartbeat and packet routing are shared with the web TV's relay
// carrier (stage_link.dart). (The Wi-Fi low-latency lock is not built yet.)
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';

import 'discovery_responder.dart';
import 'stage_link.dart';

class LinkServer extends StageLink {
  /// Answers the phone's find messages (UDP [discoveryPort]).
  late final DiscoveryResponder discovery;

  HttpServer? _server;
  int port = 0;
  List<String> addresses = [];

  LinkServer(super.stage, super.prefs, {int discoveryUdpPort = discoveryPort}) {
    discovery = DiscoveryResponder(id: () => tvId, name: () => tvName, port: () => port, bindPort: discoveryUdpPort);
  }

  @override
  Future<void> start() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 47800);
    } on SocketException {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0); // busy: any free port
    }
    port = _server!.port;
    _server!.listen(_onRequest);
    await discovery.start();
    await refreshAddresses();
    startBeat();
    notifyListeners();
  }

  Future<void> refreshAddresses() async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      final all = [for (final i in ifs) for (final a in i.addresses) if (!a.isLoopback) a.address];
      int rank(String a) => a.startsWith('192.168.') ? 0 : (a.startsWith('10.') ? 1 : (a.startsWith('172.') ? 2 : 3));
      all.sort((a, b) => rank(a).compareTo(rank(b)));
      addresses = all;
    } catch (_) {
      addresses = [];
    }
    notifyListeners();
  }

  Future<void> _onRequest(HttpRequest req) async {
    if (req.uri.path != '/ws' || !WebSocketTransformer.isUpgradeRequest(req)) {
      req.response
        ..statusCode = HttpStatus.notFound
        ..write('Chikuu TV')
        ..close();
      return;
    }
    final ws = await WebSocketTransformer.upgrade(req);
    final ch = _WsChannel(ws);
    phoneConnected(ch); // one phone at a time: a new connection replaces the old one
    ws.listen((f) {
      if (f is String) phoneFrame(ch, f);
    }, onDone: () => phoneGone(ch), onError: (_) => phoneGone(ch));
  }

  @override
  void dispose() {
    super.dispose();
    _server?.close(force: true);
    discovery.close();
  }
}

class _WsChannel implements PhoneChannel {
  final WebSocket ws;
  _WsChannel(this.ws);

  @override
  void send(String frame) {
    if (ws.readyState == WebSocket.open) ws.add(frame);
  }

  @override
  void close() => ws.close();
}
