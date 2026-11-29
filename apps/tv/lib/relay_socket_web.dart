// RelaySocket over the browser's WebSocket (package:web). Web build only.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'relay_socket.dart';

RelaySocket openWebRelaySocket(Uri uri) => _WebRelaySocket(uri);

class _WebRelaySocket implements RelaySocket {
  final web.WebSocket _ws;
  final _in = StreamController<String>();

  _WebRelaySocket(Uri uri) : _ws = web.WebSocket(uri.toString()) {
    _ws.onmessage = ((web.MessageEvent e) {
      final d = e.data;
      if (d.isA<JSString>() && !_in.isClosed) _in.add((d as JSString).toDart);
    }).toJS;
    // an error is always followed by close
    _ws.onclose = ((web.Event _) {
      if (!_in.isClosed) _in.close();
    }).toJS;
  }

  @override
  Stream<String> get messages => _in.stream;

  @override
  void send(String frame) {
    if (_ws.readyState == web.WebSocket.OPEN) _ws.send(frame.toJS);
  }

  @override
  void close() {
    _ws.close();
    if (!_in.isClosed) _in.close();
  }
}
