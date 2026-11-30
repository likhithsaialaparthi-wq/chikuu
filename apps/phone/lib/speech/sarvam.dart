// `sarvam` adapter (LLD 6.3): one WebSocket per turn through the backend
// `/stt-proxy` (chikuu/server). Hold-to-talk with manual endpointing:
// begin() -> {"type":"start"} and PCM16 16 kHz mono frames of 100 ms;
// finish() -> {"type":"finish"}; cancel() -> {"type":"cancel"}.
// No audio is kept: frames go straight to the socket.
// The proxy takes BACKEND_TOKEN, or (live talk on) the phone's install token
// from [SarvamProvider.auth]. Release builds open only wss:// sockets.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:record/record.dart';

class SarvamProvider implements SpeechProvider {
  final String wsBase; // ws://host:8787
  final String token;
  /// Release build: only wss:// sockets are opened.
  final bool release;
  SarvamProvider({required this.wsBase, required this.token, this.release = kReleaseMode});

  /// Live talk on: the install token for the proxy, used instead of [token].
  Future<String> Function()? auth;

  /// Live talk on: the proxy refused [auth]'s token (401/403).
  void Function(String refused)? onAuthRefused;

  @override
  String get id => 'sarvam';
  @override
  Set<String> get langs => const {'te-IN', 'hi-IN', 'en-IN'};
  @override
  bool get usesRecordMic => true;

  final AudioRecorder _rec = AudioRecorder();
  WebSocket? _ws;
  StreamController<SpeechEvent>? _ctl;
  StreamSubscription<Uint8List>? _mic;
  String _turn = '';
  bool _ended = true;
  bool _wantStart = false; // begin() before the socket was open
  final BytesBuilder _buf = BytesBuilder(copy: false);
  Timer? _finalTimeout;
  static const _frameBytes = 3200; // 100 ms of 16 kHz 16-bit mono

  Future<bool> ensurePermission() => _rec.hasPermission();

  @override
  Future<void> prepare(String lang) async {}

  @override
  Stream<SpeechEvent> listen(ListenRequest r) {
    _reset();
    _turn = r.turnId;
    _ended = false;
    final ctl = StreamController<SpeechEvent>();
    _ctl = ctl;
    _connect(r);
    return ctl.stream;
  }

  Future<void> _connect(ListenRequest r) async {
    final q = {
      'lang': r.lang,
      'mode': 'codemix',
      'endpointing': r.mode == ListenMode.holdToTalk ? 'manual' : 'vad',
      if (r.hints.isNotEmpty) 'keyterms': jsonEncode(r.hints.where((h) => h.length <= 64).take(50).toList()),
      if (r.mode == ListenMode.handsFree) 'silence_ms': '${r.eosSilence.inMilliseconds}',
    };
    final uri = Uri.parse('$wsBase/stt-proxy').replace(queryParameters: q);
    final turn = r.turnId;
    if (release && uri.scheme != 'wss') {
      _end(SpeechError(turn, SpeechErrorKind.server, 'insecure backend'));
      return;
    }
    final auth = this.auth;
    var bearer = token;
    try {
      if (auth != null) bearer = await auth().timeout(const Duration(seconds: 6));
      final ws = await WebSocket.connect(uri.toString(), headers: {'Authorization': 'Bearer $bearer'})
          .timeout(const Duration(seconds: 4));
      if (turn != _turn || _ended) {
        ws.close();
        return;
      }
      _ws = ws;
      ws.listen((m) => _onMessage(turn, m), onDone: () {
        if (turn == _turn && !_ended) _end(SpeechError(turn, SpeechErrorKind.server, 'socket closed'));
      }, onError: (_) {
        if (turn == _turn && !_ended) _end(SpeechError(turn, SpeechErrorKind.noNetwork));
      });
      if (_wantStart) {
        _wantStart = false;
        _sendStart();
      }
    } on WebSocketException catch (e) {
      final kind = _kindFromHandshake(e.message);
      if (kind == SpeechErrorKind.auth && auth != null) onAuthRefused?.call(bearer); // the next turn registers again
      if (turn == _turn) _end(SpeechError(turn, kind, e.message));
    } catch (e) {
      if (turn == _turn) _end(SpeechError(turn, SpeechErrorKind.noNetwork, '$e'));
    }
  }

