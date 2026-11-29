// Read side of the library: the core pack (DB, else the bundled copy), the
// topic list (filter columns only) and topic packs parsed on demand.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';

import 'library_db.dart';
import 'models.dart';

class LibraryStore {
  final LibraryDb? db;

  /// Loads the bundled core pack (`assets/library/core.json`).
  final Future<String> Function() bundledCore;

  /// Loads the bundled `characters.json`, used when the core pack has no registry.
  final Future<String> Function()? bundledCharacters;

  LibraryStore(this.db, this.bundledCore, {this.bundledCharacters});

  final Map<String, TopicPack> _packs = {};

  /// True when the core came from the bundled file (no successful sync yet).
  bool usingBundledCore = false;

  Future<CorePack> core() async {
    String? body;
    try {
      body = await db?.packBody('core');
    } catch (_) {}
    usingBundledCore = body == null;
    body ??= await bundledCore();
    var pack = CorePack.fromJson((jsonDecode(body) as Map).cast());
    if (pack.characters.isEmpty && bundledCharacters != null) {
      pack = CorePack(pack.words, pack.categories, pack.lines, FriendRegistry.fromJson(jsonDecode(await bundledCharacters!())));
    }
    return pack;
  }

  Future<List<TopicTags>> topics() async {
    try {
      return await db?.topics() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<String>> languages() async {
    final s = await db?.meta('languages');
    return s == null ? const [] : strList(jsonDecode(s));
  }

  Future<Map<String, String>> imageUrls() async {
    final s = await db?.meta('images');
    return s == null ? const {} : strMap(jsonDecode(s));
  }

  Future<DateTime?> fetchedAt() async {
    final s = await db?.meta('fetchedAt');
    return s == null ? null : DateTime.tryParse(s);
  }

  Future<TopicPack?> topicPack(String id) async {
    final hit = _packs[id];
    if (hit != null) return hit;
    final body = await db?.packBody(id);
    if (body == null) return null;
    final p = TopicPack.fromJson((jsonDecode(body) as Map).cast());
    _packs[id] = p;
    return p;
  }

  /// After a sync swapped packs.
  void clearCache() => _packs.clear();
}
