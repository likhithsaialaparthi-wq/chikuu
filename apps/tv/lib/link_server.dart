// TV side of the link (LLD 3.1, 2.3): WebSocket server on port 47800 at /ws,
// pairing code and tokens, heartbeat, clock replies, packet routing to the
// stage. The phone finds the TV by UDP discovery (discovery_responder.dart),
// which answers with this server's current port. (The Wi-Fi low-latency lock
// is not built yet.)
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'discovery_responder.dart';
import 'stage/stage_model.dart';

class LinkServer extends ChangeNotifier {
  final StageModel stage;
  final SharedPreferences prefs;
  late final PairingManager pairing;
  late final String tvId;
  final String bootId;
  /// Shown on the pairing screen and in the phone's list of found TVs.
  late String tvName = tvShortName;

  /// Answers the phone's find messages (UDP [discoveryPort]).
  late final DiscoveryResponder discovery;

  HttpServer? _server;
  int port = 0;
  List<String> addresses = [];

  WebSocket? _phone;
  Codec _codec = Codec();
  bool _phoneAuthed = false;
  bool showCode = false; // code overlay requested by a phone
  Timer? _beat;
  int lastPacketMs = 0;
  String? lastError;

  /// Any packet from the phone (for the watchdog).
  void Function()? onPacket;

  LinkServer(this.stage, this.prefs, {int discoveryUdpPort = discoveryPort}) : bootId = _hex(8) {
    tvId = prefs.getString('tv_id') ?? _hex(8);
    prefs.setString('tv_id', tvId);
    discovery = DiscoveryResponder(id: () => tvId, name: () => tvName, port: () => port, bindPort: discoveryUdpPort);
    pairing = PairingManager(
      nowMs: () => stage.nowMs,
      tokens: prefs.getStringList('tokens') ?? const [],
    );
  }

  static String _hex(int n) {
    final r = Random.secure();
    return List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  bool get hasPhone => _phone != null && _phoneAuthed;
  String get tvShortName => 'Chikuu TV-${tvId.substring(tvId.length - 4)}';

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
    _beat = Timer.periodic(const Duration(seconds: 1), (_) {
      _send(const Beat());
      if (_phone != null && stage.nowMs - lastPacketMs > 3000) _dropPhone(); // 3 missed beats
    });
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
    // one phone at a time: a new connection replaces the old one
    _dropPhone(silent: true);
    _phone = ws;
    _phoneAuthed = false;
    _codec = Codec();
    lastPacketMs = stage.nowMs;
    ws.listen((f) => _onFrame(ws, f), onDone: () {
      if (identical(ws, _phone)) _dropPhone();
    }, onError: (_) {
      if (identical(ws, _phone)) _dropPhone();
    });
    notifyListeners();
  }

  void _onFrame(WebSocket ws, dynamic frame) {
    if (!identical(ws, _phone) || frame is! String) return;
    lastPacketMs = stage.nowMs;
    onPacket?.call();
    switch (Codec.decode(frame)) {
      case DecodedPacket(:final packet):
        _onPacket(packet);
      case DecodedVersionMismatch():
        _send(const ErrorPacket('version', 'Please update the Chikuu app'));
        lastError = 'Please update the Chikuu app';
        ws.close();
        notifyListeners();
      case DecodedUnknown(:final t):
        debugPrint('link: unknown packet $t ignored');
      case DecodedMalformed(:final reason):
        debugPrint('link: malformed packet ($reason)');
    }
  }

  void _onPacket(Packet p) {
    switch (p) {
      case Hello():
        if (pairing.isKnownToken(p.token)) {
          _authedToken = p.token;
          _welcome();
        } else {
          showCode = true;
          _send(const PairRequired());
          notifyListeners();
        }
        return;
      case Pair():
        final r = pairing.tryCode(p.code);
        switch (r) {
          case PairAccepted(:final token):
            prefs.setStringList('tokens', pairing.tokens);
            _authedToken = token;
            _send(PairOk(token));
            _welcome();
          case PairRejected(:final triesLeft, :final cooldownSec):
            _send(PairFail(triesLeft: triesLeft, cooldownSec: cooldownSec));
            notifyListeners();
        }
        return;
      case Beat():
        return;
      default:
        break;
    }
    if (!_phoneAuthed) return; // nothing else before pairing
    switch (p) {
      case Unpair():
        if (_authedToken != null) pairing.unpair(_authedToken!);
        prefs.setStringList('tokens', pairing.tokens);
      case ClockPing():
        _send(ClockReply(p.t0, stage.nowMs));
      case PacksNeed():
        // demo: packs are built into the APK; nothing to fetch
        _send(PacksReady(p.packs));
      case Friends():
        stage.setRegistry(p.registry);
      default:
        if (p is Scene && p.scene == SceneName.tvRoom && stage.scene != SceneName.tvRoom) {
          if (stage.scene == SceneName.waiting || stage.scene == SceneName.pairing || stage.scene == SceneName.goodnight) {
            stage.newSession();
          }
        }
        stage.apply(p);
    }
  }

  String? _authedToken;

  void _welcome() {
    _phoneAuthed = true;
    showCode = false;
    stage.linked = true;
    final screen = PlatformDispatcher.instance.views.first.physicalSize;
    _send(Welcome(
      tvId: tvId,
      tvName: tvName,
      bootId: bootId,
      screenW: screen.width.round(),
      screenH: screen.height.round(),
    ));
    if (stage.scene == SceneName.pairing) stage.setScene(SceneName.waiting);
    notifyListeners();
  }

  void sendTap(String wordId) => _send(Tap(wordId));

  void _send(Packet p) {
    final ws = _phone;
    if (ws == null || ws.readyState != WebSocket.open) return;
    try {
      ws.add(_codec.encode(p));
    } catch (_) {}
  }

  void _dropPhone({bool silent = false}) {
    final ws = _phone;
    _phone = null;
    _phoneAuthed = false;
    stage.linked = false;
    ws?.close();
    if (!silent) notifyListeners();
  }

  /// "Reset pairing" from the remote: forget every phone.
  Future<void> resetPairing() async {
    pairing.reset();
    await prefs.setStringList('tokens', const []);
    _dropPhone();
    stage.setScene(SceneName.pairing);
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _dropPhone(silent: true);
    _beat?.cancel();
    _server?.close(force: true);
    discovery.close();
    super.dispose();
  }
}
