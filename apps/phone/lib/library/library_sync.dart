// Brings the phone's library up to date (LIBRARY-API.md section 5).
// Download the manifest, fetch only changed packs, check sha256 and size,
// then swap everything in one SQLite transaction. Any failure keeps the old
// data. Never throws to the UI.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'library_db.dart';
import 'models.dart';

enum SyncResult { upToDate, updated, offline, appTooOld, failed }

class LibrarySync {
  final LibraryDb db;
  final http.Client client;

  /// Library root, e.g. `http://192.168.1.35:8787/library/`.
  final Uri base;
  final Duration timeout;

  LibrarySync(this.db, this.client, String baseUrl, {this.timeout = const Duration(seconds: 15)})
      : base = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/');

  /// Last error text, for the parent screen and logs.
  String? lastError;

  Future<SyncResult> sync() async {
    lastError = null;
    try {
      await db.forgetMissingImages(); // each launch / "Update now" retries missing pictures
    } catch (_) {}
    try {
      return await _sync();
    } on SocketException catch (e) {
      lastError = '$e';
      return SyncResult.offline;
    } on TimeoutException catch (e) {
      lastError = '$e';
      return SyncResult.offline;
    } on http.ClientException catch (e) {
      lastError = '$e';
      return SyncResult.offline;
    } catch (e) {
      lastError = '$e';
      return SyncResult.failed;
    }
  }

  Future<SyncResult> _sync() async {
    final etag = await db.meta('etag');
    final res = await client
        .get(base.resolve('manifest.json'), headers: {'If-None-Match': ?etag})
        .timeout(timeout);
    if (res.statusCode == 304) return SyncResult.upToDate;
    if (res.statusCode != 200) throw HttpException('manifest: HTTP ${res.statusCode}');
    final raw = (jsonDecode(utf8.decode(res.bodyBytes)) as Map).cast<String, Object?>();
    // Version check on the raw map first: a newer format may change other shapes.
    int v(String k) => raw[k] is num ? (raw[k] as num).toInt() : 1;
    if (v('format') > kLibraryReader || v('minApp') > kLibraryReader) return SyncResult.appTooOld;
    final manifest = Manifest.fromJson(raw);

    final stored = await db.packHashes();
    final wanted = <String, LibPackRef>{'core': manifest.core, for (final t in manifest.topics) t.id: t.pack};
    final sameLibrary = manifest.library.isNotEmpty && manifest.library == await db.meta('library');
    final allPresent = wanted.entries.every((e) => stored[e.key] == e.value.sha256);
    final newEtag = res.headers['etag'];
    if (sameLibrary && allPresent) {
      if (newEtag != null) await db.customStatement('INSERT OR REPLACE INTO library_meta VALUES (?, ?)', ['etag', newEtag]);
      return SyncResult.upToDate;
    }

    // Download every changed pack first; nothing is written until all are good.
    final fresh = <String, String>{};
    for (final e in wanted.entries) {
      if (stored[e.key] == e.value.sha256) continue;
      fresh[e.key] = await _fetchPack(e.value, isCore: e.key == 'core');
    }
    final core = fresh['core'] ?? await db.packBody('core');
    final registry = core == null ? null : (jsonDecode(core) as Map)['characters'];

    await db.transaction(() async {
      for (final e in fresh.entries) {
        final ref = wanted[e.key]!;
        await db.customStatement(
            'INSERT OR REPLACE INTO packs (id, sha256, size, url, body) VALUES (?, ?, ?, ?, ?)', [e.key, ref.sha256, ref.size, ref.url, e.value]);
      }
      // Packs for topics no longer listed are deleted.
      for (final id in stored.keys) {
        if (!wanted.containsKey(id)) await db.customStatement('DELETE FROM packs WHERE id = ?', [id]);
      }
      await db.customStatement('DELETE FROM topics');
      for (final t in manifest.topics) {
        await db.customStatement(
          'INSERT INTO topics (id, title_json, ages_min, ages_max, area, day, months_json, tradition_json, region_json, '
          'languages_json, entries, updated, sha256, size, url, lang) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            t.id, jsonEncode(t.title), t.agesMin, t.agesMax, t.area, t.day, jsonEncode(t.months), jsonEncode(t.tradition),
            jsonEncode(t.region), jsonEncode(t.languages), t.entries, t.updated, t.pack.sha256, t.pack.size, t.pack.url, t.lang,
          ],
        );
      }
      if (registry is Map && registry['friends'] is List) {
        await db.customStatement('DELETE FROM characters');
        for (final f in registry['friends'] as List) {
          if (f is! Map || f['id'] is! String) continue;
          await db.customStatement('INSERT OR REPLACE INTO characters VALUES (?, ?, ?, ?, ?, ?)', [
            f['id'], f['gender'] ?? '', jsonEncode(f['names'] ?? {}), jsonEncode(f['art'] ?? {}), f['personality'] ?? '', f['role'] ?? '',
          ]);
        }
      }
      final meta = {
        'library': manifest.library,
        'format': '${manifest.format}',
        'minApp': '${manifest.minApp}',
        'languages': jsonEncode(manifest.languages),
        'images': jsonEncode(manifest.imageUrls),
        'areas': jsonEncode([for (final a in manifest.areas) a.toJson()]),
        'etag': ?newEtag,
        'fetchedAt': DateTime.now().toIso8601String(),
      };
      for (final m in meta.entries) {
        await db.customStatement('INSERT OR REPLACE INTO library_meta VALUES (?, ?)', [m.key, m.value]);
      }
    });
    return SyncResult.updated;
  }

  Future<String> _fetchPack(LibPackRef ref, {required bool isCore}) async {
    final res = await client.get(base.resolve(ref.url)).timeout(timeout);
    if (res.statusCode != 200) throw HttpException('${ref.url}: HTTP ${res.statusCode}');
    final bytes = res.bodyBytes;
    if (bytes.length != ref.size) throw FormatException('${ref.url}: size ${bytes.length} != ${ref.size}');
    final h = sha256.convert(bytes).toString();
    if (h != ref.sha256) throw FormatException('${ref.url}: sha256 mismatch');
    final body = utf8.decode(bytes);
    // Must parse into the app's models before it is stored (step 6: a parse failure rolls back).
    final j = (jsonDecode(body) as Map).cast<String, Object?>();
    isCore ? CorePack.fromJson(j) : TopicPack.fromJson(j);
    return body;
  }
}
