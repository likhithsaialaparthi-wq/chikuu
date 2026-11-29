// Library pictures (spec section 9): a file in the documents folder, else a
// lazy download, else a placeholder. A 404 is normal while art is being made:
// it is remembered for a day and never shown as an error.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app/theme.dart';
import 'library_db.dart';
import 'models.dart';
import 'stand_ins.dart';

class LibraryImages {
  final LibraryDb? db;
  final http.Client client;
  final Uri? base;
  final Future<Directory> Function() docs;
  LibraryImages({this.db, http.Client? client, String? baseUrl, Future<Directory> Function()? docs})
      : client = client ?? http.Client(),
        base = baseUrl == null || baseUrl.isEmpty ? null : Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'),
        docs = docs ?? getApplicationDocumentsDirectory;

  /// Set once in main(); null means placeholders only (tests, no library).
  static LibraryImages? instance;

  static const retryAfter = Duration(days: 1);

  /// Relative library path of a pack image (LIBRARY-API section 4).
  static String packImagePath(ImageRef ref, Map<String, String> urls) => _path(ref.folder, ref.id, urls);

  /// The real photo when the preferred file is the drawing and a photo is also wanted.
  /// Used while the drawing does not exist yet.
  static String? packImageFallback(ImageRef ref, Map<String, String> urls) =>
      ref.folder == 'graphic' && ref.real ? _path('real', ref.id, urls) : null;

  static String _path(String folder, String id, Map<String, String> urls) =>
      (urls[folder] ?? 'images/$folder/{id}.webp').replaceAll('{id}', id);

  /// The local file for [rel] (e.g. `images/graphic/x.webp`), downloading it
  /// when needed. Null = show the placeholder.
  Future<File?> file(String rel) async {
    try {
      final f = File('${(await docs()).path}/library/$rel');
      if (await f.exists()) return f;
      final b = base;
      if (b == null) return null;
      final st = await db?.imageState(rel);
      if (st != null && st.status == 1 && DateTime.now().millisecondsSinceEpoch - st.checkedAt < retryAfter.inMilliseconds) return null;
      final res = await client.get(b.resolve(rel)).timeout(const Duration(seconds: 10));
      final type = res.headers['content-type'] ?? '';
      if (res.statusCode != 200 || res.bodyBytes.isEmpty || !type.startsWith('image/')) {
        if (res.statusCode == 404) await db?.setImageState(rel, _kind(rel), 1, null);
        return null;
      }
      await f.parent.create(recursive: true);
      // Write then rename, so a cut-off write never leaves a half file behind.
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(res.bodyBytes, flush: true);
      await tmp.rename(f.path);
      await db?.setImageState(rel, _kind(rel), 0, f.path);
      return f;
    } catch (_) {
      return null; // offline or anything else: placeholder
    }
  }

  static String _kind(String rel) => rel.contains('/real/') ? 'real' : 'graphic';
}

/// Shows a library picture, or [placeholder] while it is missing.
class LibraryImage extends StatefulWidget {
  /// Relative library path; null = placeholder only.
  final String? path;

  /// Tried when [path] has no file (e.g. the real photo while the drawing is not made yet).
  final String? fallbackPath;
  final Widget placeholder;
  final double? size;
  const LibraryImage({super.key, required this.path, required this.placeholder, this.size, this.fallbackPath});

  @override
  State<LibraryImage> createState() => _LibraryImageState();
}

class _LibraryImageState extends State<LibraryImage> {
  Future<File?>? _file;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LibraryImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.fallbackPath != widget.fallbackPath) _load();
  }

  StandIn? _standIn;

  void _load() {
    final p = widget.path;
    final src = LibraryImages.instance;
    final fb = widget.fallbackPath;
    // Not drawn or photographed yet: the nearest stand-in (a near photo, or a letter, number, clock, colour, emoji).
    _standIn = StandIns.instance?.forPath(p);
    final near = _standIn?.photo == null ? null : 'images/real/${_standIn!.photo}.webp';
    _file = p == null || src == null ? null : _firstFile(src, [p, fb, near]);
  }

  static Future<File?> _firstFile(LibraryImages src, List<String?> paths) async {
    for (final p in paths) {
      if (p == null) continue;
      final f = await src.file(p);
      if (f != null) return f;
    }
    return null;
  }

  Widget _missing() {
    final s = _standIn;
    return s == null || s.photo != null ? widget.placeholder : StandInPicture(s, size: widget.size);
  }

  Widget _photo(File file) {
    final n = (_standIn?.photo != null && file.path.endsWith('/${_standIn!.photo}.webp') ? _standIn!.count : null) ?? 1;
    final one = Image.file(file,
        width: n == 1 ? widget.size : null,
        height: n == 1 ? widget.size : null,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => widget.placeholder);
    if (n == 1) return one;
    // a counting picture with only one photo: that photo n times
    return LayoutBuilder(builder: (context, box) {
      final side = widget.size ?? (box.hasBoundedWidth ? box.maxWidth : 140.0);
      final perRow = n <= 5 ? n : 5;
      final cell = side / perRow - 4;
      return Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
        for (var i = 0; i < n; i++)
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(file, width: cell, height: cell, fit: BoxFit.cover),
          ),
      ]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    if (f == null) return _missing();
    return FutureBuilder<File?>(
      future: f,
      builder: (context, snap) {
        final file = snap.data;
        if (file == null) return snap.connectionState == ConnectionState.done ? _missing() : widget.placeholder;
        return _photo(file);
      },
    );
  }
}

/// Placeholder for a scene or story picture: a soft tile with the art brief
/// shortened to one line (so parents and devs see what is missing) and the entry text.
class ScenePlaceholder extends StatelessWidget {
  final String shows;
  final String text;
  final double height;
  const ScenePlaceholder({super.key, required this.shows, this.text = '', this.height = 140});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.pAmberSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: C.pLine),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.image_outlined, color: C.pAmber, size: 28),
        const SizedBox(height: 6),
        Text(shows, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: bodyStyle(size: 12, color: C.pMute)),
        if (text.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: bodyStyle(size: 14)),
        ],
      ]),
    );
  }
}
