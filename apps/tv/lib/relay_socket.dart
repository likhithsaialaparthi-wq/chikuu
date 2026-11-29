// The relay carrier's one socket out to the server (protocol/relay.dart in
// chikuu_core): the browser's WebSocket in the web build
// (relay_socket_web.dart), a fake in tests.
abstract interface class RelaySocket {
  /// Text frames from the relay; done when the socket closes (or fails to open).
  Stream<String> get messages;

  /// Sends one text frame (dropped when the socket is not open).
  void send(String frame);

  void close();
}

typedef RelaySocketFactory = RelaySocket Function(Uri uri);
