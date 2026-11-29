// One-language topics (`lang`), manifest `areas`, and the v1 -> v2 database upgrade.
import 'package:chikuu_phone/library/library_db.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/library_sync.dart';
import 'package:chikuu_phone/library/models.dart';
import 'package:chikuu_phone/library/parent_filter.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

TopicTags t(String id, {List<String> langs = const ['en', 'te', 'hi'], String? lang}) =>
    TopicTags(id: id, title: {'en': id}, agesMin: 3, agesMax: 8, languages: langs, lang: lang);

void main() {
  test('manifest reads areas and a topic lang', () {
    final m = Manifest.fromJson({
      'format': 1,
      'minApp': 1,
      'core': {'url': 'packs/core-x.json', 'sha256': 'x', 'size': 1},
      'areas': [
        {'id': 'numbers', 'name': 'Numbers & Maths'},
        {'id': 'stories', 'name': 'Stories'},
      ],
      'topics': [
        {'id': 'rhymes-english', 'title': {'en': 'English rhymes'}, 'ages': [3, 6], 'lang': 'en', 'languages': ['en']},
        {'id': 'shapes', 'title': {'en': 'Shapes'}, 'ages': [3, 6], 'languages': ['en', 'te', 'hi']},
      ],
    });
    expect(m.areas.map((a) => a.name), ['Numbers & Maths', 'Stories']);
    expect(m.topics[0].lang, 'en');
    expect(m.topics[0].playLang('te'), 'en');
    expect(m.topics[1].lang, isNull);
    expect(m.topics[1].playLang('te'), 'te');
  });

  test('a lang topic is offered when its language is the session language or switched on', () {
    final english = t('rhymes-english', langs: ['en'], lang: 'en');
    final telugu = t('stories-panchatantra', langs: ['te'], lang: 'te');
    expect(const ParentFilter().matches(english, 'te'), isFalse);
    expect(const ParentFilter(langs: {'en'}).matches(english, 'te'), isTrue);
    expect(const ParentFilter().matches(telugu, 'te'), isTrue);
    expect(const ParentFilter().matches(telugu, 'hi'), isFalse);
    expect(const ParentFilter(langs: {'te'}).matches(telugu, 'hi'), isTrue);
    // A normal topic is unchanged by extra languages.
    expect(const ParentFilter(langs: {'kn'}).matches(t('shapes'), 'kn'), isFalse);
    expect(ParentFilter.decode(const ParentFilter(langs: {'en'}).encode()).langs, {'en'});
  });

  test('sync stores topic lang and areas', () async {
    final db = LibraryDb(NativeDatabase.memory());
    addTearDown(db.close);
    final lib = FakeLibrary();
    final m = trimmedManifest()
      ..['areas'] = [
        {'id': 'literacy', 'name': 'Letters & Reading'}
      ];
    (m['topics'] as List).cast<Map>().firstWhere((x) => x['id'] == 'action-words')['lang'] = 'en';
    lib.setManifest(m);
    expect(await LibrarySync(db, lib.client, 'http://laptop.test/library').sync(), SyncResult.updated);
    final store = LibraryStore(db, () async => lib.coreBody);
    final topics = await store.topics();
    expect(topics.firstWhere((x) => x.id == 'action-words').lang, 'en');
    expect(topics.firstWhere((x) => x.id == 'festival-chhath').lang, isNull);
    expect((await store.areas()).single.name, 'Letters & Reading');
  });

  test('a v1 database upgrades: lang column added, next sync rewrites topics', () async {
    const v1Topics = 'CREATE TABLE topics (id TEXT PRIMARY KEY NOT NULL, title_json TEXT NOT NULL, ages_min INTEGER NOT NULL, '
        'ages_max INTEGER NOT NULL, area TEXT NOT NULL, day TEXT NOT NULL, months_json TEXT NOT NULL, tradition_json TEXT NOT NULL, '
        'region_json TEXT NOT NULL, languages_json TEXT NOT NULL, entries INTEGER NOT NULL, updated TEXT NOT NULL, '
        'sha256 TEXT NOT NULL, size INTEGER NOT NULL, url TEXT NOT NULL)';
    final db = LibraryDb(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE library_meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)');
      raw.execute('CREATE TABLE packs (id TEXT PRIMARY KEY NOT NULL, sha256 TEXT NOT NULL, size INTEGER NOT NULL, url TEXT NOT NULL, body TEXT NOT NULL)');
      raw.execute(v1Topics);
      raw.execute('CREATE TABLE characters (id TEXT PRIMARY KEY NOT NULL, gender TEXT NOT NULL, names_json TEXT NOT NULL, '
          'art_json TEXT NOT NULL, personality TEXT NOT NULL, role TEXT NOT NULL)');
      raw.execute('CREATE TABLE image_cache (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, path TEXT, status INTEGER NOT NULL, '
          'checked_at INTEGER NOT NULL)');
      raw.execute("INSERT INTO library_meta VALUES ('library', 'old'), ('etag', '\"old\"')");
      raw.execute("INSERT INTO topics VALUES ('x', '{}', 3, 8, 'a', 'mon', '[]', '[]', '[]', '[\"te\"]', 1, '', 's', 1, 'u')");
      raw.userVersion = 1;
    }));
    addTearDown(db.close);
    final topics = await db.topics(); // opening runs the upgrade
    expect(topics.single.lang, isNull);
    expect(await db.meta('library'), isNull); // forces a full sync next time
    expect(await db.meta('etag'), isNull);
  });
}
