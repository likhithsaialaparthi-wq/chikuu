import 'dart:io';

import 'package:chikuu_phone/parent/friends_3d_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every bundled friend page exists and is offline; three.js pages carry their import map', () {
    for (final e in kFriend3dPages.entries) {
      final f = File(e.value);
      expect(f.existsSync(), isTrue, reason: e.value);
      final html = f.readAsStringSync();
      // Surya's page is drawn from his pose pictures (no three.js); 3D pages need three.js bundled inline
      if (html.contains("from 'three'")) {
        expect(html, contains('<script type="importmap">'), reason: e.key);
        expect(html, contains('"three": "data:text/javascript;base64,'), reason: e.key);
      }
      expect(html, contains('window.chikuuMood'), reason: '${e.key}: the apps drive the friend through the page API');
      expect(html.contains('cdn.jsdelivr.net'), isFalse, reason: '${e.key} must not need the network');
      expect(html.contains('fonts.googleapis.com'), isFalse, reason: e.key);
    }
  });

  test('the pubspec bundles the 3D pages', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('- assets/friends3d/'));
  });
}
