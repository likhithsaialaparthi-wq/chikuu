// Finds Chikuu TVs on the Wi-Fi (chikuu_core protocol/discovery.dart): sends
// the find message by UDP broadcast once a second for a few seconds and
// collects the TVs that answer. LAN only; nothing leaves the home network.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';

/// A TV that answered: [host] is the address its answer came from.
class FoundTv {
  final String id, name, host;
  final int port;
  const FoundTv({required this.id, required this.name, required this.host, required this.port});

  @override
  bool operator ==(Object other) =>
      other is FoundTv && other.id == id && other.name == name && other.host == host && other.port == port;
  @override
  int get hashCode => Object.hash(id, name, host, port);
  @override
  String toString() => 'FoundTv($id, $name, $host:$port)';
}

/// What the screens and the link depend on (a fake in tests).
abstract interface class TvFinder {
  /// One scan. Emits the TVs found so far (one entry per TV id) each time a
  /// new answer arrives, and closes when the scan ends. Cancel to stop early.
  Stream<List<FoundTv>> scan();
}

/// The real finder: UDP broadcast to 255.255.255.255 and to each IPv4
/// interface's /24 broadcast address.
class UdpTvFinder implements TvFinder {
  final int port;
  final Duration duration, interval;

  /// Where to send finds; default [broadcastTargets]. Injectable for tests.
  final Future<List<InternetAddress>> Function() targets;

  UdpTvFinder({
    this.port = discoveryPort,
    this.duration = const Duration(seconds: 6),
    this.interval = const Duration(seconds: 1),
    Future<List<InternetAddress>> Function()? targets,
  }) : targets = targets ?? broadcastTargets;

  /// 255.255.255.255 plus x.y.z.255 for each non-loopback IPv4 address.
  static Future<List<InternetAddress>> broadcastTargets() async {
    final out = <String>{'255.255.255.255'};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback) continue;
          final p = a.address.split('.');
          if (p.length == 4) out.add('${p[0]}.${p[1]}.${p[2]}.255');
        }
      }
    } catch (_) {}
    return [for (final a in out) InternetAddress(a)];
  }

  @override
  Stream<List<FoundTv>> scan() {
    late final StreamController<List<FoundTv>> out;
    RawDatagramSocket? socket;
    Timer? tick, stop;
    final found = <String, FoundTv>{};
    var done = false;

    void finish() {
      if (done) return;
      done = true;
      tick?.cancel();
      stop?.cancel();
      socket?.close();
      if (!out.isClosed) out.close();
    }

    Future<void> begin() async {
      try {
        socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      } on SocketException {
        out.add(const []);
        finish();
        return;
      }
      final s = socket!;
      if (done) {
        s.close(); // cancelled while binding
        return;
      }
      s.broadcastEnabled = true;
      s.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = s.receive();
        if (d == null) return;
        final a = parseTvAnnounce(d.data);
        if (a == null || done) return;
        final tv = FoundTv(id: a.id, name: a.name, host: d.address.address, port: a.port);
        if (found[a.id] == tv) return;
        found[a.id] = tv;
        out.add(List.unmodifiable(found.values));
      });
      final to = await targets();
      final msg = encodeFind();
      void send() {
        for (final t in to) {
          try {
            s.send(msg, t, port);
          } catch (_) {} // an unreachable interface: try the others
        }
      }

      if (done) return;
      send();
      tick = Timer.periodic(interval, (_) => send());
      stop = Timer(duration, finish);
    }

    out = StreamController<List<FoundTv>>(onListen: begin, onCancel: finish);
    return out.stream;
  }
}
