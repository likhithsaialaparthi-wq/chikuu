// Real built library files (python studio/library_build.py), trimmed to a few topics.
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const fixtureDir = 'test/fixtures/library';

Map<String, Object?> readJson(String rel) => (jsonDecode(File('$fixtureDir/$rel').readAsStringSync()) as Map).cast();

/// The real manifest with only the topics whose packs are in the fixtures.
Map<String, Object?> trimmedManifest() {
  final m = readJson('manifest.json');
  final have = Directory('$fixtureDir/packs').listSync().map((f) => 'packs/${f.uri.pathSegments.last}').toSet();
  m['topics'] = [
    for (final t in m['topics'] as List)
      if (have.contains((t as Map)['url'])) t
  ];
  return m;
}

/// A fake library server. [files] maps a path under /library/ to bytes.
class FakeLibrary {
  final Map<String, List<int>> files = {};
  final List<String> requests = [];
  bool down = false;
  String? failOn; // a path that fails with a network error
  String? notModifiedEtag; // manifest answers 304 when If-None-Match equals this

  FakeLibrary() {
    setManifest(trimmedManifest());
    for (final f in Directory('$fixtureDir/packs').listSync().whereType<File>()) {
      files['packs/${f.uri.pathSegments.last}'] = f.readAsBytesSync();
    }
  }

  void setManifest(Map<String, Object?> m) => files['manifest.json'] = utf8.encode(jsonEncode(m));

  int get packDownloads => requests.where((r) => r.startsWith('packs/')).length;

  String get coreBody => utf8.decode(files.entries.firstWhere((e) => e.key.startsWith('packs/core-')).value);

  http.Client get client => MockClient((req) async {
        final rel = req.url.path.replaceFirst('/library/', '');
        requests.add(rel);
        if (down || rel == failOn) throw const SocketException('offline');
        if (rel == 'manifest.json' && notModifiedEtag != null && req.headers['If-None-Match'] == notModifiedEtag) {
          return http.Response('', 304);
        }
        final b = files[rel];
        if (b == null) return http.Response('', 404);
        return http.Response.bytes(b, 200, headers: {'etag': '"${b.length}-${Object.hashAll(b)}"'});
      });
}
