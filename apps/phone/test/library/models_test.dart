import 'package:chikuu_phone/library/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('manifest parses', () {
    final m = Manifest.fromJson(readJson('manifest.json'));
    expect(m.format, 1);
    expect(m.readable, isTrue);
    expect(m.languages, containsAll(['en', 'te', 'hi']));
    expect(m.imageUrls['graphic'], 'images/graphic/{id}.webp');
    expect(m.topics.length, greaterThan(100));
    final chhath = m.topics.firstWhere((t) => t.id == 'festival-chhath');
    expect(chhath.tradition, ['hindu']);
    expect(chhath.region, ['north']);
    expect(chhath.pack.sha256.length, 64);
  });

  test('core pack parses: words, categories, lines, both friends', () {
    final m = Manifest.fromJson(readJson('manifest.json'));
    final c = CorePack.fromJson(readJson(m.core.url));
    expect(c.words.any((w) => w.id == 'mango'), isTrue);
    expect(c.categories.first['id'], isNotNull);
    expect(c.lines['te']!.any((l) => l.tags.contains('greeting') && l.role == 'surya'), isTrue);
    expect(c.characters.friends.map((f) => f.id), ['surya', 'vennela']);
    final greet = c.lines['te']!.firstWhere((l) => l.id == 'te.greet.surya').text;
    expect(greet, contains('{surya}'));
    expect(c.characters.render(greet, 'te'), contains('సూర్య'));
  });

  test('topic pack parses: tags, images, blocks, entries', () {
    final m = Manifest.fromJson(trimmedManifest());
    final ref = m.topics.firstWhere((t) => t.id == 'festival-chhath').pack;
    final p = TopicPack.fromJson(readJson(ref.url));
    expect(p.tags.id, 'festival-chhath');
    expect(p.goal, isNotEmpty);
    expect(p.images['chhath-arghya']!.folder, 'graphic');
    expect(p.images['chhath-arghya']!.shows, isNotEmpty);
    expect(p.blocks.first.type, 'lesson');
    expect(p.blocks.expand((b) => b.entries).where((e) => e.textFor('te').isNotEmpty), isNotEmpty);
  });
}
