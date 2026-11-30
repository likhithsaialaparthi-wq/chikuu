import 'package:chikuu_phone/app/theme.dart';
import 'package:chikuu_phone/kid/kid_time.dart';
import 'package:chikuu_phone/parent/usage_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester t, Map<String, Object> prefs) async {
  t.view.physicalSize = const Size(800, 3000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues(prefs);
  KidClock.now = () => DateTime(2026, 11, 30, 10);
  addTearDown(() => KidClock.now = DateTime.now);
  await t.pumpWidget(MaterialApp(theme: parentTheme(), home: const UsageScreen()));
  await t.pumpAndSettle();
}

void main() {
  test('limit defaults to 30 and follows the setting', () async {
    SharedPreferences.setMockInitialValues({'kid_used_2026-11-30': 20.0});
    KidClock.now = () => DateTime(2026, 11, 30, 10);
    addTearDown(() => KidClock.now = DateTime.now);
    expect(await kidDailyLimit(), 30);
    expect(await kidDailyLimit(), kDailyLimitMinutes);
    expect(await kidLimitReached(), isFalse);
    await kidSetDailyLimit(15);
    expect(await kidDailyLimit(), 15);
    expect(await kidLimitReached(), isTrue);
    await kidSetDailyLimit(60);
    expect(await kidLimitReached(), isFalse);
  });

  testWidgets('Usage shows today, saves a new limit, lists 7 days and visits', (t) async {
    await _pump(t, {
      'kid_used_2026-11-30': 12.0,
      'kid_used_2026-11-29': 25.0,
      'kid_log': '[{"id":"a","start":"2026-11-29T09:00:00.000","end":"2026-11-29T09:25:00.000"},'
          '{"id":"b","start":"2026-11-30T09:48:00.000","end":"2026-11-30T10:00:00.000"}]',
    });
    expect(find.text('12 of 30 minutes used'), findsOneWidget);
    expect(find.byKey(const Key('usage-today-bar')), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      expect(find.byKey(Key('usage-day-$i')), findsOneWidget);
    }
    expect(find.text('Sun 29 Nov'), findsOneWidget);
    expect(find.text('Mon 30 Nov'), findsOneWidget);
    expect(find.text('25 min'), findsNWidgets(2)); // the day row and the visit row
    expect(find.text('30 Nov, 09:48–10:00'), findsOneWidget);
    expect(find.text('29 Nov, 09:00–09:25'), findsOneWidget);
    // newest visit first
    expect(t.getTopLeft(find.text('30 Nov, 09:48–10:00')).dy < t.getTopLeft(find.text('29 Nov, 09:00–09:25')).dy, isTrue);

    await t.ensureVisible(find.byKey(const Key('usage-limit-60')));
    await t.tap(find.byKey(const Key('usage-limit-60')));
    await t.pumpAndSettle();
    expect(find.text('12 of 60 minutes used'), findsOneWidget);
    expect(await kidDailyLimit(), 60);
  });

  testWidgets('Usage shows empty states when nothing is recorded', (t) async {
    await _pump(t, {});
    expect(find.text('0 of 30 minutes used'), findsOneWidget);
    expect(find.byKey(const Key('usage-week-empty')), findsOneWidget);
    expect(find.byKey(const Key('usage-visits-empty')), findsOneWidget);
  });
}
