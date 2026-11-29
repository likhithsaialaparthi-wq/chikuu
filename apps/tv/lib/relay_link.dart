// The web TV's carrier: a TV browser cannot accept connections, so the TV
// connects out to the server's relay (`/relay?role=tv&id=<tvId>`, protocol in
// chikuu_core protocol/relay.dart). The relay gives a 4-digit code, shown on
// the pairing screen; the phone joins with it, and the same code is the
// pairing code (no second code). After "phone-joined" every frame is a normal
// codec frame and the shared link logic (stage_link.dart) handles it exactly
// like one LinkServer connection. The socket drops -> reconnect with backoff.
import 'dart:async';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import 'relay_socket.dart';
import 'stage_link.dart';

class RelayLink extends StageLink {
  final String relayUrl;
  final RelaySocketFactory connect;

  RelaySocket? _socket;
  StreamSubscription<String>? _sub;
  Timer? _retry;
  int _failures = 0;
  bool _stopped = false;

  /// The relay's code for this connection (null while not connected).
  String? relayCode;

  RelayLink(super.stage, super.prefs, {required this.relayUrl, required this.connect});

  /// Reconnect delays: 1, 2, 4, 8, 16, then 30 s.
  static Duration backoff(int failures) => Duration(seconds: failures >= 5 ? 30 : 1 << failures);

  @override
  bool get viaRelay => true;

  @override
  bool get carrierReady => relayCode != null;

  @override
  Future<void> start() async {
    startBeat();
    _open();
  }

  void _open() {
    if (_stopped) return;
    final RelaySocket s;
    try {
      s = connect(relayTvUri(relayUrl, tvId));
    } catch (e) {
      debugPrint('relay: cannot open ($e)');
      _scheduleRetry();
      return;
    }
    _socket = s;
    _sub = s.messages.listen((m) => _onMessage(s, m), onDone: () => _closed(s), onError: (_) => _closed(s));
  }

  void _onMessage(RelaySocket s, String m) {
    if (!identical(s, _socket)) return;
    final c = parseRelayControl(m);
    if (c == null) {
      final ch = phone;
      if (ch != null) phoneFrame(ch, m);
      return;
    }
    switch (c) {
      case RelayCode(:final code):
        relayCode = code;
        pairing.fixedCode = code;
        _failures = 0;
        lastError = null;
        notifyListeners();
      case RelayPhoneJoined():
        phoneConnected(_RelayChannel(s));
      case RelayPhoneLeft():
        final ch = phone;
        if (ch != null) phoneGone(ch);
      case RelayError(:final reason):
        debugPrint('relay: error $reason');
      default:
        break;
    }
  }

  void _closed(RelaySocket s) {
    if (!identical(s, _socket)) return;
    _socket = null;
    _sub = null;
    relayCode = null;
    pairing.fixedCode = null;
    dropPhone();
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (_stopped) return;
    _retry?.cancel();
    _retry = Timer(backoff(_failures++), _open);
    notifyListeners();
  }

  @override
  void dispose() {
    _stopped = true;
    _retry?.cancel();
    _sub?.cancel();
    _socket?.close();
    _socket = null;
    super.dispose();
  }
}

/// The phone behind the relay: frames go out on the relay socket. Closing it
/// only forgets the phone; the TV stays on the relay for the next one.
class _RelayChannel implements PhoneChannel {
  final RelaySocket socket;
  _RelayChannel(this.socket);

  @override
  void send(String frame) => socket.send(frame);

  @override
  void close() {}
}
