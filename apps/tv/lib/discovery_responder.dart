// TV side of discovery (chikuu_core protocol/discovery.dart): a UDP socket on
// port 47801 that answers each find message, straight back to the sender,
// with this TV's id, name and the WebSocket port it is on right now.
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DiscoveryResponder {
  final String Function() id;
  final String Function() name;

  /// The current WebSocket port (read on every reply: it can change between runs).
  final int Function() port;

  /// UDP port to listen on; 0 picks a free one (tests).
  final int bindPort;

  RawDatagramSocket? _socket;

  DiscoveryResponder({required this.id, required this.name, required this.port, this.bindPort = discoveryPort});

  /// The UDP port actually bound (0 before [start] or when binding failed).
  int get boundPort => _socket?.port ?? 0;

  /// Binds and starts answering. A busy or blocked port is logged, not thrown:
  /// the link still works for a phone that already knows the address.
  Future<void> start() async {
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, bindPort, reuseAddress: true);
      _socket = s;
      s.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = s.receive();
        if (d == null || !isFind(d.data)) return;
        try {
          s.send(encodeTvAnnounce(TvAnnounce(id: id(), name: name(), port: port())), d.address, d.port);
        } catch (_) {}
      });
    } on SocketException catch (e) {
      debugPrint('discovery: cannot listen on UDP $bindPort ($e)');
    }
  }

  void close() {
    _socket?.close();
    _socket = null;
  }
}

/// Android TVs may drop broadcast packets unless a Wi-Fi multicast lock is
/// held (MainActivity.kt). No-op where the channel does not exist (tests).
Future<void> holdMulticastLock() async {
  try {
    await const MethodChannel('chikuu/wifi').invokeMethod<bool>('acquireMulticastLock');
  } catch (_) {}
}
