import 'dart:typed_data';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// 1x1 transparent PNG so the test needs no asset bundle.
final _png = MemoryImage(Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]));

Widget _app(String lang, {bool calm = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: const Size(400, 800), disableAnimations: calm),
        child: SplashGate(image: _png, lang: lang, child: const Scaffold(body: Text('home'))),
      ),
    );

void main() {
  test('title per language, English fallback', () {
    expect(splashTitle('te'), 'నమస్తే!');
    expect(splashTitle('hi'), 'नमस्ते!');
    expect(splashTitle('kn'), 'ನಮಸ್ತೆ!');
    expect(splashTitle('en'), 'Namaste!');
    expect(splashTitle('ta'), 'Namaste!');
    expect(splashTitle('en', welcomeBack: true), 'Welcome back!');
    expect(splashTitle('te', welcomeBack: true), 'మళ్ళీ స్వాగతం!');
    expect(splashTitle('ta', welcomeBack: true), 'Welcome back!');
  });

  testWidgets('welcome back title, and the picture is fully shown from the first frame', (t) async {
    await t.pumpWidget(MaterialApp(home: SplashGate(image: _png, lang: 'en', welcomeBack: true, child: const SizedBox())));
    final pic = t.widget<Opacity>(find.ancestor(of: find.byType(Image), matching: find.byType(Opacity)).first);
    expect(pic.opacity, 1.0);
    await t.pump(const Duration(milliseconds: 1500));
    expect(find.text('Welcome back!'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('plays once with no button, then shows the app by itself', (t) async {
    await t.pumpWidget(_app('te'));
    expect(find.byKey(const Key('splash')), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
    await t.pump(const Duration(milliseconds: 1500));
    expect(find.text('నమస్తే!'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2000));
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('a tap skips to the end', (t) async {
    await t.pumpWidget(_app('en'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.byKey(const Key('splash')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 500)); // only the fade-out is left
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
  });

  testWidgets('reduce motion: still plays and finishes (fade only)', (t) async {
    await t.pumpWidget(_app('hi', calm: true));
    await t.pump(const Duration(milliseconds: 1500));
    expect(find.text('नमस्ते!'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 2000));
    await t.pump();
    expect(find.byKey(const Key('splash')), findsNothing);
  });

  testWidgets('the title has a Material ancestor (no yellow debug underline)', (t) async {
    await t.pumpWidget(MaterialApp(home: SplashGate(image: _png, lang: 'en', child: const SizedBox())));
    await t.pump(const Duration(milliseconds: 1500));
    final title = find.byKey(const Key('splash-title'));
    expect(find.ancestor(of: title, matching: find.byType(Material)), findsWidgets);
    final style = DefaultTextStyle.of(t.element(title)).style;
    expect(style.decoration, isNot(TextDecoration.underline));
    await t.pump(const Duration(seconds: 3));
  });
}
