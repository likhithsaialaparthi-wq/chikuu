// Pairing rules on the TV (LLD 3.1, 3.2) and clock-offset estimate (LLD 4.1).
import 'dart:convert';
import 'dart:math';

sealed class PairOutcome {
  const PairOutcome();
}

class PairAccepted extends PairOutcome {
  final String token;
  const PairAccepted(this.token);
}

class PairRejected extends PairOutcome {
  final int triesLeft, cooldownSec;
  const PairRejected(this.triesLeft, this.cooldownSec);
}

/// Holds the 4-digit code, wrong-try counting and the stored tokens.
/// Time comes from [nowMs] so tests can drive it.
class PairingManager {
  static const codeLifetimeMs = 10 * 60 * 1000;
  static const maxTries = 5;
  static const cooldownMs = 30 * 1000;
  static const maxTokens = 5;

  final Random _rng;
  final int Function() nowMs;
  final List<String> _tokens; // oldest first
  String _code = '';
  int _codeBornMs = 0;
  int _wrong = 0;
  int _cooldownUntilMs = 0;
  String? _fixed;

  PairingManager({required this.nowMs, Random? random, List<String> tokens = const []})
      : _rng = random ?? Random.secure(),
        _tokens = List.of(tokens) {
    _newCode();
  }

  List<String> get tokens => List.unmodifiable(_tokens);
  bool get hasTokens => _tokens.isNotEmpty;

  /// A code given from outside instead of the TV's own: on the web TV the
  /// relay's code is both how the phone finds the TV and the pairing code.
  /// It does not expire or change after a pairing; null = the TV's own code.
  String? get fixedCode => _fixed;
  set fixedCode(String? c) {
    _fixed = c;
    _wrong = 0;
  }

  /// The code to show; renews it when it has expired or a cooldown ended.
  String get code {
    final fixed = _fixed;
    if (fixed != null) return fixed;
    final now = nowMs();
    if (now - _codeBornMs >= codeLifetimeMs) _newCode();
    return _code;
  }

  bool get inCooldown => nowMs() < _cooldownUntilMs;
  int get cooldownLeftSec => inCooldown ? ((_cooldownUntilMs - nowMs()) / 1000).ceil() : 0;

  void _newCode() {
    _code = (1000 + _rng.nextInt(9000)).toString();
    _codeBornMs = nowMs();
    _wrong = 0;
  }

  bool isKnownToken(String? t) => t != null && _tokens.contains(t);

  PairOutcome tryCode(String attempt) {
    if (inCooldown) return PairRejected(0, cooldownLeftSec);
    final current = code; // may renew on expiry
    if (attempt.trim() == current) {
      final t = _newToken();
      _tokens.add(t);
      while (_tokens.length > maxTokens) {
        _tokens.removeAt(0);
      }
      _newCode(); // a used code is never reused
      return PairAccepted(t);
    }
    _wrong++;
    if (_wrong >= maxTries) {
      _cooldownUntilMs = nowMs() + cooldownMs;
      _code = (1000 + _rng.nextInt(9000)).toString();
      _codeBornMs = _cooldownUntilMs;
      _wrong = 0;
      return const PairRejected(0, cooldownMs ~/ 1000);
    }
    return PairRejected(maxTries - _wrong, 0);
  }

  void unpair(String token) => _tokens.remove(token);
  void reset() {
    _tokens.clear();
    _newCode();
  }

  String _newToken() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}

/// Clock offset from ping samples (LLD 4.1): the sample with the lowest rtt
/// among the last 6. `offset = tv - (t0 + t1) / 2`.
class ClockSync {
  final List<({int rtt, double offset})> _samples = [];
  int poorRttMs;
  ClockSync({this.poorRttMs = 60});

  void add({required int t0, required int t1, required int tv}) {
    _samples.add((rtt: t1 - t0, offset: tv - (t0 + t1) / 2));
    if (_samples.length > 6) _samples.removeAt(0);
  }

  bool get ready => _samples.isNotEmpty;

  ({int rtt, double offset})? get _best =>
      _samples.isEmpty ? null : _samples.reduce((a, b) => b.rtt < a.rtt ? b : a);

  /// TV clock = phone clock + offset.
  int get offsetMs => (_best?.offset ?? 0).round();
  bool get clockPoor => (_best?.rtt ?? 0) > poorRttMs;
  void clear() => _samples.clear();
}
