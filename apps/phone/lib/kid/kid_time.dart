// Kid session time: a daily limit counted in foreground minutes, and a small
// visit log. The clock is replaceable so tests can move time.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Minutes of kid mode allowed per day.
// TODO: make this a parent setting on the "Usage" placeholder (parent_shell.dart).
const int kDailyLimitMinutes = 30;

/// How many visits `kid_log` keeps.
const int kKidLogMax = 200;

/// The time source for the kid timer and log; tests replace it.
class KidClock {
  static DateTime Function() now = DateTime.now;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `kid_used_<yyyy-mm-dd>` for the day of [t].
String kidUsedKey(DateTime t) => 'kid_used_${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';

/// Minutes used so far on the day of [t].
Future<double> kidUsedMinutes(DateTime t) async {
  final p = await SharedPreferences.getInstance();
  final v = p.get(kidUsedKey(t));
  return v is num ? v.toDouble() : 0;
}

/// Whether today's limit is already used up.
Future<bool> kidLimitReached() async => await kidUsedMinutes(KidClock.now()) >= kDailyLimitMinutes;

/// Appends one visit {id, start, end} (ISO strings) to `kid_log`, keeping the last [kKidLogMax].
Future<void> kidLogVisit(String id, DateTime start, DateTime end) async {
  final p = await SharedPreferences.getInstance();
  List<Object?> list;
  try {
    list = (jsonDecode(p.getString('kid_log') ?? '[]') as List).cast<Object?>();
  } catch (_) {
    list = [];
  }
  list.add({'id': id, 'start': start.toIso8601String(), 'end': end.toIso8601String()});
  if (list.length > kKidLogMax) list = list.sublist(list.length - kKidLogMax);
  await p.setString('kid_log', jsonEncode(list));
}

/// Counts foreground time into today's `kid_used_` total and calls [onLimit] once when it hits the limit.
class KidTimer {
  final VoidCallback onLimit;
  final Duration tick;
  Timer? _timer;
  DateTime? _since; // when the current foreground stretch was last counted
  bool _fired = false;
  late final AppLifecycleListener _life;

  KidTimer({required this.onLimit, this.tick = const Duration(seconds: 10)}) {
    _life = AppLifecycleListener(onResume: _resume, onInactive: _pause);
  }

  void start() {
    _resume();
  }

  void _resume() {
    if (_timer != null) return;
    _since = KidClock.now();
    _timer = Timer.periodic(tick, (_) => unawaited(_count()));
  }

  void _pause() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    unawaited(_count(stop: true));
  }

  Future<void> _count({bool stop = false}) async {
    final from = _since, now = KidClock.now();
    if (from == null) return;
    _since = stop ? null : now;
    final p = await SharedPreferences.getInstance();
    final key = kidUsedKey(now);
    final used = (p.get(key) is num ? (p.get(key) as num).toDouble() : 0) + now.difference(from).inMilliseconds / 60000;
    await p.setDouble(key, used);
    if (!_fired && used >= kDailyLimitMinutes) {
      _fired = true;
      onLimit();
    }
  }

  void dispose() {
    _life.dispose();
    final running = _timer != null;
    _timer?.cancel();
    _timer = null;
    if (running) unawaited(_count(stop: true));
  }
}
