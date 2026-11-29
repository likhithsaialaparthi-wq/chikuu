// Phone side of the TV link (LLD 2.3, 3.2, 4.1): connect to a TV found on the
// Wi-Fi (tv_finder.dart), hello/pair, heartbeat, clock burst, reconnect. The
// TV's id is saved: when its address or port changes (the TV falls back to
// any free port when 47800 is busy), discovery finds it again by id and the
// saved token reconnects without a new code.
//
// Relay mode ("Use a TV code", for a web TV on Samsung/LG that cannot accept
// connections): the phone dials the server relay with the code the TV shows
// (chikuu_core protocol/relay.dart). The relay answers "joined" with the TV's
// id; that code is also the TV's pairing code, so Pair sends it by itself.
// Later reconnects go by the saved id with the saved token. A TV is either on
// the Wi-Fi (host/port) or behind the relay (id), never both.
import 'dart:async';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../store/prefs.dart';
import 'tv_finder.dart';

enum LinkStatus { off, connecting, needsCode, ready }

class TvLink extends ChangeNotifier {
  final Prefs prefs;
  final TvFinder finder;
  final Stopwatch _clock = Stopwatch()..start(); // monotonic ms since launch

  /// The server relay for TVs joined by code (AppConfig.relayUrl by default).
  final String relayUrl;
  TvLink(this.prefs, {TvFinder? finder, String? relayUrl})
      : finder = finder ?? UdpTvFinder(),
        relayUrl = relayUrl ?? AppConfig.relayUrl;

  LinkStatus status = LinkStatus.off;
  String? error;
  PairFail? lastPairFail;
  String? tvName;

  /// Stable id of the TV we connect to (from discovery; saved in prefs).
  String? tvId;
  final ClockSync sync = ClockSync();

  /// Link up/down (packs ready). The app maps this to the machine's flag.
  void Function(bool linked)? onLinked;
  void Function(String wordId)? onTap;

  /// The friend registry sent to the TV after `welcome`.
  FriendRegistry Function()? registry;

  WebSocket? _ws;
  Codec _codec = Codec();
  Timer? _beat, _retry, _clockRefresh;
  StreamSubscription<List<FoundTv>>? _refind;
  int _lastRxMs = 0;
  String? _bootId;
  bool _want = false;
  String? _host;
  int _port = 47800;

  /// Relay mode: [tvId] null = joining by [_typedCode]; set = by id.
  bool _relay = false;
  String? _typedCode; // sent as Pair when the TV asks (same code as the relay's)
  int _relayFailures = 0;

  /// True when this TV is reached over the internet (the server relay).
  bool get viaRelay => _relay;

  /// Relay reconnect delays: 1, 2, 4, 8, 16, then 30 s.
  static Duration relayBackoff(int failures) => Duration(seconds: failures >= 5 ? 30 : 1 << failures);

  int get nowMs => _clock.elapsedMilliseconds;

  /// TV clock now (phone monotonic + offset).
  int get tvNowMs => nowMs + sync.offsetMs;
  bool get isReady => status == LinkStatus.ready;

  /// Connects to a TV the parent chose from the found list.
  Future<void> connectTo(FoundTv tv) async {
    tvName = tv.name;
    await prefs.setTvName(tv.name);
    await connect(tv.host, tv.port, id: tv.id);
  }

  Future<void> connect(String host, int port, {String? id}) async {
    _relay = false;
    _typedCode = null;
    _host = host.trim();
    _port = port;
    tvId = id;
    _want = true;
    await prefs.saveTv(host: _host!, port: port, id: id);
    _retry?.cancel();
    _stopRefind();
    await _open();
  }

  /// Reconnect to the last TV if we have one (its saved token skips the code).
  Future<void> resume() async {
    if (prefs.tvRelay) {
      tvName ??= prefs.tvName;
      await _connectRelay(id: prefs.tvId);
      return;
    }
    final h = prefs.tvHost;
    if (h == null) return;
    tvName ??= prefs.tvName;
    await connect(h, prefs.tvPort ?? 47800, id: prefs.tvId);
  }

  /// "Use a TV code": joins the TV showing [code] through the server relay.
  /// The same code pairs the phone (no second typing).
  Future<void> connectByCode(String code) async {
    tvName = null;
    await _connectRelay(code: code);
  }

