import 'dart:convert';
import 'dart:io';

import 'package:chikuu_phone/library/library_image.dart';
import 'package:chikuu_phone/library/stand_ins.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 200, height: 200, child: child))));

void main() {
  tearDown(() => StandIns.instance = null);

  test('the bundled table parses and covers letters, numbers, clocks, colours, photos, emoji', () {
    final t = StandIns.parse(File('assets/library/stand_ins.json').readAsStringSync());
    expect(t.byId.length, greaterThan(1000));
    expect(t.byId['te-letter-ka']?.letter, 'క');
    expect(t.byId['number-7']?.number, 7);
    expect(t.byId['clock-3-30']?.clock, '3:30');
    expect(t.byId['colour-red']?.colour, 'red');
    expect(t.byId['cow']?.emoji, '🐄');
    final diyas = t.byId['numbers-1-to-10-eight-diyas']!;
    expect((diyas.emoji, diyas.count), ('🪔', 8));
    expect(t.byId.values.any((s) => s.photo != null), isTrue);
    expect(t.byId['coin-5']?.coins, [5]);
    expect(t.byId['coins-5-2-1']?.coins, [5, 2, 1]);
    expect(t.byId['note-100']?.notes, [100]);
  });

  test('idOf takes the file name without its extension', () {
    expect(StandIns.idOf('images/graphic/te-letter-ka.webp'), 'te-letter-ka');
    expect(StandIns.idOf('cow'), 'cow');
  });

  testWidgets('a missing picture shows its stand-in instead of the plain placeholder', (tester) async {
    StandIns.instance = StandIns.parse(jsonEncode({
      'cow': {'emoji': '🐄'},
      'number-7': {'number': 7},
      'numbers-eight-diyas': {'emoji': '🪔', 'count': 8},
    }));
    const ph = Text('PLACEHOLDER');
    await tester.pumpWidget(_host(const LibraryImage(path: 'images/graphic/cow.webp', placeholder: ph)));
    expect(find.text('🐄'), findsOneWidget);
    expect(find.text('PLACEHOLDER'), findsNothing);

    await tester.pumpWidget(_host(const LibraryImage(path: 'images/graphic/number-7.webp', placeholder: ph)));
    expect(find.text('7'), findsOneWidget);

    await tester.pumpWidget(_host(const LibraryImage(path: 'images/graphic/numbers-eight-diyas.webp', placeholder: ph)));
    expect(find.text('🪔'), findsNWidgets(8));

    // no stand-in for this id: the placeholder, as before
    await tester.pumpWidget(_host(const LibraryImage(path: 'images/graphic/unknown.webp', placeholder: ph)));
    expect(find.text('PLACEHOLDER'), findsOneWidget);
  });

  testWidgets('coins and notes show their values, so they can be told apart', (tester) async {
    await tester.pumpWidget(_host(const StandInPicture(StandIn(coins: [5, 2], notes: [10]))));
    expect(find.text('5'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('₹10'), findsOneWidget);
  });

  testWidgets('a clock stand-in paints without errors', (tester) async {
    await tester.pumpWidget(_host(const StandInPicture(StandIn(clock: '3:30'))));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
