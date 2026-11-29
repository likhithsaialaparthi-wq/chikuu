import 'dart:convert';
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/library/library_image.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late Content content;
  setUpAll(() async {
    final lib = FakeLibrary();
    content = await Content.load(LibraryStore(null, () async => lib.coreBody));
  });

  test('words, categories and both friends come from the core pack', () {
    expect(content.word('mango'), isNotNull);
    expect(content.categories, isNotEmpty);
    expect(content.registry.friends.map((f) => f.id), ['surya', 'vennela']);
  });

  test('greeting is the lead friend\'s library line, name from the registry', () {
    final g = content.line(LineKind.greeting, 'te');
    expect(g.actor, 'surya');
    expect(g.text, contains('{surya}'));
    expect(content.render(g.text, 'te'), contains('సూర్య'));
    expect(content.render(g.text, 'te'), isNot(contains('{')));
  });

  test('library prompt uses {w}; retired roles fall back to no actor', () {
    final p = content.line(LineKind.prompt, 'te');
    expect(p.text, contains('{w}'));
    expect(p.actor, isNull); // role tammudu is not in the registry
  });

  test('English has no library lines: built-in table with the lead\'s name', () {
    final g = content.line(LineKind.greeting, 'en');
    expect(content.render(g.text, 'en'), 'Hello my friend! I am Surya. Shall we play?');
  });

  test('a renamed lead changes the greeting with no code change', () async {
    final lib = FakeLibrary();
    final body = lib.coreBody.replaceAll('"en": "Surya"', '"en": "Sunny"').replaceAll('"en":"Surya"', '"en":"Sunny"');
    final c = await Content.load(LibraryStore(null, () async => body));
    expect(c.render(c.line(LineKind.greeting, 'en').text, 'en'), contains('Sunny'));
  });

  testWidgets('LibraryImage shows the placeholder when the file is missing', (t) async {
    final dir = Directory.systemTemp.createTempSync('chikuu_img');
    addTearDown(() => dir.deleteSync(recursive: true));
    LibraryImages.instance = LibraryImages(docs: () async => dir); // no server: never downloads
    addTearDown(() => LibraryImages.instance = null);
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: LibraryImage(path: 'images/graphic/chhath-arghya.webp', placeholder: ScenePlaceholder(shows: 'river at sunset', text: 'Hello')),
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
    expect(find.text('river at sunset'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  test('a drawing that also wants a real photo falls back to the photo path', () {
    const both = ImageRef('apple', graphic: true, real: true);
    const drawnOnly = ImageRef('letter-a', graphic: true);
    const photoOnly = ImageRef('ghat', graphic: false, real: true);
    final urls = {'graphic': 'images/graphic/{id}.webp', 'real': 'images/real/{id}.webp'};
    expect(LibraryImages.packImagePath(both, urls), 'images/graphic/apple.webp');
    expect(LibraryImages.packImageFallback(both, urls), 'images/real/apple.webp');
    expect(LibraryImages.packImageFallback(drawnOnly, urls), isNull);
    expect(LibraryImages.packImagePath(photoOnly, urls), 'images/real/ghat.webp');
    expect(LibraryImages.packImageFallback(photoOnly, urls), isNull);
  });

  test("greeting prefers the lead friend's own line over other lines of the same role", () async {
    final core = (jsonDecode(FakeLibrary().coreBody) as Map)
      ..['lines'] = {
        'hi': {
          'lang': 'hi',
          'lines': [
            {'id': 'hi.greet.tammudu', 'lang': 'hi', 'role': 'surya', 'tags': ['greeting'], 'text': 'Hello friend!'},
            {'id': 'hi.greet.surya', 'lang': 'hi', 'role': 'surya', 'tags': ['greeting'], 'text': 'Hi! I am {surya}!'},
          ]
        }
      };
    final c = await Content.load(LibraryStore(null, () async => jsonEncode(core)));
    expect(c.render(c.line(LineKind.greeting, 'hi').text, 'hi'), 'Hi! I am सूर्या!');
  });
}