  SpeechErrorKind _kindFromHandshake(String msg) {
    if (msg.contains('401') || msg.contains('403')) return SpeechErrorKind.auth;
    if (msg.contains('429')) return SpeechErrorKind.rateLimit;
    return SpeechErrorKind.noNetwork;
  }

  void _onMessage(String turn, dynamic m) {
    if (turn != _turn || _ended || m is! String) return;
    Map<String, Object?> j;
    try {
      j = (jsonDecode(m) as Map).cast<String, Object?>();
    } catch (_) {
      return;
    }
    switch (j['type']) {
      case 'partial':
        _add(SpeechPartial(turn, [Alt((j['text'] as String?) ?? '')]));
      case 'final':
        _end(SpeechFinal(turn, [Alt((j['text'] as String?) ?? '')]));
      case 'speech_start':
        _add(SpeechStart(turn));
      case 'error':
        final kind = j['kind'] as String?;
        if (j['fatal'] == true) {
          final k = kind == 'badRequest' ? SpeechErrorKind.server : speechErrorKindFromName(kind);
          _end(SpeechError(turn, k, j['message'] as String?));
        }
      default:
        break; // ready, speech_end, session_end, pong
    }
  }

  @override
  Future<void> begin() async {
    if (_ended) return;
    _add(SpeechStart(_turn));
    if (_ws == null) {
      _wantStart = true;
    } else {
      _sendStart();
    }
  }

  Future<void> _sendStart() async {
    _ws?.add(jsonEncode({'type': 'start'}));
    final turn = _turn;
    try {
      final stream = await _rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        noiseSuppress: true,
      ));
      if (_ended || turn != _turn) {
        // finish()/cancel() ran while the mic was opening: close it again
        try {
          await _rec.stop();
        } catch (_) {}
        return;
      }
      _mic = stream.listen(_onPcm);
    } catch (e) {
      _end(SpeechError(_turn, SpeechErrorKind.server, 'mic: $e'));
    }
  }

  void _onPcm(Uint8List chunk) {
    _buf.add(chunk);
    while (_buf.length >= _frameBytes) {
      final all = _buf.takeBytes();
      final frame = Uint8List.sublistView(all, 0, _frameBytes);
      _ws?.add(frame);
      _add(SpeechLevel(_turn, _level(frame)));
      if (all.length > _frameBytes) _buf.add(Uint8List.sublistView(all, _frameBytes));
    }
  }

  /// Frame RMS mapped -50..-10 dBFS -> 0..1 (LLD 6.4).
  double _level(Uint8List frame) {
    final bd = ByteData.sublistView(frame);
    var sum = 0.0;
    final n = frame.length ~/ 2;
    for (var i = 0; i < n; i++) {
      final s = bd.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    final rms = sqrt(sum / max(1, n));
    final db = rms <= 0 ? -100.0 : 20 * log(rms) / ln10;
    return ((db + 50) / 40).clamp(0.0, 1.0);
  }

  @override
  Future<void> finish() async {
    if (_ended) return;
    await _stopMic();
    final rest = _buf.takeBytes();
    if (rest.isNotEmpty) _ws?.add(rest);
    if (_ws == null) {
      _end(SpeechFinal(_turn, const []));
      return;
    }
    _ws?.add(jsonEncode({'type': 'finish'}));
    final turn = _turn;
    _finalTimeout = Timer(const Duration(seconds: 6), () {
      if (turn == _turn && !_ended) _end(SpeechError(turn, SpeechErrorKind.server, 'no final'));
    });
  }

  @override
  Future<void> cancel() async {
    if (_ended) return;
    await _stopMic();
    try {
      _ws?.add(jsonEncode({'type': 'cancel'}));
    } catch (_) {}
    _end(SpeechError(_turn, SpeechErrorKind.aborted));
  }

  Future<void> _stopMic() async {
    await _mic?.cancel();
    _mic = null;
    try {
      await _rec.stop();
    } catch (_) {}
  }

  void _add(SpeechEvent e) {
    final c = _ctl;
    if (c != null && !c.isClosed && !_ended) c.add(e);
  }

  void _end(SpeechEvent e) {
    if (_ended) return;
    _add(e);
    _ended = true;
    _finalTimeout?.cancel();
    _stopMic();
    _buf.clear();
    _ctl?.close();
    final ws = _ws;
    _ws = null;
    ws?.close();
  }

  void _reset() {
    if (!_ended) _end(SpeechError(_turn, SpeechErrorKind.aborted));
    _wantStart = false;
  }
}
