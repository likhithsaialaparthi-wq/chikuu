// The phone's local copy of the content library (APP-LIBRARY-SPEC section 3).
// drift with plain SQL tables (no code generation): transactions and
// migrations come from drift; the schema is small enough to write by hand.
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'models.dart';

class LibraryDb extends GeneratedDatabase {
  LibraryDb(super.executor);

  /// The app's database file in the documents folder.
  factory LibraryDb.open() => LibraryDb(driftDatabase(name: 'chikuu_library'));

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          for (final s in _schema) {
            await customStatement(s);
          }
        },
        onUpgrade: (m, from, to) async {
          // v2: one-language topics (`lang`). Force the next sync to rewrite topics.
          if (from < 2) {
            await customStatement('ALTER TABLE topics ADD COLUMN lang TEXT');
            await customStatement("DELETE FROM library_meta WHERE key IN ('library', 'etag')");
          }
        },
      );

  static const _schema = [
    'CREATE TABLE library_meta (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
    'CREATE TABLE packs (id TEXT PRIMARY KEY NOT NULL, sha256 TEXT NOT NULL, size INTEGER NOT NULL, url TEXT NOT NULL, body TEXT NOT NULL)',
    'CREATE TABLE topics (id TEXT PRIMARY KEY NOT NULL, title_json TEXT NOT NULL, ages_min INTEGER NOT NULL, ages_max INTEGER NOT NULL, '
        'area TEXT NOT NULL, day TEXT NOT NULL, months_json TEXT NOT NULL, tradition_json TEXT NOT NULL, region_json TEXT NOT NULL, '
        'languages_json TEXT NOT NULL, entries INTEGER NOT NULL, updated TEXT NOT NULL, sha256 TEXT NOT NULL, size INTEGER NOT NULL, url TEXT NOT NULL, '
        'lang TEXT)',
    'CREATE TABLE characters (id TEXT PRIMARY KEY NOT NULL, gender TEXT NOT NULL, names_json TEXT NOT NULL, art_json TEXT NOT NULL, '
        'personality TEXT NOT NULL, role TEXT NOT NULL)',
    'CREATE TABLE image_cache (id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, path TEXT, status INTEGER NOT NULL, checked_at INTEGER NOT NULL)',
  ];

  // ---- reads ----------------------------------------------------------------

  Future<String?> meta(String key) async {
    final r = await customSelect('SELECT value FROM library_meta WHERE key = ?', variables: [Variable.withString(key)]).getSingleOrNull();
    return r?.read<String>('value');
  }

  /// id -> sha256 of every stored pack.
  Future<Map<String, String>> packHashes() async {
    final rows = await customSelect('SELECT id, sha256 FROM packs').get();
    return {for (final r in rows) r.read<String>('id'): r.read<String>('sha256')};
  }

  Future<String?> packBody(String id) async {
    final r = await customSelect('SELECT body FROM packs WHERE id = ?', variables: [Variable.withString(id)]).getSingleOrNull();
    return r?.read<String>('body');
  }

  Future<List<TopicTags>> topics() async {
    final rows = await customSelect('SELECT * FROM topics ORDER BY id').get();
    return [
      for (final r in rows)
        TopicTags(
          id: r.read('id'),
          title: strMap(_dec(r.read<String>('title_json'))),
          agesMin: r.read('ages_min'),
          agesMax: r.read('ages_max'),
          area: r.read('area'),
          day: r.read('day'),
          months: strList(_dec(r.read<String>('months_json'))),
          tradition: strList(_dec(r.read<String>('tradition_json'))),
          region: strList(_dec(r.read<String>('region_json'))),
          languages: strList(_dec(r.read<String>('languages_json'))),
          entries: r.read('entries'),
          updated: r.read('updated'),
          pack: LibPackRef(r.read('url'), r.read('sha256'), r.read('size')),
          lang: r.readNullable<String>('lang'),
        )
    ];
  }

  /// status 0 ok (path set), 1 missing; null = never checked.
  Future<({int status, String? path, int checkedAt})?> imageState(String id) async {
    final r = await customSelect('SELECT status, path, checked_at FROM image_cache WHERE id = ?', variables: [Variable.withString(id)])
        .getSingleOrNull();
    if (r == null) return null;
    return (status: r.read<int>('status'), path: r.readNullable<String>('path'), checkedAt: r.read<int>('checked_at'));
  }

  /// Forget remembered 404s so missing pictures are asked for again (new art may exist).
  Future<void> forgetMissingImages() => customStatement('DELETE FROM image_cache WHERE status = 1');

  Future<void> setImageState(String id, String kind, int status, String? path) => customStatement(
      'INSERT OR REPLACE INTO image_cache (id, kind, path, status, checked_at) VALUES (?, ?, ?, ?, ?)',
      [id, kind, path, status, DateTime.now().millisecondsSinceEpoch]);
}

Object? _dec(String s) {
  try {
    return jsonDecode(s);
  } catch (_) {
    return null;
  }
}
