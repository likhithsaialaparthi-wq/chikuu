import 'dart:convert';

import 'package:chikuu_phone/library/library_db.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/library_sync.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late LibraryDb db;
  late FakeLibrary lib;
  LibrarySync sync() => LibrarySync(db, lib.client, 'http://laptop.test/library');

  setUp(() {
    db = LibraryDb(NativeDatabase.memory());
    lib = FakeLibrary();
  });
  tearDown(() => db.close());

  Future<int> topicCount() async => (await db.topics()).length;

  Map<String, Object?> changed(String library) => trimmedManifest()..['library'] = library;

  test('first sync stores core, topics and characters', () async {
    expect(await sync().sync(), SyncResult.updated);
    expect(await topicCount(), 2);
    expect((await db.packHashes()).keys, containsAll(['core', 'festival-chhath', 'action-words']));
    final chars = await db.customSelect('SELECT id FROM characters ORDER BY id').get();
    expect(chars.map((r) => r.read<String>('id')), ['surya', 'vennela']);
    expect(await db.meta('fetchedAt'), isNotNull);
    final store = LibraryStore(db, () async => '{}');
    expect((await store.topicPack('festival-chhath'))!.blocks, isNotEmpty);
    expect(store.usingBundledCore, isFalse);
  });

  test('second sync with nothing changed downloads no packs', () async {
    await sync().sync();
    lib.requests.clear();
    expect(await sync().sync(), SyncResult.upToDate);
    expect(lib.packDownloads, 0);
  });

  test('one changed pack downloads only that pack', () async {
    await sync().sync();
    final m = changed('ffffffffffffffff');
    final t = (m['topics'] as List).cast<Map>().firstWhere((x) => x['id'] == 'action-words');
    final body = (jsonDecode(utf8.decode(lib.files[t['url']]!)) as Map)..['goal'] = 'changed goal';
    final bytes = utf8.encode(jsonEncode(body));
    final h = sha256.convert(bytes).toString();
    t['url'] = 'packs/action-words-${h.substring(0, 12)}.json';
    t['sha256'] = h;
    t['size'] = bytes.length;
    lib.files[t['url'] as String] = bytes;
    lib.setManifest(m);
    lib.requests.clear();
    expect(await sync().sync(), SyncResult.updated);
    expect(lib.requests.where((r) => r.startsWith('packs/')), [t['url']]);
    expect(await db.packBody('action-words'), contains('changed goal'));
  });

  test('bad sha256 keeps old data', () async {
    await sync().sync();
    final before = await db.packHashes();
    final m = changed('eeeeeeeeeeeeeeee');
    (m['topics'] as List).cast<Map>().firstWhere((x) => x['id'] == 'action-words')['sha256'] = 'a' * 64;
    lib.setManifest(m);
    expect(await sync().sync(), SyncResult.failed);
    expect(await db.packHashes(), before);
  });

  test('network error mid-way keeps old data', () async {
    final urls = (trimmedManifest()['topics'] as List).cast<Map>().map((t) => t['url'] as String).toList();
    lib.failOn = urls.last;
    expect(await sync().sync(), SyncResult.offline);
    expect(await db.packHashes(), isEmpty);
    expect(await topicCount(), 0);
  });

  test('topic removed from the manifest is deleted', () async {
    await sync().sync();
    final m = changed('dddddddddddddddd');
    (m['topics'] as List).removeWhere((t) => (t as Map)['id'] == 'action-words');
    lib.setManifest(m);
    expect(await sync().sync(), SyncResult.updated);
    expect((await db.packHashes()).keys, isNot(contains('action-words')));
    expect(await topicCount(), 1);
  });

  test('minApp too high returns appTooOld and changes nothing', () async {
    await sync().sync();
    final before = await db.packHashes();
    lib.setManifest(changed('cccccccccccccccc')..['minApp'] = 99);
    expect(await sync().sync(), SyncResult.appTooOld);
    expect(await db.packHashes(), before);
  });

  test('server off on first run: offline, store falls back to the bundled core', () async {
    lib.down = true;
    expect(await sync().sync(), SyncResult.offline);
    final store = LibraryStore(db, () async => lib.coreBody);
    final core = await store.core();
    expect(store.usingBundledCore, isTrue);
    expect(core.words, isNotEmpty);
    expect(core.characters.friends.length, 2);
    expect(await store.topics(), isEmpty);
  });
}
