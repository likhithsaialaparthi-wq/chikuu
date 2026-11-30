import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(WidgetTester t, {bool calm = false, Size size = const Size(400, 800)}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: calm),
      child: const SplashGate(child: Scaffold(body: Text('home'))),
    ),
  );
}

String _shown(WidgetTester t, String friend) => (t.widget<Image>(find.byKey(Key('splash-$friend'))).image as AssetImage).assetName;

void main() {
  test('about 6-8 s long', () {
    expect(kSplashDuration.inMilliseconds, inInclusiveRange(6000, 8000));
  });

  testWidgets('plays once with no button, then shows the app by itself', (t) async {
    await t.pumpWidget(_app(t));
    expect(find.byKey(const Key('splash')), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
    await t.pump(kSplashDuration + const Duration(milliseconds: 50));
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('both bunnies hop in from the corners, wave hello, then cheer', (t) async {
    await t.pumpWidget(_app(t));
    // Vennela starts later than Surya.
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('splash-surya')), findsOneWidget);
    expect(find.byKey(const Key('splash-vennela')), findsNothing);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('splash-vennela')), findsOneWidget);
    // Hopping: hello frame 00.
    expect(_shown(t, 'surya'), 'packages/chikuu_core/assets/splash/surya_hello/00.webp');
    // Landed (by ~2.1 s): waving.
    await t.pump(const Duration(milliseconds: 2500));
    expect(_shown(t, 'surya'), contains('surya_hello/'));
    expect(_shown(t, 'surya'), isNot(contains('/00.webp')));
    // Then the cheer, holding its last frame.
    await t.pump(const Duration(milliseconds: 3600));
    expect(_shown(t, 'surya'), 'packages/chikuu_core/assets/splash/surya_cheer/34.webp');
    expect(_shown(t, 'vennela'), contains('vennela_cheer/'));
    // Surya on the left, Vennela on the right.
    final s = t.getCenter(find.byKey(const Key('splash-surya')));
    final v = t.getCenter(find.byKey(const Key('splash-vennela')));
    expect(s.dx, lessThan(200));
    expect(v.dx, greaterThan(200));
    await t.pump(kSplashDuration);
  });

  testWidgets('the Chikuu letters drop in from 2.4 s', (t) async {
    await t.pumpWidget(_app(t));
    await t.pump(const Duration(seconds: 2));
    Opacity letter(int i) => t.widget<Opacity>(find.ancestor(of: find.text('Chikuu'[i]).first, matching: find.byType(Opacity)).first);
    expect(letter(0).opacity, 0);
    await t.pump(const Duration(seconds: 2));
    for (var i = 0; i < 6; i++) {
      expect(letter(i).opacity, 1);
    }
    await t.pump(kSplashDuration);
  });

  testWidgets('landscape (TV): bunnies at most 0.74 x height', (t) async {
    await t.pumpWidget(_app(t, size: const Size(1280, 720)));
    await t.pump(const Duration(seconds: 3));
    expect(t.getSize(find.byKey(const Key('splash-surya'))).height, lessThanOrEqualTo(720 * 0.74 + 0.01));
    await t.pump(kSplashDuration);
  });

  testWidgets('a tap skips to the end', (t) async {
    await t.pumpWidget(_app(t));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('splash')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 550)); // only the 0.5 s fade-out is left
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
  });

  testWidgets('reduce motion: bunnies stand still in place, then it finishes', (t) async {
    await t.pumpWidget(_app(t, calm: true));
    await t.pump(const Duration(milliseconds: 100));
    expect(_shown(t, 'surya'), contains('surya_cheer/34'));
    final at = t.getCenter(find.byKey(const Key('splash-surya')));
    await t.pump(const Duration(seconds: 2));
    expect(t.getCenter(find.byKey(const Key('splash-surya'))), at);
    await t.pump(kSplashDuration);
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
  });

  testWidgets('the letters have a Material ancestor (no yellow debug underline)', (t) async {
    await t.pumpWidget(_app(t));
    await t.pump(const Duration(seconds: 4));
    final title = find.byKey(const Key('splash-title'));
    expect(find.ancestor(of: title, matching: find.byType(Material)), findsWidgets);
    final style = DefaultTextStyle.of(t.element(find.text('C'))).style;
    expect(style.decoration, isNot(TextDecoration.underline));
    await t.pump(kSplashDuration);
  });

  testWidgets('play: false shows the app straight away, with no splash frames loaded', (t) async {
    await t.pumpWidget(const MaterialApp(home: SplashGate(play: false, child: Scaffold(body: Text('home')))));
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
