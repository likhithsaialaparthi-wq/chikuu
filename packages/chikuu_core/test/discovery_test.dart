// Discovery messages (UDP 47801): round trip, and everything else ignored.
import 'dart:convert';

import 'package:chikuu_core/chikuu_core.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _j(Object? o) => utf8.encode(jsonEncode(o));

void main() {
  test('find message round trip', () {
    expect(isFind(encodeFind()), isTrue);
    expect(jsonDecode(utf8.decode(encodeFind())), {'t': 'chikuu-find', 'v': 1});
  });

  test('tv announce round trip', () {
    const a = TvAnnounce(id: 'a1b2c3d4', name: 'Chikuu TV-c3d4', port: 51234);
    expect(parseTvAnnounce(encodeTvAnnounce(a)), a);
    expect(jsonDecode(utf8.decode(encodeTvAnnounce(a))),
        {'t': 'chikuu-tv', 'v': 1, 'id': 'a1b2c3d4', 'name': 'Chikuu TV-c3d4', 'port': 51234});
  });

  test('a find is not an announce and an announce is not a find', () {
    expect(parseTvAnnounce(encodeFind()), isNull);
    expect(isFind(encodeTvAnnounce(const TvAnnounce(id: 'x', name: 'n', port: 1))), isFalse);
  });

  test('junk is ignored', () {
    final junk = <List<int>>[
      [],
      utf8.encode('not json'),
      [0xff, 0xfe, 0x00],
      _j([1, 2]),
      _j('chikuu-find'),
      _j({'t': 'chikuu-find'}), // no version
      _j({'t': 'chikuu-find', 'v': 2}),
      _j({'t': 'chikuu-find', 'v': '1'}),
      _j({'t': 'other', 'v': 1}),
      utf8.encode('{"t":"chikuu-find","v":1,"pad":"${'x' * 3000}"}'), // too big
    ];
    for (final d in junk) {
      expect(isFind(d), isFalse, reason: utf8.decode(d, allowMalformed: true));
      expect(parseTvAnnounce(d), isNull);
    }
    final ok = {'t': 'chikuu-tv', 'v': 1, 'id': 'abc', 'name': 'TV', 'port': 47800};
    expect(parseTvAnnounce(_j(ok)), isNotNull);
    final bad = <Map<String, Object?>>[
      {...ok, 'v': 2},
      {...ok, 't': 'chikuu-find'},
      {...ok, 'id': ''},
      {...ok, 'id': 7},
      {...ok, 'name': null},
      {...ok, 'port': '47800'},
      {...ok, 'port': 0},
      {...ok, 'port': 70000},
      {...ok}..remove('port'),
    ];
    for (final m in bad) {
      expect(parseTvAnnounce(_j(m)), isNull, reason: '$m');
    }
  });
}
