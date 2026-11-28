// `fake` adapter (LLD 6.3): scripted events, for tests and rehearsals.
import 'dart:async';

import 'speech.dart';

class FakeSpeechProvider implements SpeechProvider {
  @override
  final String id;
  @override
  final Set<String> langs;
  @override
  bool get usesRecordMic => false;

  FakeSpeechProvider({this.id = 'fake', this.langs = const {'te-IN', 'hi-IN', 'en-IN'}});

  StreamController<SpeechEvent>? _ctl;
  ListenRequest? _req;
  final List<ListenRequest> requests = [];
  int begins = 0, finishes = 0, cancels = 0;

  /// What the next hold-to-talk release returns as Final (if set).
  String? nextUtterance;

  /// True while a listen() stream is open.
  bool get listening => _ctl != null && !_ctl!.isClosed && !_ended;
  bool _ended = false; // a Final or SpeechError was sent: the listen is over
  ListenRequest? get current => listening ? _req : null;

  @override
  Future<void> prepare(String lang) async {}

  @override
  Stream<SpeechEvent> listen(ListenRequest r) {
    _ctl?.close();
    _ended = false;
    _req = r;
    requests.add(r);
    final c = StreamController<SpeechEvent>(sync: true);
    _ctl = c;
    return c.stream;
  }

  @override
  Future<void> begin() async {
    begins++;
    final r = _req;
    if (r != null && listening) _ctl!.add(SpeechStart(r.turnId));
  }

  @override
  Future<void> finish() async {
    finishes++;
    final u = nextUtterance;
    if (u != null) {
      nextUtterance = null;
      emitFinal(u);
    }
  }

  @override
  Future<void> cancel() async {
    cancels++;
    final c = _ctl;
    final r = _req;
    if (c != null && !c.isClosed && r != null) {
      c.add(SpeechError(r.turnId, SpeechErrorKind.aborted));
      await c.close();
    }
  }

  // ---- scripting -----------------------------------------------------------

  void emitStart() => _emit((id) => SpeechStart(id));
  void emitLevel(double v) => _emit((id) => SpeechLevel(id, v));
  void emitPartial(String text, [double? conf]) => _emit((id) => SpeechPartial(id, [Alt(text, conf)]));

  void emitFinal(String text, [double? conf]) {
    final c = _ctl;
    _endWith((id) => SpeechFinal(id, [Alt(text, conf)]));
    c?.close();
  }

  void emitError(SpeechErrorKind kind) {
    final c = _ctl;
    _endWith((id) => SpeechError(id, kind));
    c?.close();
  }

  /// Emits an event for an OLD turn id (to test event hygiene).
  void emitStale(SpeechEvent e) {
    if (_ctl != null && !_ctl!.isClosed) _ctl!.add(e);
  }

  void _endWith(SpeechEvent Function(String turnId) f) {
    final r = _req;
    if (r == null || !listening) return;
    _ended = true;
    _ctl!.add(f(r.turnId));
  }

  void _emit(SpeechEvent Function(String turnId) f) {
    final r = _req;
    if (r != null && listening) _ctl!.add(f(r.turnId));
  }
}
