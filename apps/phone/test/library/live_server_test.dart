// Against a running server (skipped unless CHIKUU_LIBRARY_URL is set):
//   python studio/library_build.py
//   cd server && PORT=8799 node server.mjs
//   CHIKUU_LIBRARY_URL=http://127.0.0.1:8799/library/ flutter test test/library/live_server_test.dart
import 'dart:io';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:chikuu_phone/app/content.dart';
import 'package:chikuu_phone/library/library_db.dart';
import 'package:chikuu_phone/library/library_store.dart';
import 'package:chikuu_phone/library/library_sync.dart';
import 'package:chikuu_phone/library/parent_filter.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'fixtures.dart';

void main() {
  final url = Platform.environment['CHIKUU_LIBRARY_URL'];
  final skip = url == null ? 'set CHIKUU_LIBRARY_URL to run against a live server' : null;

  test('loads every topic from the live server, then works offline', () async {
    final db = LibraryDb(NativeDatabase.memory());
    addTearDown(db.close);
    final client = http.Client();
    addTearDown(client.close);

    expect(await LibrarySync(db, client, url!).sync(), SyncResult.updated);
    final store = LibraryStore(db, () async => FakeLibrary().coreBody);
    final topics = await store.topics();
    expect(topics.length, greaterThanOrEqualTo(100));
    final content = await Content.load(store);
    expect(store.usingBundledCore, isFalse);
    expect(content.registry.friends.map((f) => f.id), ['surya', 'vennela']);
    final pack = await store.topicPack('festival-chhath');
    expect(pack!.blocks, isNotEmpty);

    // Second run: 304 or same library, no pack downloads.
    expect(await LibrarySync(db, client, url).sync(), SyncResult.upToDate);

    // Filter on real data.
    final hinduNorth = const ParentFilter(ageMin: 4, ageMax: 5, traditions: {'hindu'}, regions: {'north'}).apply(topics, 'te', 11);
    final plain = const ParentFilter(ageMin: 4, ageMax: 5).apply(topics, 'te', 11);
    expect(hinduNorth.map((t) => t.id), contains('festival-chhath'));
    expect(plain.map((t) => t.id), isNot(contains('festival-chhath')));
    expect(hinduNorth.length, greaterThan(plain.length));
    // ignore: avoid_print
    print('live: ${topics.length} topics; te age 4-5: ${plain.length} plain, ${hinduNorth.length} with hindu+north');

    // Server off (nothing listens on port 9): offline, stored data still there.
    expect(await LibrarySync(db, client, 'http://127.0.0.1:9/library/').sync(), SyncResult.offline);
    expect((await store.topics()).length, topics.length);
    final again = await Content.load(store);
    expect(again.render(again.line(LineKind.greeting, 'hi').text, 'hi'), contains('सूर्या'));
  }, skip: skip);
}
