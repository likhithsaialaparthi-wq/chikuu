// TV discovery over real UDP on loopback: a find gets this TV's id, name and
// the link's current WebSocket port; junk gets no answer. The pairing view
// shows the TV's name and code, no address, and fits 720p and 1080p.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_tv/discovery_responder.dart';
import 'package:chikuu_tv/link_server.dart';
import 'package:chikuu_tv/pairing_view.dart';
import 'package:chikuu_tv/stage/stage_model.dart';
import 'package:chikuu_tv/ui/tv_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sends [data] to 127.0.0.1:[port] and returns the first datagram back (null on timeout).
Future<Datagram?> _ask(int port, List<int> data, {Duration wait = const Duration(seconds: 2)}) async {
  final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
  final got = Completer<Datagram?>();
  s.listen((e) {
    if (e != RawSocketEvent.read) return;
    final d = s.receive();
    if (d != null && !got.isCompleted) got.complete(d);
  });
  s.send(data, InternetAddress.loopbackIPv4, port);
  final d = await got.future.timeout(wait, onTimeout: () => null);
  s.close();
  return d;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the responder answers a find with id, name and the current port', () async {
    var port = 5555;
    final r = DiscoveryResponder(id: () => 'tv-1234', name: () => 'Chikuu TV-1234', port: () => port, bindPort: 0);
    await r.start();
    expect(r.boundPort, greaterThan(0));

    var d = await _ask(r.boundPort, encodeFind());
    expect(d, isNotNull);
    expect(parseTvAnnounce(d!.data), const TvAnnounce(id: 'tv-1234', name: 'Chikuu TV-1234', port: 5555));

    port = 60123; // the link moved: the next answer says so
    d = await _ask(r.boundPort, encodeFind());
    expect(parseTvAnnounce(d!.data)!.port, 60123);

    expect(await _ask(r.boundPort, encodeTvAnnounce(const TvAnnounce(id: 'x', name: 'x', port: 1)),
        wait: const Duration(milliseconds: 400)), isNull, reason: 'only finds are answered');
    expect(await _ask(r.boundPort, 'hello'.codeUnits, wait: const Duration(milliseconds: 400)), isNull);
    r.close();
  });

  test('the link server answers finds with its own WebSocket port and stable id', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final link = LinkServer(StageModel(), prefs, discoveryUdpPort: 0);
    await link.start();
    expect(link.discovery.boundPort, greaterThan(0));

    final d = await _ask(link.discovery.boundPort, encodeFind());
    final a = parseTvAnnounce(d!.data)!;
    expect(a.port, link.port);
    expect(a.id, link.tvId);
    expect(a.id, prefs.getString('tv_id'), reason: 'the id is kept in shared_preferences');
    expect(a.name, link.tvName);
    link.dispose();

    // a restart keeps the id
    final again = LinkServer(StageModel(), prefs, discoveryUdpPort: 0);
    expect(again.tvId, a.id);
    again.dispose();
  });

  for (final size in const [Size(1280, 720), Size(1920, 1080)]) {
    testWidgets('pairing view: TV name and code, no address, fits ${size.width.toInt()}x${size.height.toInt()}',
        (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final link = LinkServer(StageModel(), prefs, discoveryUdpPort: 0);
      await t.pumpWidget(MaterialApp(theme: tvTheme(), home: PairingView(link: link)));
      await t.pump();

      expect(find.text(link.tvName), findsOneWidget);
      expect(find.textContaining('choose this TV'), findsOneWidget);
      expect(find.text('Then type this code:'), findsOneWidget);
      for (final digit in link.pairing.code.split('').toSet()) {
        expect(find.text(digit), findsWidgets);
      }
      expect(find.text('The code works for 10 minutes.'), findsOneWidget);
      expect(find.textContaining(RegExp(r'\d+\.\d+\.\d+\.\d+|:\d{2,5}')), findsNothing, reason: 'no IP or port shown');
      expect(t.takeException(), isNull, reason: 'no overflow');

      await t.pumpWidget(const SizedBox());
      link.dispose();
    });
  }
}
