// The TV's link to one phone (LLD 3.1, 2.3), whatever carries it: pairing
// code and tokens, heartbeat, clock replies, packet routing to the stage.
// Two carriers extend it: LinkServer (Android TV: WebSocket server + UDP
// discovery on the Wi-Fi) and RelayLink (TV browser: one socket out to the
// server's relay, whose code is the pairing code). No dart:io here, so the
// web build can use it.
import 'dart:async';
import 'dart:math';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stage/stage_model.dart';

/// One phone's connection, as the carrier sees it.
abstract interface class PhoneChannel {
  /// Sends one text frame (dropped when the channel is closed).
  void send(String frame);

  /// Ends this phone's connection.
  void close();
}

abstract class StageLink extends ChangeNotifier {
  final StageModel stage;
  final SharedPreferences prefs;
  late final PairingManager pairing;
  late final String tvId;
  final String bootId;

  /// Shown on the pairing screen (and in the phone's list of found TVs).
  late String tvName = tvShortName;

  PhoneChannel? _phone;
  Codec _codec = Codec();
  bool _phoneAuthed = false;
  bool showCode = false; // code overlay requested by a phone
  Timer? _beat;
  int lastPacketMs = 0;
  String? lastError;
  String? _authedToken;

  /// Any packet from the phone (for the watchdog).
  void Function()? onPacket;

  StageLink(this.stage, this.prefs) : bootId = _hex(8) {
    tvId = prefs.getString('tv_id') ?? _hex(8);
    prefs.setString('tv_id', tvId);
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

  /// True for the relay carrier (web TV): the code on screen is also how the
  /// phone finds this TV.
  bool get viaRelay => false;

  /// False while the carrier itself is not up yet (relay not connected).
  bool get carrierReady => true;

  Future<void> start();

  /// Heartbeat: a beat each second; 3 missed beats from the phone drop it.
  @protected
  void startBeat() {
    _beat?.cancel();
    _beat = Timer.periodic(const Duration(seconds: 1), (_) {
      _send(const Beat());
      if (_phone != null && stage.nowMs - lastPacketMs > 3000) dropPhone();
    });
  }

  /// A phone connected over [ch]; it replaces the one before (one phone at a time).
  @protected
  void phoneConnected(PhoneChannel ch) {
    dropPhone(silent: true);
    _phone = ch;
    _phoneAuthed = false;
    _codec = Codec();
    lastPacketMs = stage.nowMs;
    notifyListeners();
  }

  /// [ch] went away.
  @protected
  void phoneGone(PhoneChannel ch) {
    if (identical(ch, _phone)) dropPhone();
  }

  /// The current phone's channel (null when none).
  @protected
  PhoneChannel? get phone => _phone;

  /// One text frame from the phone on [ch].
  @protected
  void phoneFrame(PhoneChannel ch, String frame) {
    if (!identical(ch, _phone)) return;
    lastPacketMs = stage.nowMs;
    onPacket?.call();
    switch (Codec.decode(frame)) {
      case DecodedPacket(:final packet):
        _onPacket(packet);
      case DecodedVersionMismatch():
        _send(const ErrorPacket('version', 'Please update the Chikuu app'));
        lastError = 'Please update the Chikuu app';
        ch.close();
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
        // demo: packs are built into the app; nothing to fetch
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
    final ch = _phone;
    if (ch == null) return;
    try {
      ch.send(_codec.encode(p));
    } catch (_) {}
  }

  /// Forgets the current phone and closes its channel.
  @protected
  void dropPhone({bool silent = false}) {
    final ch = _phone;
    _phone = null;
    _phoneAuthed = false;
    stage.linked = false;
    ch?.close();
    if (!silent) notifyListeners();
  }

  /// "Reset pairing" from the remote: forget every phone.
  Future<void> resetPairing() async {
    pairing.reset();
    await prefs.setStringList('tokens', const []);
    dropPhone();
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
    dropPhone(silent: true);
    _beat?.cancel();
    super.dispose();
  }
}