  Future<void> _connectRelay({String? code, String? id}) async {
    _relay = true;
    _typedCode = code;
    tvId = id;
    _relayFailures = 0;
    _want = true;
    _retry?.cancel();
    _stopRefind();
    await _open();
  }

  /// The saved address failed: look for the TV with the saved id and connect
  /// to wherever it is now. Not found: try again a little later.
  void _findAgain() {
    final id = tvId;
    if (id == null || !_want) return;
    _stopRefind();
    _refind = finder.scan().listen((list) {
      for (final tv in list) {
        if (tv.id != id) continue;
        _stopRefind();
        final moved = tv.host != _host || tv.port != _port;
        _host = tv.host;
        _port = tv.port;
        unawaited(prefs.saveTv(host: tv.host, port: tv.port, id: id));
        _retry?.cancel();
        // same place as before: the TV is there but not ready yet, so wait a little
        if (moved) {
          _open();
        } else {
          _retry = Timer(const Duration(seconds: 2), _open);
        }
        return;
      }
    }, onDone: () {
      _refind = null;
      if (!_want) return;
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 3), _open);
    });
  }

  void _stopRefind() {
    _refind?.cancel();
    _refind = null;
  }

  Future<void> _open() async {
    _closeSocket();
    status = LinkStatus.connecting;
    error = null;
    notifyListeners();
    if (_relay) return _openRelay();
    try {
      final ws = await WebSocket.connect('ws://$_host:$_port/ws').timeout(const Duration(seconds: 4));
      _ws = ws;
      _codec = Codec(); // new connectionId per connection
      _lastRxMs = nowMs;
      ws.listen(_onFrame, onDone: _lost, onError: (_) => _lost(), cancelOnError: true);
      _send(Hello(phoneId: prefs.phoneId, token: prefs.tvToken));
      _beat = Timer.periodic(const Duration(seconds: 1), (_) {
        _send(const Beat());
        if (nowMs - _lastRxMs > 3000) _lost(); // 3 missed beats
      });
    } catch (e) {
      error = 'Could not reach ${tvName ?? 'the TV'}';
      if (tvId != null && _want) {
        _closeSocket();
        notifyListeners();
        _findAgain(); // moved to a new address or port?
      } else {
        _lost();
      }
    }
  }

  Future<void> _openRelay() async {
    final id = tvId;
    final uri = id != null ? relayPhoneUri(relayUrl, id: id) : relayPhoneUri(relayUrl, code: _typedCode);
    try {
      final ws = await WebSocket.connect(uri.toString()).timeout(const Duration(seconds: 8));
      if (!_want || !_relay) {
        ws.close(); // stopped or switched while dialling
        return;
      }
      _ws = ws;
      _codec = Codec();
      _lastRxMs = nowMs;
      void gone() {
        if (identical(ws, _ws)) _lost();
      }

      ws.listen((f) {
        if (identical(ws, _ws)) _onFrame(f);
      }, onDone: gone, onError: (_) => gone(), cancelOnError: true);
      // Hello and beats wait for "joined" (frames before it reach no TV).
    } catch (_) {
      error = "Could not reach the Chikuu server. Check the phone's internet.";
      _lost();
    }
  }

  void _onRelay(RelayControl c) {
    switch (c) {
      case RelayJoined(:final id):
        final token = prefs.tvId == id ? prefs.tvToken : null; // the saved token belongs to that TV
        tvId = id;
        _relayFailures = 0;
        unawaited(prefs.saveRelayTv(id));
        _send(Hello(phoneId: prefs.phoneId, token: token));
        _beat?.cancel();
        _beat = Timer.periodic(const Duration(seconds: 1), (_) {
          _send(const Beat());
          if (nowMs - _lastRxMs > 3000) _lost(); // 3 missed beats
        });
      case RelayError(:final reason):
        final byCode = tvId == null;
        error = switch (reason) {
          RelayReason.noTv when byCode => 'No TV with that code. Check the code on the TV.',
          RelayReason.noTv => 'The TV is not online. Open Chikuu on the TV.',
          RelayReason.slowDown => 'Too many tries. Wait a few minutes.',
          _ => 'Could not connect to the TV. Try again.',
        };
        // a typed code is not retried (the parent types again); a known TV is,
        // with backoff, unless the request itself was bad
        if (byCode || reason == RelayReason.badRequest) _want = false;
        notifyListeners();
      case RelayReplaced():
        _want = false;
        error = 'Another phone is now connected to this TV.';
        _lost();
      case RelayTvLeft():
        _lost();
        error = '${tvName ?? 'The TV'} went offline. Trying again…';
        notifyListeners();
      default:
        break; // TV-side frames and unknown kinds
    }
  }

  void _onFrame(dynamic frame) {
    if (frame is! String) return;
    _lastRxMs = nowMs;
    if (_relay) {
      final c = parseRelayControl(frame);
      if (c != null) return _onRelay(c);
    }
    final d = Codec.decode(frame);
    switch (d) {
      case DecodedPacket(:final packet):
        _onPacket(packet);
      case DecodedVersionMismatch():
        error = 'Please update the Chikuu app';
        notifyListeners();
      case DecodedUnknown():
      case DecodedMalformed():
        break; // logged and ignored
    }
  }

  void _onPacket(Packet p) {
    switch (p) {
      case Welcome():
        tvName = p.tvName;
        prefs.setTvName(p.tvName);
        if (p.bootId != _bootId) sync.clear(); // TV clock restarted
        _bootId = p.bootId;
        _clockBurst();
        sendFriends();
        _send(const PacksNeed([]));
      case PairRequired():
        final code = _relay ? _typedCode : null;
        if (code != null) {
          _send(Pair(code)); // the relay code is the pairing code
          return;
        }
        status = LinkStatus.needsCode;
        notifyListeners();
      case PairOk():
        prefs.setTvToken(p.token);
        lastPairFail = null;
        _typedCode = null;
      case PairFail():
        lastPairFail = p;
        if (_relay && status != LinkStatus.needsCode) {
          _typedCode = null; // the parent types the code on the TV now
          status = LinkStatus.needsCode;
        }
        notifyListeners();
      case PacksReady():
        if (status != LinkStatus.ready) {
          status = LinkStatus.ready;
          notifyListeners();
          onLinked?.call(true);
        }
      case ClockReply():
        sync.add(t0: p.t0, t1: nowMs, tv: p.tv);
      case Tap():
        onTap?.call(p.wordId);
      case ErrorPacket():
        error = p.msg;
        notifyListeners();
      default:
        break;
    }
  }

  void _clockBurst() {
    for (var i = 0; i < 8; i++) {
      Timer(Duration(milliseconds: 50 * i), () => _send(ClockPing(nowMs)));
    }
    _clockRefresh?.cancel();
    _clockRefresh = Timer.periodic(const Duration(seconds: 10), (_) => _send(ClockPing(nowMs)));
  }

  void pair(String code) => _send(Pair(code));

  /// Tells the TV which friends to draw (after welcome, and after a library update).
  void sendFriends() {
    final r = registry?.call();
    if (r != null && !r.isEmpty) _send(Friends(r));
  }

  /// Sends a packet when the link is up; dropped otherwise (the snapshot on
  /// reconnect brings the TV back to the right place).
  void send(Packet p) {
    if (status == LinkStatus.ready) _send(p);
  }

  void _send(Packet p) {
    final ws = _ws;
    if (ws == null || ws.readyState != WebSocket.open) return;
    try {
      ws.add(_codec.encode(p));
    } catch (_) {}
  }

  void _lost() {
    final wasReady = status == LinkStatus.ready;
    _closeSocket();
    if (_relay && tvId == null) _want = false; // a typed code is not retried
    status = _want ? LinkStatus.connecting : LinkStatus.off;
    notifyListeners();
    if (wasReady) onLinked?.call(false);
    if (_want) {
      _retry?.cancel();
      _retry = Timer(_relay ? relayBackoff(_relayFailures++) : const Duration(seconds: 2), _open);
    }
  }

  void _closeSocket() {
    _beat?.cancel();
    _clockRefresh?.cancel();
    final ws = _ws;
    _ws = null;
    ws?.close();
  }

  /// "Forget this TV": unpair, then delete the token.
  Future<void> forget() async {
    _send(const Unpair());
    _want = false;
    _retry?.cancel();
    _stopRefind();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final wasReady = status == LinkStatus.ready;
    _closeSocket();
    status = LinkStatus.off;
    await prefs.forgetTv();
    tvName = null;
    tvId = null;
    _relay = false;
    _typedCode = null;
    notifyListeners();
    if (wasReady) onLinked?.call(false);
  }

  void disconnect() {
    _want = false;
    _retry?.cancel();
    _stopRefind();
    _lost();
  }
}
