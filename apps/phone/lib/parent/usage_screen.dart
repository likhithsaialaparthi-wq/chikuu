// Usage: today's kid-mode minutes, the daily limit the parent picks, the last
// 7 days and the recent visits. Everything comes from this phone's SharedPreferences.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/theme.dart';
import '../kid/kid_time.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _mins(double m) => m > 0 && m < 1 ? '<1 min' : '${m.round()} min';

class _Visit {
  final DateTime start, end;
  const _Visit(this.start, this.end);
  double get minutes => end.difference(start).inMilliseconds / 60000;
}

class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key});
  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> {
  bool _loaded = false;
  int _limit = kDailyLimitMinutes;
  late DateTime _today;
  List<double> _days = const []; // oldest first, last entry is today
  List<_Visit> _visits = const []; // newest first

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final now = KidClock.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <double>[];
    for (var i = 6; i >= 0; i--) {
      final v = p.get(kidUsedKey(DateTime(today.year, today.month, today.day - i)));
      days.add(v is num ? v.toDouble() : 0);
    }
    final visits = <_Visit>[];
    try {
      for (final e in jsonDecode(p.getString('kid_log') ?? '[]') as List) {
        final s = DateTime.tryParse('${(e as Map)['start']}'), n = DateTime.tryParse('${e['end']}');
        if (s != null && n != null) visits.add(_Visit(s, n));
      }
    } catch (_) {}
    visits.sort((a, b) => b.start.compareTo(a.start));
    final limit = await kidDailyLimit(p);
    if (!mounted) return;
    setState(() {
      _today = today;
      _days = days;
      _visits = visits.take(10).toList();
      _limit = limit;
      _loaded = true;
    });
  }

  Future<void> _pick(int m) async {
    setState(() => _limit = m);
    await kidSetDailyLimit(m);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.pBg,
      appBar: AppBar(title: Text('Usage', style: headStyle(size: 20))),
      body: !_loaded
          ? const SizedBox.shrink()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              _todayCard(),
              const SizedBox(height: 16),
              _limitCard(),
              const SizedBox(height: 16),
              _weekCard(),
              const SizedBox(height: 16),
              _visitsCard(),
            ]),
    );
  }

  Widget _todayCard() {
    final used = _days.last;
    final frac = (used / _limit).clamp(0.0, 1.0);
    return Container(
      key: const Key('usage-today'),
      padding: const EdgeInsets.all(20),
      decoration: cardBox(radius: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('TODAY', style: labelStyle()),
        const SizedBox(height: 8),
        Text('${used.floor()} of $_limit minutes used', key: const Key('usage-today-text'), style: headStyle(size: 22)),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            key: const Key('usage-today-bar'),
            value: frac,
            minHeight: 12,
            backgroundColor: C.biscuit,
            color: used >= _limit ? C.danger : C.orange,
          ),
        ),
      ]),
    );
  }

  Widget _limitCard() => Container(
        padding: const EdgeInsets.all(20),
        decoration: cardBox(radius: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('DAILY LIMIT', style: labelStyle()),
          const SizedBox(height: 4),
          Text('How long kid mode can be used each day. Saved as soon as you tap.',
              style: bodyStyle(size: 14, color: C.pMute)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in kDailyLimitChoices)
              ChoiceChip(
                key: Key('usage-limit-$m'),
                label: Text('$m min'),
                selected: _limit == m,
                selectedColor: C.orange,
                labelStyle: bodyStyle(size: 14, weight: FontWeight.w700, color: _limit == m ? Colors.white : C.pInk),
                onSelected: (_) => _pick(m),
              ),
          ]),
        ]),
      );

  Widget _weekCard() {
    final top = _days.fold<double>(_limit.toDouble(), (a, b) => b > a ? b : a);
    return Container(
      key: const Key('usage-week'),
      padding: const EdgeInsets.all(20),
      decoration: cardBox(radius: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('LAST 7 DAYS', style: labelStyle()),
        const SizedBox(height: 8),
        if (_days.every((d) => d == 0))
          Text('Nothing recorded yet.', key: const Key('usage-week-empty'), style: bodyStyle(size: 15, color: C.pMute)),
        for (var i = 6; i >= 0; i--)
          Builder(builder: (_) {
            final d = DateTime(_today.year, _today.month, _today.day - i);
            final m = _days[6 - i];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                SizedBox(
                  width: 84,
                  child: Text('${_weekdays[d.weekday - 1]} ${_date(d)}', style: bodyStyle(size: 14)),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                        value: m / top, minHeight: 8, backgroundColor: C.biscuit, color: C.orange),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Text(m == 0 ? '0 min' : _mins(m),
                      key: Key('usage-day-$i'),
                      textAlign: TextAlign.end,
                      style: bodyStyle(size: 14, weight: FontWeight.w700)),
                ),
              ]),
            );
          }),
      ]),
    );
  }

  Widget _visitsCard() => Container(
        key: const Key('usage-visits'),
        padding: const EdgeInsets.all(20),
        decoration: cardBox(radius: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('RECENT VISITS', style: labelStyle()),
          const SizedBox(height: 8),
          if (_visits.isEmpty)
            Text('No visits recorded yet.', key: const Key('usage-visits-empty'), style: bodyStyle(size: 15, color: C.pMute)),
          for (final v in _visits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(children: [
                Expanded(
                  child: Text('${_date(v.start)}, ${_time(v.start)}–${_time(v.end)}', style: bodyStyle(size: 14)),
                ),
                Text(_mins(v.minutes), style: bodyStyle(size: 14, weight: FontWeight.w700)),
              ]),
            ),
        ]),
      );
}
